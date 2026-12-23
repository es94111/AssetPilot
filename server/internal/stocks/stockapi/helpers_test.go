package stockapi

import (
	"fmt"
	"hash/fnv"
	"net/http"
	"regexp"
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
		switch {
		case r.URL.String() == holidayURL:
			return reply(200, "[]"), nil
		case r.URL.Host == "www.twse.com.tw":
			return reply(200, `{"stat":"OK","data":[["115/12/01","","","1","1","1","`+price+`"]]}`), nil
		}
		return reply(404, ""), nil
	}
}

// offline 完全連不上，查不到股價時改用股票目前的價格。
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
	twseQuery  = regexp.MustCompile(`date=(\d+)&stockNo=(\w+)`)
	tpexQuery  = regexp.MustCompile(`d=(\d+)%2F(\d+)%2F(\d+)&stkno=(\w+)`)
	yahooQuery = regexp.MustCompile(`chart/([\w.-]+)\?period1=(\d+)`)
)

// scattered 依代號與日期決定股價，其中一部分連線失敗或查不到。Go 與 Node 問同一個問題會得到同一個答案。
func scattered(address string) (status int, body string) {
	pick := func(parts ...string) (kind, price uint32) {
		h := fnv.New32a()
		_, _ = h.Write([]byte(strings.Join(parts, " ")))
		return h.Sum32() / 7 % 6, h.Sum32() / 101 % 900
	}
	if address == holidayURL {
		return 200, `[{"Date":"1151225","Name":"行憲紀念日"},{"Date":"1151102","Name":"補假"},{"Date":"1151231","Name":"最後交易日"}]`
	}
	if m := twseQuery.FindStringSubmatch(address); m != nil {
		kind, price := pick(m...)
		switch kind {
		case 0:
			return 500, ""
		case 1:
			return 200, `{"stat":"很抱歉，沒有符合條件的資料!"}`
		case 2:
			return 200, `{"stat":"OK","data":[["115/11/02","","","--","--","--","--"]]}`
		}
		return 200, fmt.Sprintf(`{"stat":"OK","data":[["115/11/02","","","1","1","1","%d.35"]]}`, price+1)
	}
	if m := tpexQuery.FindStringSubmatch(address); m != nil {
		if kind, price := pick(m...); kind < 3 {
			return 200, fmt.Sprintf(`{"aaData":[["115/11/02","","","1","1","1","%d"]]}`, price+1)
		}
		return 200, `{"aaData":[]}`
	}
	if m := yahooQuery.FindStringSubmatch(address); m != nil {
		kind, price := pick(m...)
		switch kind {
		case 0:
			return 503, ""
		case 1:
			return 200, `{"chart":{"result":[]}}`
		}
		return 200, fmt.Sprintf(`{"chart":{"result":[{"meta":{"gmtoffset":0},"timestamp":[%s],"indicators":{"quote":[{"close":[%d.123]}]}}]}}`, m[2], price+1)
	}
	return 404, ""
}
