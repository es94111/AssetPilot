package stockapi

import (
	"fmt"
	"hash/fnv"
	"net/http"
	"regexp"
	"strconv"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tasks"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// site 是登記了這個套件的伺服器，股價由 transport 回答。自動工作已經交給 Go，但要自己掛上 Hooks。
type site struct {
	*testapi.API
	d    *core.Deps
	jobs *Jobs
	s    *store.Store
}

func newSite(t testing.TB, s *store.Store, transport http.RoundTripper) *site {
	t.Helper()
	out := &site{s: s}
	out.API = testapi.New(t, s, func(rt *httpapi.Router, d *core.Deps) {
		d.HTTP, d.Tasks = &http.Client{Transport: transport}, tasks.New(d.Log)
		t.Cleanup(d.Tasks.Wait)
		env := config.FromMap(map[string]string{"ASSETPILOT_GO_JOBS": "stock-recurring"})
		d.Ledger = ledger.New(ledger.Options{Store: s, Env: env, Now: d.Now, Log: d.Log, Tasks: d.Tasks, Hooks: &d.Access.Hooks})
		d.Access.Ledgers = d.Ledger
		out.d = d
		Register(rt, d)
		out.jobs = Recurring(d)
	})
	return out
}

// want 以使用者 u 送出請求，並核對狀態碼與整份 JSON。
func (h *site) want(method, target, body string, status int, want string) {
	h.Want("u", method, target, body, status, want)
}

// flat 是每天收盤價都相同的市場：台股 price 元，沒有休市日。
func flat(price string) roundTrip {
	return func(r *http.Request) (*http.Response, error) {
		if r.URL.String() == holidayURL {
			return reply(200, "[]"), nil
		}
		m := twseQuery.FindStringSubmatch(r.URL.String())
		if m == nil {
			m = marketQuery.FindStringSubmatch(r.URL.String())
		}
		if m != nil {
			return reply(200, `{"stat":"OK","data":`+monthRows(m[1], func(string) string { return price })+`}`), nil
		}
		return reply(404, ""), nil
	}
}

// monthRows 是證交所與櫃買某個月（YYYYMM）的每日成交資料，price 回傳空字串的日子沒有開市。
func monthRows(month string, price func(day string) string) string {
	rows := []string{}
	first, _ := time.Parse("200601", month)
	for d := first; d.Month() == first.Month(); d = d.AddDate(0, 0, 1) {
		if p := price(d.Format(time.DateOnly)); p != "" {
			rows = append(rows, fmt.Sprintf(`["%d/%s","1","1","1","1","1","%s"]`, d.Year()-1911, d.Format("01/02"), p))
		}
	}
	return "[" + strings.Join(rows, ",") + "]"
}

// offline 完全連不上，所有股價都查不到。
var offline = roundTrip(func(*http.Request) (*http.Response, error) { return nil, fmt.Errorf("斷線") })

func addStock(t testing.TB, s *store.Store, owner, id, market string, price float64) {
	t.Helper()
	testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, market, stock_type, current_price, updated_at) VALUES ($1, $2, $1, '名稱' || $1, $3, 'stock', $4, 1)`,
		id, owner, market, price)
}

func addAccount(t testing.TB, s *store.Store, owner, id string) {
	t.Helper()
	testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name, category, account_type) VALUES ($1, $2, $1, 'securities', '證券帳戶')`, id, owner)
}

func addPlan(t testing.TB, s *store.Store, owner, id, stock, frequency, start string, amount float64, account string) {
	t.Helper()
	testdb.Exec(t, s, `INSERT INTO stock_recurring (id, user_id, stock_id, amount, frequency, start_date, account_id, note, is_active, created_at, updated_at, freq, shares, price)
		VALUES ($1, $2, $3, $4, $5, $6, $7, '', 1, 1, 1, '', 0, 0)`, id, owner, stock, amount, frequency, start, account)
}

// bought 列出 owner 的定期定額交易，每筆是「排程日 交易日 股數 單價 手續費 備註」。
func bought(t testing.TB, s *store.Store, owner string) string {
	t.Helper()
	return testdb.One[string](t, s, `SELECT COALESCE(string_agg(concat_ws(' ', recurring_plan_id, period_start_date, date, shares::float8, price::float8, fee::float8, account_id, note), E'\n'
		ORDER BY recurring_plan_id, period_start_date), '') FROM stock_transactions WHERE user_id = $1`, owner)
}

func progress(t testing.TB, s *store.Store, plan string) string {
	t.Helper()
	return testdb.One[string](t, s, `SELECT COALESCE(max(COALESCE(last_generated, '無')), '已刪除') FROM stock_recurring WHERE id = $1`, plan)
}

// gated 同時執行 n 件工作，等每一件都已完成或卡在鎖上，才放行 table 的寫入。
// 不管電腦多忙，不上鎖的工作都已經讀完、還沒寫入，對照組一定會出錯。需要 n+2 條連線。
func gated(t *testing.T, s *store.Store, table string, n int, run func(i int)) {
	t.Helper()
	gate, err := s.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	if _, err := gate.Exec(t.Context(), "LOCK TABLE "+table+" IN SHARE MODE"); err != nil { // 擋寫入，不擋讀取與 FOR UPDATE
		t.Fatal(err)
	}
	var finished atomic.Int64
	all := make(chan struct{})
	go func() {
		defer close(all)
		testdb.Together(n, func(i int) { defer finished.Add(1); run(i) })
	}()
	ready := false
	for range 3000 {
		waiting := testdb.One[int](t, s, "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'")
		if ready = int(finished.Load())+waiting >= n; ready {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	if err := gate.Commit(t.Context()); err != nil {
		t.Fatal(err)
	}
	<-all
	if !ready {
		t.Error("不是每件工作都走到寫入前")
	}
}

var (
	marketQuery = regexp.MustCompile(`FMTQIK\?response=json&date=(\d{6})01`)
	twseQuery   = regexp.MustCompile(`STOCK_DAY\?response=json&date=(\d{6})01&stockNo=(\w+)`)
	tpexQuery   = regexp.MustCompile(`tradingStock\?code=(\w+)&date=(\d{4})%2F(\d\d)%2F01`)
	yahooQuery  = regexp.MustCompile(`chart/([\w.-]+)\?period1=(\d+)&period2=(\d+)`)
)

// scattered 依代號與日期決定股價，其中一部分連線失敗、查不到或沒有開市。Go 與 Node 問同一個問題會得到同一個答案。
func scattered(address string) (status int, body string) {
	pick := func(n uint32, parts ...string) uint32 {
		h := fnv.New32a()
		_, _ = h.Write([]byte(strings.Join(parts, " ")))
		return h.Sum32() / 101 % n
	}
	price := func(symbol, day string) string { // 四天有一天沒有開市
		if pick(4, "開市", symbol, day) == 0 {
			return ""
		}
		return fmt.Sprintf("%d.35", pick(900, symbol, day)+1)
	}
	if address == holidayURL {
		return 200, `[{"Date":"1151225","Name":"行憲紀念日"},{"Date":"1151102","Name":"補假"},{"Date":"1151231","Name":"最後交易日"}]`
	}
	if m := marketQuery.FindStringSubmatch(address); m != nil {
		if pick(12, m...) == 0 {
			return 500, ""
		}
		return 200, `{"stat":"OK","data":` + monthRows(m[1], func(day string) string { // 十天有一天臨時休市
			return strings.Repeat("1", int(min(1, pick(10, "大盤", day))))
		}) + `}`
	}
	if m := twseQuery.FindStringSubmatch(address); m != nil {
		switch pick(20, m...) { // 失敗的要等三次重試，不能太多
		case 0:
			return 500, ""
		case 1, 2, 3, 4, 5:
			return 200, `{"stat":"很抱歉，沒有符合條件的資料!"}`
		case 6:
			return 200, `{"stat":"OK","data":[["115/11/02","","","--","--","--","--"]]}`
		}
		return 200, `{"stat":"OK","data":` + monthRows(m[1], func(day string) string { return price(m[2], day) }) + `}`
	}
	if m := tpexQuery.FindStringSubmatch(address); m != nil {
		rows := "[]"
		if pick(2, m...) == 0 {
			rows = monthRows(m[2]+m[3], func(day string) string { return price(m[1], day) })
		}
		return 200, `{"stat":"ok","tables":[{"data":` + rows + `}]}`
	}
	if m := yahooQuery.FindStringSubmatch(address); m != nil {
		n := pick(6, m[1])
		if m[1] == "SPY" {
			n = 5 // 大盤查得到，只有部分日子休市
		}
		switch n {
		case 0:
			return 503, ""
		case 1:
			return 200, `{"chart":{"result":[]}}`
		case 2:
			return 404, ""
		}
		from, _ := strconv.ParseInt(m[2], 10, 64)
		to, _ := strconv.ParseInt(m[3], 10, 64)
		var times, closes []string
		for at := from; at <= to; at += 24 * 60 * 60 {
			if p := price(m[1], strconv.FormatInt(at, 10)); p != "" {
				times, closes = append(times, strconv.FormatInt(at, 10)), append(closes, p)
			}
		}
		return 200, fmt.Sprintf(`{"chart":{"result":[{"meta":{"gmtoffset":0},"timestamp":[%s],"indicators":{"quote":[{"close":[%s]}]}}]}}`,
			strings.Join(times, ","), strings.Join(closes, ","))
	}
	return 404, ""
}
