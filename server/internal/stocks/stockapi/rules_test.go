package stockapi

import (
	"cmp"
	"encoding/json"
	"fmt"
	"net/http"
	"os"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// ruleCase 是 testdata/rules/stock-recurring.json 的一個案例，欄位說明在 Node 的 tests/lib/stockRecurringRules.test.ts。
type ruleCase struct {
	Name      string   `json:"name"`
	Now       string   `json:"now"`
	Market    string   `json:"market"`
	Venue     string   `json:"venue"`
	Down      bool     `json:"down"`
	Closed    []string `json:"closed"`
	Halted    []string `json:"halted"`
	Resume    bool     `json:"resume"`
	Frequency string   `json:"frequency"`
	Start     string   `json:"start"`
	Last      string   `json:"last"`
	Bought    []string `json:"bought"`
	Edit      *struct {
		Frequency string `json:"frequency"`
		Start     string `json:"start"`
	} `json:"edit"`
	Want      []string `json:"want"`
	Skipped   int      `json:"skipped"`
	Postponed int      `json:"postponed"`
	Progress  string   `json:"progress"`

	id string
}

func ruleCases(t *testing.T) (out []ruleCase) {
	t.Helper()
	b, err := os.ReadFile("../../../testdata/rules/stock-recurring.json")
	if err == nil {
		err = json.Unmarshal(b, &out)
	}
	if err != nil || len(out) == 0 {
		t.Fatalf("讀不到共用案例：%v", err)
	}
	for i := range out {
		c := &out[i]
		c.id = fmt.Sprintf("R%03d", i)
		for field, value := range map[*string]string{&c.Now: "2026-12-23T04:00:00Z", &c.Market: stocks.TW, &c.Venue: "twse", &c.Frequency: "yearly"} {
			if *field == "" {
				*field = value
			}
		}
	}
	return out
}

func (c ruleCase) at(t *testing.T) time.Time {
	t.Helper()
	at, err := time.Parse(time.RFC3339, c.Now)
	if err != nil {
		t.Fatal(err)
	}
	return at
}

// price 是 day 的價格，平日都是 100 加上日期。hour 是當天幾點（UTC）開始查得到：台股是收盤後，美股在盤中就有。
func (c ruleCase) price(day string, hour float64, closed []string) string {
	at, err := time.Parse(time.DateOnly, day)
	now, err2 := time.Parse(time.RFC3339, c.Now)
	if err != nil || err2 != nil || at.Weekday() == time.Saturday || at.Weekday() == time.Sunday ||
		at.Add(time.Duration(hour*float64(time.Hour))).After(now) ||
		slices.ContainsFunc(closed, func(prefix string) bool { return strings.HasPrefix(day, prefix) }) {
		return ""
	}
	return fmt.Sprintf("%d.00", 100+at.Day())
}

func (c ruleCase) answer(address string) (int, string) {
	closed := slices.Concat(c.Closed, c.Halted)
	taiwan := func(venue, month string) string {
		if c.Venue != venue {
			return "[]"
		}
		return monthRows(month, func(day string) string { return c.price(day, 6, closed) })
	}
	if c.Down {
		return 503, ""
	}
	if m := marketQuery.FindStringSubmatch(address); m != nil {
		if rows := monthRows(m[1], func(day string) string { return c.price(day, 6, c.Closed) }); rows != "[]" {
			return 200, `{"stat":"OK","data":` + rows + `}`
		}
		return 200, `{"stat":"很抱歉，沒有符合條件的資料!"}`
	}
	if m := twseQuery.FindStringSubmatch(address); m != nil {
		if rows := taiwan("twse", m[1]); rows != "[]" {
			return 200, `{"stat":"OK","data":` + rows + `}`
		}
		return 200, `{"stat":"很抱歉，沒有符合條件的資料!"}`
	}
	if m := tpexQuery.FindStringSubmatch(address); m != nil {
		return 200, `{"stat":"ok","tables":[{"data":` + taiwan("otc", m[2]+m[3]) + `}]}`
	}
	m := yahooQuery.FindStringSubmatch(address)
	if m == nil {
		return 404, ""
	}
	switch {
	case m[1] == "SPY":
		closed = c.Closed
	case c.Venue == "none":
		return 200, `{"chart":{"result":[]}}`
	case c.Venue == "gone":
		return 404, `{"chart":{"result":null}}`
	}
	from, _ := strconv.ParseInt(m[2], 10, 64)
	to, _ := strconv.ParseInt(m[3], 10, 64)
	var times, closes []string
	for at := from; at <= to; at += 24 * 60 * 60 {
		if p := c.price(time.Unix(at, 0).UTC().Format(time.DateOnly), 14.5, closed); p != "" {
			times, closes = append(times, strconv.FormatInt(at, 10)), append(closes, p)
		}
	}
	return 200, fmt.Sprintf(`{"chart":{"result":[{"meta":{"gmtoffset":0},"timestamp":[%s],"indicators":{"quote":[{"close":[%s]}]}}]}}`,
		strings.Join(times, ","), strings.Join(closes, ","))
}

var ruleSymbol = regexp.MustCompile(`R(\d{3})`)

// 時間與大盤都相同的案例放進同一個帳號，每個案例一檔股票與一個計畫，Go 與 Node 各從 API 處理一次。
// 有 edit 的案例另外放，處理一次之後修改，再處理一次。有 resume 的案例先恢復再處理。
func TestRecurringRules(t *testing.T) {
	groups := map[string][]ruleCase{}
	all := ruleCases(t)
	for _, c := range all {
		name := fmt.Sprint(c.Now, c.Closed, c.Down)
		if c.Edit != nil {
			name += " 修改後再處理"
		}
		groups[name] = append(groups[name], c)
	}
	for name, cases := range groups {
		answer := func(address string) (int, string) {
			if address == holidayURL {
				return 200, `[{"Date":"1151225","Name":"行憲紀念日"}]`
			}
			if m := ruleSymbol.FindStringSubmatch(address); m != nil {
				i, _ := strconv.Atoi(m[1])
				return all[i].answer(address)
			}
			return cases[0].answer(address) // 大盤
		}
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			goDB, nodeDB := testdb.New(t), testdb.New(t)
			var want ledger.StockResult
			var requests []nodeRequest
			for _, c := range cases {
				if c.Resume {
					requests = append(requests, nodeRequest{"PATCH", "/api/stock-recurring/" + c.id + "/toggle", ""})
				}
			}
			first := len(requests)
			requests = append(requests, nodeRequest{"POST", process, ""})
			for _, c := range cases {
				if c.Edit != nil {
					requests = append(requests, nodeRequest{"PUT", "/api/stock-recurring/" + c.id, fmt.Sprintf(`{"stockId":%q,"amount":100000,"frequency":%q,"startDate":%q}`,
						c.id, cmp.Or(c.Edit.Frequency, c.Frequency), c.Edit.Start)})
				}
			}
			if len(requests) > first+1 {
				requests = append(requests, requests[first])
			}
			for _, s := range []*store.Store{goDB, nodeDB} {
				testdb.User(t, s, "u")
				want = ledger.StockResult{}
				for _, c := range cases {
					addStock(t, s, "u", c.id, c.Market, 999)
					addPlan(t, s, "u", c.id, c.id, c.Frequency, c.Start, 100000, "")
					testdb.Exec(t, s, "UPDATE stock_recurring SET last_generated = NULLIF($2, ''), is_active = $3 WHERE id = $1", c.id, c.Last, map[bool]int{true: 0, false: 1}[c.Resume])
					for _, period := range c.Bought {
						testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, note, recurring_plan_id, period_start_date, created_at)
							VALUES ($1 || $2, 'u', $1, $2, 'buy', 1, 1, '舊', $1, $2, 1)`, c.id, period)
					}
					want.Generated += len(c.Want)
					want.Skipped += c.Skipped
					want.Postponed += c.Postponed
				}
			}
			h := newSite(t, goDB, roundTrip(func(r *http.Request) (*http.Response, error) { return reply(answer(r.URL.String())), nil }))
			at := cases[0].at(t)
			h.d.Now = func() time.Time { return at }
			var got, node ledger.StockResult
			sum := func(total *ledger.StockResult, i, status int, text string) {
				var one ledger.StockResult
				if err := json.Unmarshal([]byte(text), &one); err != nil || status != 200 {
					t.Errorf("%v 得到 %d %s", requests[i], status, text)
				}
				total.Generated += one.Generated
				total.Skipped += one.Skipped
				total.Postponed += one.Postponed
			}
			for i, q := range requests {
				w := h.Do("u", q.Method, q.Path, q.Body)
				sum(&got, i, w.Code, w.Body.String())
			}
			for i, r := range runNode(t, nodeDB, at, answer, requests) {
				sum(&node, i, r.Status, r.Text)
			}
			if got != want || node != want {
				t.Errorf("Go 得到 %+v，Node 得到 %+v，應為 %+v", got, node, want)
			}
			for name, s := range map[string]*store.Store{"Go": goDB, "Node": nodeDB} {
				for _, c := range cases {
					rows := testdb.One[string](t, s, `SELECT COALESCE(string_agg(concat_ws(' ', period_start_date, date, trim_scale(price)), ', ' ORDER BY period_start_date), '')
						FROM stock_transactions WHERE recurring_plan_id = $1 AND note <> '舊'`, c.id)
					last := cmp.Or(c.Last, "無")
					if n := len(c.Want); n > 0 {
						last = c.Want[n-1][:10]
					}
					last = cmp.Or(c.Progress, last)
					if want := strings.Join(c.Want, ", "); rows != want || progress(t, s, c.id) != last {
						t.Errorf("%s「%s」得到 %q，進度 %s，應為 %q，進度 %s", name, c.Name, rows, progress(t, s, c.id), want, last)
					}
				}
			}
		})
	}
}
