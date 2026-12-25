package stockapi

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tasks"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// exchange 是固定的行情：每檔台股昨天 100 元、今天 101 元，美股昨天 10、今天 9.5。
type exchange struct {
	mu   sync.Mutex
	seen []string
	down bool
}

func (e *exchange) RoundTrip(r *http.Request) (*http.Response, error) {
	address := r.URL.String()
	e.mu.Lock()
	defer e.mu.Unlock()
	e.seen = append(e.seen, address)
	switch q := r.URL.Query(); {
	case e.down:
		return nil, fmt.Errorf("斷線")
	case strings.Contains(address, "FMTQIK"):
		return reply(200, `{"stat":"OK","data":[["115/12/21"],["115/12/22"]]}`), nil
	case strings.Contains(address, "getStockInfo"):
		symbol := strings.TrimSuffix(strings.TrimPrefix(q.Get("ex_ch"), "tse_"), ".tw")
		return reply(200, `{"msgArray":[{"c":"`+symbol+`","d":"20261223","z":"101","y":"100","u":"110","w":"90","t":"11:59:00","ts":"0"}]}`), nil
	case strings.Contains(address, "STOCK_DAY"):
		return reply(200, `{"stat":"OK","data":[["115/12/21","1","1","99","99","99","99","0.00","1"],["115/12/22","1","1","100","100","100","100","+1.00","1"]]}`), nil
	case strings.Contains(address, "finance/chart"):
		return reply(200, `{"chart":{"result":[{"meta":{"currency":"USD","gmtoffset":-18000},"timestamp":[1797868800,1797955200],"indicators":{"quote":[{"close":[10,9.5]}]}}]}}`), nil
	}
	return reply(404, ""), nil
}

func (e *exchange) count(part string) (n int) {
	e.mu.Lock()
	defer e.mu.Unlock()
	for _, address := range e.seen {
		if strings.Contains(address, part) {
			n++
		}
	}
	return n
}

// daySite 的時間是台北 2026-12-23（星期三）12:00，紐約還是 22 日晚上。
func daySite(t testing.TB, s *store.Store, e *exchange, jobs string) (*testapi.API, *core.Deps) {
	t.Helper()
	var deps *core.Deps
	a := testapi.New(t, s, func(rt *httpapi.Router, d *core.Deps) {
		d.HTTP, d.Tasks, d.Env = &http.Client{Transport: e}, tasks.New(d.Log), config.FromMap(map[string]string{"ASSETPILOT_GO_JOBS": jobs})
		t.Cleanup(d.Tasks.Wait)
		d.Ledger = ledger.New(ledger.Options{Store: s, Env: d.Env, Now: d.Now, Log: d.Log, Tasks: d.Tasks, Hooks: &d.Access.Hooks})
		d.Access.Ledgers, deps = d.Ledger, d
		Register(rt, d)
		newDays(d)
	})
	return a, deps
}

func init() { dayGap = time.Millisecond }

type dayStock struct {
	ID                                         string
	PreviousClose, DayChange, DayChangePercent *float64
	DayGainTwd                                 *float64
	QuoteDate                                  *string
	RealizedPLTwd                              float64
}

type daySummary struct {
	TotalPL, TotalDividendTwd, BookProfitTwd, RealizedTwd, TotalReturnTwd float64
	DayChangeTwd, DayChangePercent                                        *float64
	DayChangeComplete, DayChangePending                                   bool
	DayDate                                                               *string
}

func show(values ...any) string {
	var out []string
	for _, v := range values {
		b, _ := json.Marshal(v)
		out = append(out, strings.Trim(string(b), `"`))
	}
	return strings.Join(out, " ")
}

func (s dayStock) String() string {
	return show(s.PreviousClose, s.DayChange, s.DayChangePercent, s.DayGainTwd, s.QuoteDate)
}

func (s daySummary) String() string {
	return show(s.DayChangeTwd, s.DayChangePercent, s.DayChangeComplete, s.DayDate)
}

func readDays(t testing.TB, w *httptest.ResponseRecorder) (map[string]dayStock, daySummary) {
	t.Helper()
	body := testapi.Read[struct {
		Stocks           []dayStock
		PortfolioSummary daySummary
	}](t, w, 200)
	out := map[string]dayStock{}
	for _, s := range body.Stocks {
		out[s.ID] = s
	}
	return out, body.PortfolioSummary
}

func hold(t testing.TB, s *store.Store, owner, id, market string, price, shares float64) {
	t.Helper()
	addStock(t, s, owner, id, market, price)
	testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, type, shares, price, date) VALUES ('buy-' || $1, $2, $1, 'buy', $3, 5, '2026-01-05')`, id, owner, shares)
}

const unknown = "null null null null null"

func TestDayChange(t *testing.T) {
	t.Parallel()
	s, e := testdb.New(t), &exchange{}
	testdb.User(t, s, "u")
	testdb.User(t, s, "empty")
	a, d := daySite(t, s, e, "stock-price")
	testdb.Exec(t, s, "INSERT INTO exchange_rates (user_id, currency, rate_to_twd) VALUES ('u', 'USD', '30.33')")
	hold(t, s, "u", "A1", "TW", 101, 1000)
	hold(t, s, "u", "A2", "TW", 100, 10)   // 現價還是昨天的
	hold(t, s, "u", "A3", "TW", 105.5, 10) // 自己填的
	hold(t, s, "u", "A4", "TW", 0, 10)     // 沒有股價
	hold(t, s, "u", "A5", "TW", 101, 10)   // 下市
	hold(t, s, "u", "A6", "TW", 101, 10)   // 賣光
	hold(t, s, "u", "US1", "US", 9.5, 1.5)
	testdb.Exec(t, s, "UPDATE stocks SET delisted = 1 WHERE id = 'A5'")
	testdb.Exec(t, s, "INSERT INTO stock_transactions (id, user_id, stock_id, type, shares, price, date) VALUES ('x', 'u', 'A6', 'sell', 10, 6, '2026-02-02')")
	get := func(user string) (map[string]dayStock, daySummary) {
		t.Helper()
		defer d.Tasks.Wait()
		return readDays(t, a.Do(user, "GET", "/api/stocks", ""))
	}

	// 第一次不等外部網站，全部不知道。
	rows, sum := get("u")
	for id, row := range rows {
		if row.String() != unknown {
			t.Errorf("第一次 %s 得到 %s", id, row)
		}
	}
	if sum.String() != "null null false null" {
		t.Errorf("第一次的合計 %s", sum)
	}
	for id, n := range map[string]int{"A1": 1, "A2": 1, "A3": 1, "A4": 0, "A5": 0, "A6": 0} {
		if got := e.count("stockNo=" + id); got != n {
			t.Errorf("%s 查了 %d 次收盤價，應為 %d", id, got, n)
		}
	}

	rows, sum = get("u")
	for id, want := range map[string]string{
		"A1": "100 1 1 1000 2026-12-23", "A2": "null null null null 2026-12-22", "A3": unknown, "A4": unknown, "A5": unknown, "A6": unknown,
		"US1": "10 -0.5 -5 -23 2026-12-22",
	} {
		if got := rows[id].String(); got != want {
			t.Errorf("%s 得到 %s，應為 %s", id, got, want)
		}
	}
	// 台股 1000 股 × 1 元；美股 1.5 股 × −0.5 美元 × 30.33 = −22.7475，先取整再加。昨天的市值是 100,000 + 454.95。
	if got := sum.String(); got != "977 0.97 false 2026-12-23" {
		t.Errorf("合計 %s", got)
	}
	// 沒有新的狀況就不再查，A3 是自己填的也一樣。
	before := e.count("")
	get("u")
	if n := e.count("") - before; n != 0 {
		t.Errorf("又連線 %d 次", n)
	}
	// 只剩知道的持股，才是完整的。下市的 A5 還有持股，但沒有當天的漲跌，不影響。
	testdb.Exec(t, s, "DELETE FROM stock_transactions WHERE stock_id IN ('A2', 'A3', 'A4')")
	if _, sum = get("u"); sum.String() != "977 0.97 true 2026-12-23" {
		t.Errorf("都知道時 %s", sum)
	}
	// 有一檔沒有匯率可以換算，合計就是不知道，不能拿少了一檔的數字當成全部。
	testdb.Exec(t, s, "UPDATE exchange_rates SET rate_to_twd = 'Infinity'")
	if rows, sum = get("u"); sum.String() != "null null false null" || rows["US1"].String() != "10 -0.5 -5 null 2026-12-22" {
		t.Errorf("沒有匯率時 %s，%s", sum, rows["US1"])
	}
	if _, sum = get("empty"); sum.String() != "null null true null" {
		t.Errorf("沒有持股時 %s", sum)
	}
	// 改了股價立刻不算，改回來又認得。
	for price, want := range map[string]string{"101.5": unknown, "101": "100 1 1 1000 2026-12-23"} {
		if w := a.Do("u", "PUT", "/api/stocks/A1", `{"currentPrice":`+price+`}`); w.Code != 200 {
			t.Fatal(w.Body)
		}
		if rows, _ = get("u"); rows["A1"].String() != want {
			t.Errorf("改成 %s 後得到 %s", price, rows["A1"])
		}
	}
}

// 當天買進的從買價算起，賣出的算到賣價。台股的交易日是 12 月 23 日，昨收 100、現價 101；美股是 22 日，昨收 10、現價 9.5。
func TestDayGain(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	e := &exchange{}
	for name, c := range map[string]struct {
		market, trades string // 每筆是「日期 b或s 股數 單價」
		dividend       string // 沒有入帳的配股日期
		gain, sum      string
	}{
		"昨天就有":        {"TW", "01-05 b 10 5", "", "10", "10 1 true 2026-12-23"},
		"今天加買":        {"TW", "12-22 b 10 5, 12-23 b 5 99", "", "20", "20 1.34 true 2026-12-23"},
		"今天第一次買":      {"TW", "12-23 b 5 103", "", "-10", "-10 -1.94 true 2026-12-23"},
		"今天賣一部分":      {"TW", "01-05 b 10 5, 12-23 s 4 103", "", "18", "18 1.8 true 2026-12-23"},
		"今天賣光":        {"TW", "01-05 b 10 5, 12-23 s 10 98", "", "-20", "-20 -2 true 2026-12-23"},
		"今天賣光又買回":     {"TW", "01-05 b 10 5, 12-23 s 10 98, 12-23 b 10 97", "", "20", "20 1.02 true 2026-12-23"},
		"當沖":          {"TW", "12-23 b 5 99, 12-23 s 5 103", "", "20", "20 4.04 true 2026-12-23"},
		"先賣後買的當沖":     {"TW", "12-23 s 5 103, 12-23 b 5 99", "", "20", "20 4.04 true 2026-12-23"},
		"昨天賣光":        {"TW", "01-05 b 10 5, 12-22 s 10 98", "", "null", "null null true null"},
		"下一個交易日才買":    {"TW", "12-24 b 10 50", "", "0", "0 null true 2026-12-23"},
		"下一個交易日才賣光":   {"TW", "01-05 b 10 5, 12-24 s 10 50", "", "10", "10 1 true 2026-12-23"},
		"今天配股":        {"TW", "01-05 b 10 5, 12-23 b 2 0", "", "null", "null null false null"},
		"今天配股、只有股利紀錄": {"TW", "01-05 b 10 5", "12-23", "null", "null null false null"},
		"昨天配股":        {"TW", "01-05 b 10 5", "12-22", "12", "12 1 true 2026-12-23"},
		"今天減資":        {"TW", "01-05 b 10 5, 12-23 s 4 0", "", "null", "null null false null"},
		"今天賣超":        {"TW", "01-05 b 2 5, 12-23 s 5 103", "", "null", "null null false null"},
		"美股":          {"US", "01-05 b 2 5, 12-22 b 1.5 9.8", "", "-44", "-44 -4.18 true 2026-12-22"}, // −1.45 美元 × 30.33
		"美股記成台北的日期":   {"US", "01-05 b 2 5, 12-23 b 1.5 9.8", "", "-30", "-30 -4.95 true 2026-12-22"},
	} {
		t.Run(name, func(t *testing.T) {
			user := strings.ReplaceAll(t.Name(), "/", "-")
			testdb.User(t, s, user)
			testdb.Exec(t, s, "INSERT INTO exchange_rates (user_id, currency, rate_to_twd) VALUES ($1, 'USD', '30.33')", user)
			id := fmt.Sprintf("G%x", len(e.seen)) // 每一檔的代號不同
			addStock(t, s, user, user, c.market, map[string]float64{"TW": 101, "US": 9.5}[c.market])
			testdb.Exec(t, s, "UPDATE stocks SET symbol = $2 WHERE id = $1", user, id)
			for i, row := range strings.Split(c.trades, ", ") {
				var day, kind string
				var shares, price float64
				if _, err := fmt.Sscan(row, &day, &kind, &shares, &price); err != nil {
					t.Fatal(err)
				}
				testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, type, shares, price, fee, tax, date, created_at) VALUES ($1, $2, $2, $3, $4, $5, 20, 3, $6, $7)`,
					fmt.Sprint(user, i), user, map[string]string{"b": "buy", "s": "sell"}[kind], shares, price, "2026-"+day, i)
			}
			if c.dividend != "" {
				testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares) VALUES ($1, $1, $1, $2, 0, 2)`, user, "2026-"+c.dividend)
			}
			a, d := daySite(t, s, e, "stock-price")
			for range 2 {
				a.Do(user, "GET", "/api/stocks", "")
				d.Tasks.Wait()
			}
			rows, sum := readDays(t, a.Do(user, "GET", "/api/stocks", ""))
			if got := show(rows[user].DayGainTwd); got != c.gain || sum.String() != c.sum {
				t.Errorf("得到 %s，合計 %s，應為 %s，%s", got, sum, c.gain, c.sum)
			}
		})
	}
}

// 今天賣光的股票也要補查昨收，不知道時合計不完整。
func TestDayGainSoldOut(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testdb.User(t, s, "u")
	hold(t, s, "u", "Z1", "TW", 101, 10)
	testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, type, shares, price, date) VALUES ('x', 'u', 'Z1', 'sell', 10, 103, '2026-12-23')`)
	a, d := daySite(t, s, &exchange{}, "stock-price")
	if _, sum := readDays(t, a.Do("u", "GET", "/api/stocks", "")); sum.String() != "null null false null" {
		t.Errorf("補查以前 %s", sum)
	}
	d.Tasks.Wait()
	if _, sum := readDays(t, a.Do("u", "GET", "/api/stocks", "")); sum.String() != "30 3 true 2026-12-23" {
		t.Errorf("補查以後 %s", sum)
	}
}

// 補查同一檔同時只問一次，失敗後暫停，關閉自動更新或由別的程式執行時不查。
func TestDayBackground(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testdb.User(t, s, "u")
	for i := range 5 {
		hold(t, s, "u", fmt.Sprintf("B%d", i), "TW", 101, 1)
	}
	e := &exchange{}
	a, d := daySite(t, s, e, "stock-price")
	testdb.Together(testdb.Workers, func(int) { a.Do("u", "GET", "/api/stocks", "") })
	d.Tasks.Wait()
	for i := range 5 {
		if n := e.count(fmt.Sprintf("stockNo=B%d", i)); n != 1 {
			t.Errorf("B%d 查了 %d 次", i, n)
		}
	}
	if _, sum := readDays(t, a.Do("u", "GET", "/api/stocks", "")); sum.String() != "5 1 true 2026-12-23" {
		t.Errorf("補查後 %s", sum)
	}

	broken := &exchange{down: true}
	a, d = daySite(t, s, broken, "stock-price")
	for range 3 {
		readDays(t, a.Do("u", "GET", "/api/stocks", ""))
		d.Tasks.Wait()
	}
	if n := broken.count(""); n != 3 { // 第一檔的開市日最多試三次，之後整個市場暫停
		t.Errorf("斷線時連線 %d 次", n)
	}

	idle := &exchange{}
	a, d = daySite(t, s, idle, "")
	readDays(t, a.Do("u", "GET", "/api/stocks", ""))
	testdb.Exec(t, s, "UPDATE system_settings SET stock_auto_update_enabled = 0")
	a, d2 := daySite(t, s, idle, "stock-price")
	readDays(t, a.Do("u", "GET", "/api/stocks", ""))
	d.Tasks.Wait()
	d2.Tasks.Wait()
	if n := idle.count(""); n != 0 {
		t.Errorf("不該補查卻連線 %d 次", n)
	}
}

// 畫面靠 dayChangePending 決定要不要過幾秒再讀一次。查完、查不到或不會查的時候都要是 false，才不會一直重讀。
func TestDayPending(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testdb.User(t, s, "u")
	testdb.User(t, s, "empty")
	hold(t, s, "u", "P1", "TW", 101, 1)
	hold(t, s, "u", "P2", "TW", 88, 1) // 使用者自己填的價格，查過也不知道漲跌
	reads := func(name string, e *exchange, jobs string, want ...bool) {
		t.Helper()
		a, d := daySite(t, s, e, jobs)
		for i, pending := range want {
			if _, sum := readDays(t, a.Do("u", "GET", "/api/stocks", "")); sum.DayChangePending != pending {
				t.Errorf("%s：第 %d 次讀取得到 %v", name, i+1, sum.DayChangePending)
			}
			d.Tasks.Wait()
		}
		if _, sum := readDays(t, a.Do("empty", "GET", "/api/stocks", "")); sum.DayChangePending {
			t.Errorf("%s：沒有持股的人也在等", name)
		}
	}
	reads("查得到", &exchange{}, "stock-price", true, false, false)
	reads("連不上", &exchange{down: true}, "stock-price", true, false, false)
	reads("不是由 Go 執行", &exchange{}, "", false)
	testdb.Exec(t, s, "UPDATE system_settings SET stock_auto_update_enabled = 0")
	reads("管理員關掉自動更新", &exchange{}, "stock-price", true, false)
}

// 已賣出損益和損益頁相同，總報酬是畫面上三個數字的和。帳面損益已經扣掉賣出的手續費與稅，和舊的 totalPL 不同。包含賣光又買回、外幣與配股。
func TestTotalReturn(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testdb.User(t, s, "u")
	a, _ := daySite(t, s, &exchange{}, "")
	testdb.Exec(t, s, "INSERT INTO exchange_rates (user_id, currency, rate_to_twd) VALUES ('u', 'USD', '31.337')")
	for _, id := range []string{"T1", "T2"} {
		addStock(t, s, "u", id, "TW", 33.35)
	}
	addStock(t, s, "u", "U1", "US", 12.34)
	n := 0
	trade := func(stock, kind string, shares, price float64, date string) {
		n++
		testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, type, shares, price, fee, tax, date, created_at) VALUES ($1, 'u', $2, $3, $4, $5, 1.3, 0.2, $6, $7)`,
			fmt.Sprintf("t%03d", n), stock, kind, shares, price, date, n)
	}
	for i := range 9 { // 每一筆的零頭都不同
		day := fmt.Sprintf("2026-0%d-", i+1)
		for _, stock := range []string{"T1", "T2", "U1"} {
			trade(stock, "buy", 7, 30.11, day+"02")
			trade(stock, "sell", 3, 31.27+float64(i)/7, day+"03")
			trade(stock, "sell", 4, 29.9, day+"04") // 賣光
		}
	}
	trade("T1", "buy", 11, 30, "2026-11-02") // 又買回
	trade("U1", "buy", 2.5, 10, "2026-11-02")
	testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares) VALUES ('d1', 'u', 'T1', '2026-07-01', 12.5, 3), ('d2', 'u', 'U1', '2026-07-01', 0.77, 0)`)
	rows, sum := readDays(t, a.Do("u", "GET", "/api/stocks", ""))
	report, err := stocks.LoadRealized(t.Context(), s.Pool, testapi.Start, "u", stocks.RealizedOptions{})
	if err != nil || len(report.Entries) != 54 {
		t.Fatal(len(report.Entries), err)
	}
	each := map[string]float64{}
	for _, entry := range report.Entries {
		each[entry.StockID] += entry.RealizedPLTWD
	}
	for id, row := range rows {
		if row.RealizedPLTwd != each[id] || each[id] == 0 {
			t.Errorf("%s 已賣出 %v，損益頁是 %v", id, row.RealizedPLTwd, each[id])
		}
	}
	if sum.RealizedTwd != report.Summary.TotalRealizedPLTWD {
		t.Errorf("已賣出 %v，損益頁是 %v", sum.RealizedTwd, report.Summary.TotalRealizedPLTWD)
	}
	if sum.TotalReturnTwd != sum.BookProfitTwd+sum.RealizedTwd+sum.TotalDividendTwd || sum.TotalDividendTwd == 0 || sum.BookProfitTwd == 0 || sum.BookProfitTwd == sum.TotalPL {
		t.Errorf("總報酬 %+v 加不起來", sum)
	}
}

// 共用帳本用帳本的持股，檢視者也看得到。別人的持股不會混進來。
func TestDayChangeShared(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	for _, id := range []string{"owner", "viewer", "stranger"} {
		testdb.User(t, s, id)
	}
	testdb.Exec(t, s, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at) VALUES ('home', '家用', 'owner', 'data', 'Pacific/Honolulu', 1, 1)`)
	testdb.Exec(t, s, `INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ('home', 'owner', 'owner'), ('home', 'viewer', 'viewer')`)
	hold(t, s, "data", "S1", "TW", 101, 10)
	hold(t, s, "viewer", "P1", "TW", 101, 7)
	a, d := daySite(t, s, &exchange{}, "stock-price")
	for range 2 {
		a.Do("viewer", "GET", "/api/stocks", "", "X-Ledger-Id", "home")
		a.Do("viewer", "GET", "/api/stocks", "")
		d.Tasks.Wait()
	}
	// 帳本在火奴魯魯還是 22 日，交易日仍照台灣。
	rows, sum := readDays(t, a.Do("viewer", "GET", "/api/stocks", "", "X-Ledger-Id", "home"))
	if len(rows) != 1 || rows["S1"].String() != "100 1 1 10 2026-12-23" || sum.String() != "10 1 true 2026-12-23" {
		t.Errorf("共用帳本 %v %s", rows, sum)
	}
	if rows, sum = readDays(t, a.Do("viewer", "GET", "/api/stocks", "")); len(rows) != 1 || sum.String() != "7 1 true 2026-12-23" {
		t.Errorf("個人帳本 %v %s", rows, sum)
	}
	if w := a.Do("stranger", "GET", "/api/stocks", "", "X-Ledger-Id", "home"); w.Code != 403 && w.Code != 404 {
		t.Errorf("不是成員得到 %d", w.Code)
	}
}
