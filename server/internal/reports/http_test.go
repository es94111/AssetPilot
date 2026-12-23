package reports_test

import (
	"fmt"
	"io"
	"net/http"
	"strings"
	"sync"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/reports"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// newSite 建立使用者 u、viewer 與兩人的共用帳本 L。帳本資料屬於 data，時區是洛杉磯。
// 測試的現在是台北 2026-12-23 12:00，洛杉磯還是 22 日。
func newSite(t *testing.T, conns int32, answer func(*http.Request) string) (*store.Store, *testapi.API) {
	t.Helper()
	s := testdb.NewSize(t, conns)
	for _, id := range []string{"u", "viewer", "data"} {
		testdb.User(t, s, id)
	}
	testdb.Exec(t, s, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at)
		VALUES ('L', '家用', 'u', 'data', 'America/Los_Angeles', 1, 1)`)
	testdb.Exec(t, s, `INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ('L', 'u', 'owner'), ('L', 'viewer', 'viewer')`)
	return s, testapi.New(t, s, func(rt *httpapi.Router, d *core.Deps) {
		d.HTTP = &http.Client{Transport: transport(func(r *http.Request) (*http.Response, error) {
			return &http.Response{StatusCode: 200, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(answer(r)))}, nil
		})}
		reports.Register(rt, d)
	})
}

func offline(t *testing.T) func(*http.Request) string {
	return func(r *http.Request) string {
		t.Errorf("不該對外連線：%s", r.URL)
		return "{}"
	}
}

func TestReports(t *testing.T) {
	s, a := newSite(t, 5, offline(t))
	testdb.Exec(t, s, `INSERT INTO categories (id, user_id, name, type, color, parent_id) VALUES
		('food', 'u', '餐飲', 'expense', '#111111', ''), ('lunch', 'u', '午餐', 'expense', '#222222', 'food'), ('2026', 'u', '2026', 'expense', NULL, NULL)`)
	testdb.Exec(t, s, `INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at, is_manual) VALUES ('u', 'USD', '30', 1000, 1)`)
	testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, currency, date, category_id, exclude_from_stats, is_fx_fee) VALUES
		('a', 'u', 'expense', 100, 'TWD', '2026-12-01', 'lunch', 0, 0),
		('b', 'u', 'expense', 50, 'TWD', '2026-12-31', 'food', 0, 0),
		('c', 'u', 'expense', 0.1, 'TWD', '2026-12-23', NULL, 0, 0),
		('fee', 'u', 'expense', 0.2, 'TWD', '2026-12-23', '2026', 0, 1),
		('skip', 'u', 'expense', 900, 'TWD', '2026-12-23', 'food', 1, 0),
		('move', 'u', 'transfer_out', 900, 'TWD', '2026-12-23', NULL, 0, 0),
		('in', 'u', 'income', 7, 'TWD', '2026-12-23', NULL, 0, 0),
		('late', 'u', 'expense', 900, 'TWD', '2027-01-01', 'food', 0, 0),
		('shared', 'data', 'expense', 5, 'TWD', '2026-12-22', NULL, 0, 0),
		('tomorrow', 'data', 'expense', 6, 'TWD', '2026-12-23', NULL, 0, 0)`)

	// 海外手續費是獨立的支出，會計入；轉帳與不列入統計的不計。
	const twd = `"periodStart":"2026-12-01","periodEnd":"2026-12-31","total":150.3,
		"catMap":{"2026":{"total":0.2,"color":"#94a3b8"},"午餐":{"total":100,"color":"#222222"},"未分類":{"total":0.1,"color":"#94a3b8"},"餐飲":{"total":50,"color":"#111111"}},
		"categoryBreakdown":[
			{"categoryId":"lunch","name":"午餐","color":"#222222","parentId":"food","parentName":"餐飲","parentColor":"#111111","total":100,"isOtherGroup":false},
			{"categoryId":null,"name":"（其他）","color":"#111111","parentId":"food","parentName":"餐飲","parentColor":"#111111","total":50,"isOtherGroup":true},
			{"categoryId":null,"name":"（其他）","color":"#94a3b8","parentId":"2026","parentName":"2026","parentColor":"#94a3b8","total":0.2,"isOtherGroup":true},
			{"categoryId":null,"name":"（其他）","color":"#94a3b8","parentId":"__uncategorized__","parentName":"未分類","parentColor":"#94a3b8","total":0.1,"isOtherGroup":true}],
		"dailyMap":{"2026-12-01":100,"2026-12-23":0.3,"2026-12-31":50},"monthlyMap":{"2026-12":150.3}`
	a.Want("u", "GET", "/api/reports", "", 200, "{"+twd+"}") // 沒有要求幣別時不能多出欄位
	a.Want("u", "GET", "/api/reports?type=expense&include=other", "", 200, "{"+twd+"}")
	currencies := func(base string) string {
		t.Helper()
		got := testapi.Read[struct{ AvailableCurrencies []string }](t, a.Do("u", "GET", "/api/reports?baseCurrency="+base, ""), 200)
		return `["` + strings.Join(got.AvailableCurrencies, `","`) + `"]`
	}
	for _, base := range []string{"", "twd", "%20TWD"} {
		a.Want("u", "GET", "/api/reports?baseCurrency="+base, "", 200,
			"{"+twd+`,"currency":{"baseCurrency":"TWD","rateToBase":"1","source":"identity","fetchedAt":null},"availableCurrencies":`+currencies(base)+"}")
	}
	usd := testapi.Read[struct {
		Total    float64
		DailyMap map[string]float64
		Currency reports.RateInfo
	}](t, a.Do("u", "GET", "/api/reports?baseCurrency=usd", ""), 200)
	if usd.Total != 5.01 || usd.DailyMap["2026-12-01"] != 3.33 || usd.Currency.BaseCurrency != "USD" || usd.Currency.Source != "manual" {
		t.Errorf("換成美元得到 %+v", usd)
	}

	a.Want("u", "GET", "/api/reports?baseCurrency=Nope", "", 400, `{"error":"不是有效的 ISO 4217 幣別代碼","code":"InvalidCurrency","baseCurrency":"Nope"}`)
	a.Want("u", "GET", "/api/reports?baseCurrency=zmw", "", 400, `{"error":"無法取得 ZMW 匯率，請先於匯率設定新增","code":"RateUnavailable","baseCurrency":"ZMW"}`)
	a.Want("u", "GET", "/api/reports?from=2026-12-02&to=2026-12-01&baseCurrency=ZMW", "", 400, `{"error":"起始日不可晚於結束日"}`)
	a.Want("", "GET", "/api/reports?baseCurrency=Nope", "", 401, `{"error":"未登入"}`)

	// 帳本時區還是 22 日，只填起始日時統計到帳本的今天。
	shared := testapi.Read[reports.InfoBoard](t, a.Do("viewer", "GET", "/api/reports", "", "X-Ledger-Id", "L"), 200)
	if shared.Sections != nil {
		t.Error("沒有要求時附上了資訊看板")
	}
	w := a.Do("viewer", "GET", "/api/reports?from=2026-12-01", "", "X-Ledger-Id", "L").Body.String()
	if !strings.Contains(w, `"periodEnd":"2026-12-22"`) || !strings.Contains(w, `"total":5,`) && !strings.HasSuffix(w, `"total":5}`) {
		t.Errorf("共用帳本得到 %s", w)
	}
}

// boardStock 讓 u 從 11 月起持有 10 股，目前股價 50。
func boardStock(t *testing.T, s *store.Store, symbol string) {
	t.Helper()
	testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, market, currency, current_price) VALUES ($1, 'u', $1, '公司', 'TW', 'TWD', 50)`, symbol)
	testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, type, shares, price, date) VALUES ($1, 'u', $1, 'buy', 10, 40, '2026-11-02')`, symbol)
}

func boardValues(t *testing.T, a *testapi.API) [12]float64 {
	t.Helper()
	got := testapi.Read[struct {
		InfoBoard struct {
			Sections []struct {
				Rows []struct{ Values [12]float64 }
			}
		}
	}](t, a.Do("u", "GET", "/api/reports?include=infoBoard", "", "X-Ledger-Id", "L"), 200) // 看板不隨帳本改變
	if len(got.InfoBoard.Sections) != 4 || len(got.InfoBoard.Sections[0].Rows) != 1 {
		t.Fatalf("得到 %+v", got)
	}
	return got.InfoBoard.Sections[0].Rows[0].Values
}

func closing(r *http.Request) string {
	date := r.URL.Query().Get("date")
	if r.URL.Hostname() != "www.twse.com.tw" {
		return "{}"
	}
	return fmt.Sprintf(`{"stat":"OK","data":[["115/%s/%s","","","1","1","1","1,0%s.5"]]}`, date[4:6], date[6:], date[4:6])
}

// 補抓收盤價時不能占用資料庫連線，否則證交所變慢就會把連線用完。
func TestClosePriceOutsideTransaction(t *testing.T) {
	var s *store.Store
	var calls int
	var a *testapi.API
	s, a = newSite(t, 5, func(r *http.Request) string {
		calls++
		if n := s.Pool.Stat().AcquiredConns(); n != 0 {
			t.Errorf("對外連線時占用了 %d 條資料庫連線", n)
		}
		return closing(r)
	})
	boardStock(t, s, "2330")
	testdb.Exec(t, s, `INSERT INTO stock_month_close_prices (symbol, year_month, close_price) SELECT '2330', '2026-' || lpad(n::text, 2, '0'), 9 FROM generate_series(1, 10) n`)
	for range 2 {
		if got := boardValues(t, a); got != [12]float64{10: 10115, 11: 500} { // 11 月鎖定收盤價，本月用目前股價
			t.Errorf("得到 %v", got)
		}
	}
	if calls != 1 {
		t.Errorf("對外連線 %d 次，第二次應該使用快取", calls)
	}
	if got := testdb.One[string](t, s, `SELECT concat_ws(' ', close_price, close_date, updated_at > 0) FROM stock_month_close_prices WHERE year_month = '2026-11'`); got != "1011.5 2026/11/30 t" {
		t.Errorf("快取存成 %q", got)
	}
}

func TestClosePriceUnavailable(t *testing.T) {
	s, a := newSite(t, 5, func(*http.Request) string { return `{"stat":"查無資料"}` })
	boardStock(t, s, "9999")
	if got := boardValues(t, a); got != [12]float64{10: 500, 11: 500} {
		t.Errorf("查不到收盤價應該沿用目前股價，得到 %v", got)
	}
	if n := testdb.One[int](t, s, `SELECT count(*) FROM stock_month_close_prices`); n != 0 {
		t.Errorf("查不到仍存了 %d 筆", n)
	}
}

// 20 個人同時打開看板，每個月份只查一次、只存一列。主鍵加上 ON CONFLICT 就能防止重複，不需要另外上鎖。
func TestClosePriceTogether(t *testing.T) {
	var mu sync.Mutex
	asked := map[string]int{}
	s, a := newSite(t, testdb.Workers, func(r *http.Request) string {
		mu.Lock()
		defer mu.Unlock()
		asked[r.URL.Query().Get("date")]++
		return closing(r)
	})
	boardStock(t, s, "2330")
	testdb.Warm(t, s, testdb.Workers)
	testdb.Together(testdb.Workers, func(int) {
		if w := a.Do("u", "GET", "/api/reports?include=infoBoard", ""); w.Code != 200 || !strings.Contains(w.Body.String(), "10115") {
			t.Errorf("得到 %d %s", w.Code, w.Body)
		}
	})
	for date, n := range asked {
		if n != 1 {
			t.Errorf("%s 查了 %d 次", date, n)
		}
	}
	if n := testdb.One[int](t, s, `SELECT count(*) FROM stock_month_close_prices`); n != 11 || len(asked) != 11 {
		t.Errorf("存了 %d 列，查了 %d 個月", n, len(asked))
	}
}
