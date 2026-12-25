package reports_test

import (
	"context"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"runtime"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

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
	s, a, _ := newBoard(t, conns, answer)
	return s, a
}

// background 控制看板的背景工作與時間。
type background struct {
	*core.Deps
	later atomic.Int64
}

func newBoard(t *testing.T, conns int32, answer func(*http.Request) string) (*store.Store, *testapi.API, *background) {
	t.Helper()
	s := testdb.NewSize(t, conns)
	for _, id := range []string{"u", "viewer", "data"} {
		testdb.User(t, s, id)
	}
	testdb.Exec(t, s, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at)
		VALUES ('L', '家用', 'u', 'data', 'America/Los_Angeles', 1, 1)`)
	testdb.Exec(t, s, `INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ('L', 'u', 'owner'), ('L', 'viewer', 'viewer')`)
	b := &background{}
	return s, testapi.New(t, s, func(rt *httpapi.Router, d *core.Deps) {
		now := d.Now
		b.Deps, d.Now = d, func() time.Time { return now().Add(time.Duration(b.later.Load())) }
		d.HTTP = &http.Client{Transport: transport(func(r *http.Request) (*http.Response, error) {
			return &http.Response{StatusCode: 200, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(answer(r)))}, nil
		})}
		reports.Register(rt, d)
	}), b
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

type compared struct {
	Total      float64
	Comparison *struct {
		From, To, Through string
		Total             float64
		Categories        []struct {
			CategoryID *string
			ParentID   string
			Total      float64
		}
	}
}

func TestReportsComparison(t *testing.T) {
	s, a := newSite(t, 5, offline(t))
	testdb.Exec(t, s, `INSERT INTO categories (id, user_id, name, type, color, parent_id) VALUES
		('food', 'u', '餐飲', 'expense', '#111111', ''), ('lunch', 'u', '午餐', 'expense', '#222222', 'food'), ('fruit', 'u', '水果', 'expense', '#333333', 'food')`)
	testdb.Exec(t, s, `INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at, is_manual) VALUES ('u', 'USD', '30', 1000, 1)`)
	testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, currency, date, category_id, exclude_from_stats) VALUES
		('now', 'u', 'expense', 40, 'TWD', '2026-12-02', 'lunch', 0),
		('a', 'u', 'expense', 100, 'TWD', '2026-11-01', 'lunch', 0), ('b', 'u', 'expense', 50, 'TWD', '2026-11-23', 'food', 0),
		('late', 'u', 'expense', 900, 'TWD', '2026-11-24', 'food', 0), ('skip', 'u', 'expense', 900, 'TWD', '2026-11-05', 'food', 1),
		('bill', 'u', 'expense', 30, 'TWD', '2026-11-10', 'lunch', 0), ('pay', 'u', 'income', 7, 'TWD', '2026-10-05', NULL, 0),
		('theirs', 'data', 'expense', 5, 'TWD', '2026-11-22', NULL, 0), ('theirs2', 'data', 'expense', 6, 'TWD', '2026-11-23', NULL, 0)`)
	// 發票的 30 元裡，10 元是水果，20 元沒有分類，沿用交易的午餐。
	testdb.Exec(t, s, `INSERT INTO expense_invoices (id, user_id, invoice_number, issue_date, issued_at, period, seller_name, seller_id, invoice_total, transaction_id, bound_amount, allocation_method)
		VALUES ('v', 'u', 'AB', '2026-11-10', '2026-11-10T00:00:00Z', '11512', '店家', '1', 30, 'bill', 30, 'proportional')`)
	testdb.Exec(t, s, `INSERT INTO expense_invoice_items (id, user_id, invoice_id, position, name, subtotal, adjusted_subtotal, category_id) VALUES
		('i1', 'u', 'v', 0, '蘋果', '10', '10', 'fruit'), ('i2', 'u', 'v', 1, '便當', '20', '20', NULL)`)
	get := func(user, query string, headers ...string) string {
		t.Helper()
		got := testapi.Read[compared](t, a.Do(user, "GET", "/api/reports?compare=1"+query, "", headers...), 200)
		if got.Comparison == nil {
			return "null"
		}
		c := got.Comparison
		text := fmt.Sprintf("%s %s %s %v", c.From, c.To, c.Through, c.Total)
		for _, node := range c.Categories {
			id := "-"
			if node.CategoryID != nil {
				id = *node.CategoryID
			}
			text += fmt.Sprintf(" %s/%s=%v", node.ParentID, id, node.Total)
		}
		return text
	}
	// 台北 23 日：比到 11 月 23 日。不列入統計的不算，發票照品項拆分，直接記在餐飲的另成一列。
	const twd = "2026-11-01 2026-11-23 2026-12-23 180 food/lunch=120 food/fruit=10 food/-=50"
	for _, query := range []string{"", "&from=2026-12-01&to=2026-12-31", "&from=2026-12-01", "&baseCurrency=TWD"} {
		if got := get("u", query); got != twd {
			t.Errorf("%q 得到 %s", query, got)
		}
	}
	if got := get("u", "&baseCurrency=USD"); got != "2026-11-01 2026-11-23 2026-12-23 6 food/lunch=4 food/fruit=0.33 food/-=1.67" {
		t.Errorf("換成美元得到 %s", got)
	}
	// 帳本在洛杉磯還是 22 日，檢視者看帳本的資料。
	if got := get("viewer", "", "X-Ledger-Id", "L"); got != "2026-11-01 2026-11-22 2026-12-22 5 __uncategorized__/-=5" {
		t.Errorf("共用帳本得到 %s", got)
	}
	// 上個月有記帳、但沒有收入時是 0，不是沒有資料。再往前完全沒有記過帳才是 null。
	for query, want := range map[string]string{
		"&type=income": "2026-11-01 2026-11-23 2026-12-23 0",
		"&type=income&from=2026-11-01&to=2026-11-30": "2026-10-01 2026-10-31 2026-11-30 7 __uncategorized__/-=7",
		"&from=2026-10-01&to=2026-10-31":             "null", "&from=2027-01-01&to=2027-01-31": "null", "&from=0abc&to=2026-12-31": "null",
	} {
		if got := get("u", query); got != want {
			t.Errorf("%s 得到 %s，應為 %s", query, got, want)
		}
	}
	// 只有 compare=1 才多這個欄位，其他欄位都不變。
	plain := a.Do("u", "GET", "/api/reports", "").Body.String()
	with := a.Do("u", "GET", "/api/reports?compare=1", "").Body.String()
	if strings.Contains(plain, "comparison") || strings.Contains(a.Do("u", "GET", "/api/reports?compare=0", "").Body.String(), "comparison") || !strings.HasPrefix(with, strings.TrimSuffix(plain, "}")+`,"comparison":{`) {
		t.Errorf("沒有加時 %s\n加上後 %s", plain, with)
	}
	if got := a.Do("u", "GET", "/api/reports?compare=1&from=2026-10-01&to=2026-10-31", "").Body.String(); !strings.HasSuffix(got, `"comparison":null}`) {
		t.Errorf("沒有比較期時要明確回 null：%s", got)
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

// boardMonths 是看板標示不完整的月份，與是否還在補抓。
func boardMonths(t *testing.T, a *testapi.API) string {
	t.Helper()
	got := testapi.Read[struct{ InfoBoard reports.InfoBoard }](t, a.Do("u", "GET", "/api/reports?include=infoBoard", ""), 200).InfoBoard
	return fmt.Sprint(got.IncompleteMonths, got.PricesPending)
}

// 補抓收盤價時不能占用資料庫連線，否則證交所變慢就會把連線用完。
func TestClosePriceOutsideTransaction(t *testing.T) {
	var s *store.Store
	var calls atomic.Int32
	var a *testapi.API
	s, a = newSite(t, 5, func(r *http.Request) string {
		calls.Add(1)
		if n := s.Pool.Stat().AcquiredConns(); n != 0 {
			t.Errorf("對外連線時占用了 %d 條資料庫連線", n)
		}
		return closing(r)
	})
	boardStock(t, s, "2330")
	for range 2 {
		if got := boardValues(t, a); got != [12]float64{10: 10115, 11: 500} { // 11 月鎖定收盤價，本月用目前股價
			t.Errorf("得到 %v", got)
		}
	}
	if calls.Load() != 1 { // 還沒持有的月份不查
		t.Errorf("對外連線 %d 次，第二次應該使用快取", calls.Load())
	}
	if got := boardMonths(t, a); got != "[] false" {
		t.Errorf("都有收盤價卻標示 %s", got)
	}
	if got := testdb.One[string](t, s, `SELECT concat_ws(' ', close_price, close_date, updated_at > 0) FROM stock_month_close_prices WHERE year_month = '2026-11'`); got != "1011.5 2026/11/30 t" {
		t.Errorf("快取存成 %q", got)
	}
}

func TestClosePriceUnavailable(t *testing.T) {
	var calls atomic.Int32
	s, a, b := newBoard(t, 5, func(*http.Request) string { calls.Add(1); return `{"stat":"查無資料"}` })
	boardStock(t, s, "9999")
	testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, market, currency, current_price) VALUES ('us', 'viewer', 'AAPL', '公司', 'US', 'USD', 5)`)
	testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, type, shares, price, date) VALUES ('us', 'viewer', 'us', 'buy', 1, 4, '2026-10-31'), ('out', 'viewer', 'us', 'sell', 1, 4, '2026-11-30')`)
	if got := boardValues(t, a); got != [12]float64{10: 500, 11: 500} {
		t.Errorf("查不到收盤價應該沿用目前股價，得到 %v", got)
	}
	if n := testdb.One[int](t, s, `SELECT count(*) FROM stock_month_close_prices`); n != 0 {
		t.Errorf("查不到仍存了 %d 筆", n)
	}
	// 標示不完整，但不再補抓，畫面才不會一直重讀。過一陣子再試。
	asked := calls.Load()
	if got := boardMonths(t, a); got != "[10] false" || calls.Load() != asked {
		t.Errorf("得到 %s，又查了 %d 次", got, calls.Load()-asked)
	}
	b.later.Store(int64(11 * time.Minute))
	if boardMonths(t, a); calls.Load() == asked {
		t.Error("過了 10 分鐘應該再查一次")
	}
	// 美股沒有收盤價的來源，不查也不等，只標示有持股的月底。
	asked = calls.Load()
	body := a.Do("viewer", "GET", "/api/reports?include=infoBoard", "").Body.String()
	if !strings.Contains(body, `"incompleteMonths":[9],"pricesPending":false`) || calls.Load() != asked {
		t.Errorf("美股得到 %s", body)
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
	testdb.Exec(t, s, `UPDATE stock_transactions SET date = '2026-01-02'`)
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

// 證交所很慢時最多等 3 秒，先回傳標示不完整的看板。使用者離開後仍在背景抓完，全部的人加起來最多同時查 5 筆。
func TestClosePriceContinuesInBackground(t *testing.T) {
	release := make(chan struct{})
	var now, most, calls atomic.Int32
	s, a, b := newBoard(t, 5, func(r *http.Request) string {
		calls.Add(1)
		n := now.Add(1)
		defer now.Add(-1)
		for old := most.Load(); n > old && !most.CompareAndSwap(old, n); old = most.Load() {
		}
		<-release
		return closing(r)
	})
	for _, symbol := range []string{"2330", "2317"} {
		boardStock(t, s, symbol)
	}
	testdb.Exec(t, s, `UPDATE stock_transactions SET date = '2026-01-02'`)

	left, leave := context.WithCancel(t.Context())
	gone := make(chan struct{})
	go func() {
		defer close(gone)
		a.ServeHTTP(httptest.NewRecorder(), a.Request("u", "GET", "/api/reports?include=infoBoard", "").WithContext(left))
	}()
	for calls.Load() == 0 { // 等到真的開始查才離開
		runtime.Gosched()
	}
	leave()
	<-gone

	if got := boardMonths(t, a); got != "[0 1 2 3 4 5 6 7 8 9 10] true" {
		t.Errorf("還沒抓到時得到 %s", got)
	}
	close(release)
	b.Tasks.Wait()
	if got := boardMonths(t, a); got != "[] false" {
		t.Errorf("背景抓完後得到 %s", got)
	}
	if n := testdb.One[int](t, s, `SELECT count(*) FROM stock_month_close_prices`); n != 22 || calls.Load() != 22 {
		t.Errorf("存了 %d 列，查了 %d 次，都應為 22", n, calls.Load())
	}
	if most.Load() > 5 {
		t.Errorf("同時查了 %d 筆", most.Load())
	}
}
