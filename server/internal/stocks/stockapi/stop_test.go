package stockapi

import (
	"encoding/json"
	"fmt"
	"net/http"
	"os"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 欄位說明在 lib/stockRecurringStop.ts，Node 的 tests/lib/stockRecurringRules.test.ts 也用同一份案例。
func TestStopReasons(t *testing.T) {
	var cases []struct {
		Name           string    `json:"name"`
		Today          string    `json:"today"`
		Inactive       bool      `json:"inactive"`
		AccountMissing bool      `json:"accountMissing"`
		Frequency      string    `json:"frequency"`
		Start          string    `json:"start"`
		Last           string    `json:"last"`
		Bought         [2]string `json:"bought"`
		Price          float64   `json:"price"`
		Market         string    `json:"market"`
		Want           [2]string `json:"want"` // null 讀成空字串
	}
	b, err := os.ReadFile("../../../testdata/rules/stock-recurring-stop.json")
	if err == nil {
		err = json.Unmarshal(b, &cases)
	}
	if err != nil || len(cases) == 0 {
		t.Fatalf("讀不到共用案例：%v", err)
	}
	for _, c := range cases {
		if c.Today == "" {
			c.Today = today
		}
		if c.Price == 0 {
			c.Price = 100
		}
		got := stopOf(dbq.StockAPIPlanStopsRow{
			Active: !c.Inactive, AccountMissing: c.AccountMissing, Frequency: c.Frequency, StartDate: c.Start, LastPeriod: c.Last,
			BoughtPeriod: c.Bought[0], BoughtDate: c.Bought[1], Amount: 1000, CurrentPrice: c.Price, Market: c.Market,
		}, c.Today)
		if (got != stop{c.Want[0], c.Want[1]}) {
			t.Errorf("%s：得到 %+v，應為 %q", c.Name, got, c.Want)
		}
	}
}

// tradedOn 是大盤每個平日都開市、個股只在 open 回傳 true 的平日有成交的市場，台股與美股都是每股 100 元。
func tradedOn(open func(day string) bool) func(address string) (int, string) {
	every := func(string) bool { return true }
	price := func(day string, open func(day string) bool) string {
		at, _ := time.Parse(time.DateOnly, day)
		if w := at.Weekday(); w == time.Saturday || w == time.Sunday || day >= today || !open(day) {
			return ""
		}
		return "100"
	}
	return func(address string) (int, string) {
		if address == holidayURL {
			return 200, "[]"
		}
		stock := func(day string) string { return price(day, open) }
		if m := marketQuery.FindStringSubmatch(address); m != nil {
			return 200, `{"stat":"OK","data":` + monthRows(m[1], func(day string) string { return price(day, every) }) + `}`
		}
		if m := twseQuery.FindStringSubmatch(address); m != nil {
			if rows := monthRows(m[1], stock); rows != "[]" {
				return 200, `{"stat":"OK","data":` + rows + `}`
			}
			return 200, `{"stat":"很抱歉，沒有符合條件的資料!"}`
		}
		if tpexQuery.MatchString(address) {
			return 200, `{"stat":"ok","tables":[{"data":[]}]}`
		}
		m := yahooQuery.FindStringSubmatch(address)
		if m == nil {
			return 404, ""
		}
		if m[1] == "SPY" {
			stock = func(day string) string { return price(day, every) }
		}
		from, _ := strconv.ParseInt(m[2], 10, 64)
		to, _ := strconv.ParseInt(m[3], 10, 64)
		var times, closes []string
		for at := from; at <= to; at += 24 * 60 * 60 {
			if p := stock(time.Unix(at, 0).UTC().Format(time.DateOnly)); p != "" {
				times, closes = append(times, strconv.FormatInt(at, 10)), append(closes, p)
			}
		}
		return 200, fmt.Sprintf(`{"chart":{"result":[{"meta":{"gmtoffset":0},"timestamp":[%s],"indicators":{"quote":[{"close":[%s]}]}}]}}`,
			strings.Join(times, ","), strings.Join(closes, ","))
	}
}

// runBoth 讓 Go 與 Node 各執行一次定期定額，再用 look 檢查。look 回傳空字串代表正確。
func runBoth(t *testing.T, market, frequency, start string, answer func(string) (int, string), look func(s *store.Store) string) {
	t.Helper()
	goDB, nodeDB := testdb.New(t), testdb.New(t)
	for _, s := range []*store.Store{goDB, nodeDB} {
		testdb.User(t, s, "u")
		addStock(t, s, "u", "S", market, 100)
		addPlan(t, s, "u", "p", "S", frequency, start, 100000, "")
	}
	h := newSite(t, goDB, roundTrip(func(r *http.Request) (*http.Response, error) { return reply(answer(r.URL.String())), nil }))
	first := h.Do("u", "POST", process, "")
	node := runNode(t, nodeDB, testapi.Start, answer, []nodeRequest{{"POST", process, ""}})
	if wrong := look(goDB); wrong != "" {
		t.Errorf("Go：%s，回應 %s", wrong, strings.TrimSpace(first.Body.String()))
	}
	if wrong := look(nodeDB); wrong != "" {
		t.Errorf("Node：%s，回應 %s", wrong, node[0].Text)
	}
}

func moved(t *testing.T) func(s *store.Store) string {
	return func(s *store.Store) string {
		if progress(t, s, "p") == "無" {
			return "恢復交易後仍停在第一期，之後每次檢查都一樣"
		}
		if testdb.One[int](t, s, "SELECT count(*) FROM stock_transactions") == 0 {
			return "恢復交易後沒有買進"
		}
		return ""
	}
}

// 台股停牌四個月後恢復交易，要從恢復後的那一期繼續買進。
func TestTaiwanResumesAfterLongHalt(t *testing.T) {
	runBoth(t, "TW", "monthly", "2026-07-06", tradedOn(func(day string) bool { return day >= "2026-11-10" }), moved(t))
}

// 美股停牌兩週，恢復後的下一期要照常買進。
func TestUSResumesAfterHalt(t *testing.T) {
	runBoth(t, "US", "monthly", "2026-11-02", tradedOn(func(day string) bool { return day >= "2026-11-16" }), moved(t))
}

// 每天扣款的計畫，六、日的兩期都順延到星期一，加上星期一自己的一期也只能買一次，和券商相同。
func TestDailyPlanBuysOncePerTradingDay(t *testing.T) {
	runBoth(t, "TW", "daily", "2026-12-18", tradedOn(func(string) bool { return true }), func(s *store.Store) string {
		return repeated(t, s)
	})
}

// 個股停止交易時（例如 0050 在 2025-06-11 到 06-17 換發新股），券商不扣款也不補扣。
// 這裡每週一期，停牌三週的三期都要跳過，不能在恢復那天補買。
func TestHaltIsNotMadeUp(t *testing.T) {
	runBoth(t, "TW", "weekly", "2026-11-02", tradedOn(func(day string) bool { return day < "2026-11-09" || day > "2026-11-27" }), func(s *store.Store) string {
		return repeated(t, s)
	})
}

// repeated 列出同一天買進不只一次的日子。
func repeated(t *testing.T, s *store.Store) string {
	days := strings.Fields(testdb.One[string](t, s, `SELECT COALESCE(string_agg(date || '×' || n, ' ' ORDER BY date), '') FROM (
		SELECT date, count(*) AS n FROM stock_transactions WHERE recurring_plan_id = 'p' GROUP BY date) d WHERE n > 1`))
	if slices.Sort(days); len(days) > 0 {
		return "同一天買進不只一次：" + strings.Join(days, "、")
	}
	return ""
}
