package stockapi

import (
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
	Frequency string   `json:"frequency"`
	Start     string   `json:"start"`
	Want      []string `json:"want"`
	Skipped   int      `json:"skipped"`
	Postponed int      `json:"postponed"`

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
func (c ruleCase) price(day string, hour float64) string {
	at, err := time.Parse(time.DateOnly, day)
	now, err2 := time.Parse(time.RFC3339, c.Now)
	if err != nil || err2 != nil || at.Weekday() == time.Saturday || at.Weekday() == time.Sunday ||
		at.Add(time.Duration(hour*float64(time.Hour))).After(now) ||
		slices.ContainsFunc(c.Closed, func(prefix string) bool { return strings.HasPrefix(day, prefix) }) {
		return ""
	}
	return fmt.Sprintf("%d.00", 100+at.Day())
}

func (c ruleCase) answer(address string) (int, string) {
	taiwan := func(venue, month string) string {
		if c.Venue != venue {
			return "[]"
		}
		return monthRows(month, func(day string) string { return c.price(day, 6) })
	}
	if c.Down {
		return 503, ""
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
	if c.Venue == "none" {
		return 200, `{"chart":{"result":[]}}`
	}
	from, _ := strconv.ParseInt(m[2], 10, 64)
	to, _ := strconv.ParseInt(m[3], 10, 64)
	var times, closes []string
	for at := from; at <= to; at += 24 * 60 * 60 {
		if p := c.price(time.Unix(at, 0).UTC().Format(time.DateOnly), 14.5); p != "" {
			times, closes = append(times, strconv.FormatInt(at, 10)), append(closes, p)
		}
	}
	return 200, fmt.Sprintf(`{"chart":{"result":[{"meta":{"gmtoffset":0},"timestamp":[%s],"indicators":{"quote":[{"close":[%s]}]}}]}}`,
		strings.Join(times, ","), strings.Join(closes, ","))
}

var ruleSymbol = regexp.MustCompile(`R(\d{3})`)

// 時間相同的案例放進同一個帳號，每個案例一檔股票與一個計畫，Go 與 Node 各處理一次。
func TestRecurringRules(t *testing.T) {
	groups := map[string][]ruleCase{}
	all := ruleCases(t)
	for _, c := range all {
		groups[c.Now] = append(groups[c.Now], c)
	}
	answer := func(address string) (int, string) {
		if address == holidayURL {
			return 200, `[{"Date":"1151225","Name":"行憲紀念日"}]`
		}
		if m := ruleSymbol.FindStringSubmatch(address); m != nil {
			i, _ := strconv.Atoi(m[1])
			return all[i].answer(address)
		}
		return 404, ""
	}
	for now, cases := range groups {
		t.Run(now, func(t *testing.T) {
			t.Parallel()
			goDB, nodeDB := testdb.New(t), testdb.New(t)
			var want ledger.StockResult
			for _, s := range []*store.Store{goDB, nodeDB} {
				testdb.User(t, s, "u")
				want = ledger.StockResult{}
				for _, c := range cases {
					addStock(t, s, "u", c.id, c.Market, 999)
					addPlan(t, s, "u", c.id, c.id, c.Frequency, c.Start, 100000, "")
					want.Generated += len(c.Want)
					want.Skipped += c.Skipped
					want.Postponed += c.Postponed
				}
			}
			h := newSite(t, goDB, roundTrip(func(r *http.Request) (*http.Response, error) { return reply(answer(r.URL.String())), nil }))
			at := cases[0].at(t)
			h.d.Now = func() time.Time { return at }
			got, err := h.jobs.Process(t.Context(), "u", "Asia/Taipei")
			if err != nil || got != want {
				t.Errorf("Go 得到 %+v，應為 %+v（%v）", got, want, err)
			}
			node := runNode(t, nodeDB, at, answer, []nodeRequest{{"POST", process, ""}})[0]
			if text, _ := json.Marshal(want); node.Text != string(text) {
				t.Errorf("Node 得到 %s，應為 %s", node.Text, text)
			}
			for name, s := range map[string]*store.Store{"Go": goDB, "Node": nodeDB} {
				for _, c := range cases {
					rows := testdb.One[string](t, s, `SELECT COALESCE(string_agg(concat_ws(' ', period_start_date, date, trim_scale(price)), ', ' ORDER BY period_start_date), '')
						FROM stock_transactions WHERE recurring_plan_id = $1`, c.id)
					last := "無"
					if n := len(c.Want); n > 0 {
						last = c.Want[n-1][:10]
					}
					if want := strings.Join(c.Want, ", "); rows != want || progress(t, s, c.id) != last {
						t.Errorf("%s「%s」得到 %q，進度 %s，應為 %q，進度 %s", name, c.Name, rows, progress(t, s, c.id), want, last)
					}
				}
			}
		})
	}
}
