package quoteapi

import (
	"context"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// signedIn 代替登入與帳本檢查，那兩部分由 auth、ledger 的測試和雙站比對負責。
type signedIn struct{ auth.Identity }

func (s signedIn) Authenticate(*http.Request) (auth.Identity, error)     { return s.Identity, nil }
func (signedIn) CheckAdmin(*http.Request, auth.Identity, bool) error     { return nil }
func (signedIn) IsDataPath(string) bool                                  { return false }
func (signedIn) PersonalJobs(*http.Request, auth.Identity) (bool, error) { return true, nil }
func (s signedIn) Resolve(*http.Request, auth.Identity, bool) (auth.Identity, error) {
	return s.Identity, nil
}
func (signedIn) Audit(context.Context, *http.Request, auth.Identity, string) error { return nil }

// market 是錄好的回應，鍵值是網址要包含的文字。內容是空字串代表斷線，沒有列出的一律 404。
type market struct {
	mu      sync.Mutex
	replies map[string]string
	calls   atomic.Int64
	delay   time.Duration
}

func (m *market) RoundTrip(r *http.Request) (*http.Response, error) {
	m.calls.Add(1)
	time.Sleep(m.delay)
	m.mu.Lock()
	defer m.mu.Unlock()
	for key, body := range m.replies {
		if strings.Contains(r.URL.String(), key) {
			if body == "" {
				return nil, errors.New("斷線")
			}
			return &http.Response{StatusCode: 200, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(body))}, nil
		}
	}
	return &http.Response{StatusCode: 404, Header: http.Header{}, Body: http.NoBody}, nil
}

type fixture struct {
	http.Handler
	d *core.Deps
	*market
	ms atomic.Int64
}

// tradingDay 是 2026-12-23（星期三）台北時間 10:00。
var tradingDay = time.Date(2026, 12, 23, 2, 0, 0, 0, time.UTC)

func setup(s *store.Store, replies, env map[string]string) *fixture {
	f := &fixture{market: &market{replies: replies}}
	f.ms.Store(tradingDay.UnixMilli())
	who := signedIn{auth.Identity{OwnerID: "u", ActorID: "u"}}
	f.d = &core.Deps{
		Store: s, Log: slog.New(slog.DiscardHandler), Env: config.FromMap(env), HTTP: &http.Client{Transport: f.market},
		Now: func() time.Time { return time.UnixMilli(f.ms.Load()) }, Access: &access.Guard{Auth: who, Ledgers: who},
	}
	rt := httpapi.NewRouter("stocks,admin", http.NotFoundHandler())
	Register(rt, f.d)
	RegisterAdmin(rt, f.d)
	f.Handler = rt
	return f
}

func (f *fixture) check(t *testing.T, method, path, body string, status int, want string) {
	t.Helper()
	w := httptest.NewRecorder()
	f.ServeHTTP(w, httptest.NewRequestWithContext(t.Context(), method, path, strings.NewReader(body)))
	if w.Code != status || w.Body.String() != want {
		t.Errorf("%s %s %s\n得到 %d %s\n應為 %d %s", method, path, body, w.Code, w.Body, status, want)
	}
}

const (
	twseList = `[{"Code":"2881","Name":"富邦金","ClosingPrice":"42.75","OpeningPrice":"42","HighestPrice":"43","LowestPrice":"41.5","Change":"-0.25","TradeVolume":"1200","Date":"20260112"},
		{"Code":"0000","Name":"沒有成交","ClosingPrice":"--"}]`
	tpexList = `[{"SecuritiesCompanyCode":"6488","CompanyName":"環球晶","Close":"400"}]`
	live2330 = `{"msgArray":[{"c":"2330","n":"台積電","z":"1050.0","y":"1040","d":"20261223","t":"10:00:05"}]}`
	aapl     = `{"chart":{"result":[{"meta":{"symbol":"AAPL","shortName":"Apple","regularMarketPrice":212.34,"regularMarketTime":1735828200}}]}}`
)

func TestSearch(t *testing.T) {
	f := setup(nil, map[string]string{"STOCK_DAY_ALL": twseList, "tpex_mainboard": tpexList}, nil)
	f.check(t, "GET", "/api/twse/search?q=+", "", 200, `[]`)
	f.check(t, "GET", "/api/twse/search", "", 200, `[]`)
	f.check(t, "GET", "/api/twse/search?q="+strings.Repeat("%F0%9F%8C%95", 11), "", 400, `{"error":"查詢字串過長"}`) // 表情符號算兩個字
	f.check(t, "GET", "/api/twse/search?q=88", "", 200, `[{"closingPrice":42.75,"name":"富邦金","symbol":"2881"},{"closingPrice":400,"name":"環球晶","symbol":"6488"}]`)
	f.check(t, "GET", "/api/twse/search?q=%E5%AF%8C%E9%82%A6", "", 200, `[{"closingPrice":42.75,"name":"富邦金","symbol":"2881"}]`)
	f.check(t, "GET", "/api/twse/search?q=%zz;", "", 200, `[]`)
	many := strings.Repeat(`{"Code":"1","Name":"n"},`, 12)
	f = setup(nil, map[string]string{"STOCK_DAY_ALL": "[" + many + `{"Code":"2"}]`}, nil)
	f.check(t, "GET", "/api/twse/search?q=1", "", 500, `{"error":"搜尋失敗：Cannot read properties of undefined (reading 'includes')"}`)
	f = setup(nil, map[string]string{"STOCK_DAY_ALL": "[" + strings.TrimSuffix(many, ",") + "]"}, nil)
	f.check(t, "GET", "/api/twse/search?q=1", "", 200, "["+strings.TrimSuffix(strings.Repeat(`{"closingPrice":0,"name":"n","symbol":"1"},`, 10), ",")+"]")
}

func TestTWSEStock(t *testing.T) {
	f := setup(nil, map[string]string{
		"STOCK_DAY_ALL": twseList, "tpex_mainboard": tpexList, "tse_2330.tw": live2330,
		"date=20260112&stockNo=2330": `{"stat":"OK","data":[["115/01/12","1","1","1,000","1,010","990","1,005"]]}`,
		"d=115%2F01%2F12&stkno=6488": `{"stkName":"環球晶","aaData":[["115/01/12","1","1","400","410","390","405"]]}`,
	}, nil)
	f.check(t, "GET", "/api/twse/stock/%20", "", 400, `{"error":"請輸入股票代號"}`)
	f.check(t, "GET", "/api/twse/stock/!", "", 400, `{"error":"股票代號格式不正確"}`)
	f.check(t, "GET", "/api/twse/stock/a%C5%BF", "", 400, `{"error":"股票代號格式不正確"}`)
	f.check(t, "GET", "/api/twse/stock/2330?realtime=1&date=20260112", "", 200,
		`{"closingPrice":1050,"dataDate":"2026/12/23","dataTime":"10:00","found":true,"isRealtime":true,"name":"台積電","priceSource":"realtime","priceType":"即時成交價","symbol":"2330","timestamp":1797991200000}`)
	f.check(t, "GET", "/api/twse/stock/2330?date=2026-01-12", "", 200,
		`{"closingPrice":1005,"dataDate":"2026/01/12","dataTime":"","found":true,"highestPrice":1010,"isRealtime":false,"lowestPrice":990,"name":"2330","openingPrice":1000,"priceSource":"close","priceType":"收盤價","symbol":"2330"}`)
	f.check(t, "GET", "/api/twse/stock/6488?date=20260112", "", 200,
		`{"closingPrice":405,"dataDate":"2026/01/12","dataTime":"","found":true,"highestPrice":410,"isRealtime":false,"lowestPrice":390,"name":"環球晶","openingPrice":400,"priceSource":"close","priceType":"收盤價（櫃買）","symbol":"6488"}`)
	f.check(t, "GET", "/api/twse/stock/2881?realtime=1&date=20260112", "", 200,
		`{"change":-0.25,"closingPrice":42.75,"dataDate":"2026/01/12","dataTime":"","found":true,"highestPrice":43,"isRealtime":false,"lowestPrice":41.5,"name":"富邦金","openingPrice":42,"priceType":"收盤價","symbol":"2881","volume":1200}`)
	f.check(t, "GET", "/api/twse/stock/9999", "", 200, `{"found":false}`)
}

func TestQuote(t *testing.T) {
	f := setup(nil, map[string]string{
		"STOCK_DAY_ALL": twseList, "tse_2330.tw": live2330, "chart/AAPL": aapl, "q=AAPL": `{"quotes":[{"symbol":"AAPL","longname":"Apple Inc.","quoteType":"EQUITY"}]}`,
		"chart/VOO": strings.ReplaceAll(aapl, "AAPL", "VOO"), "chart/GONE": `{"chart":{"result":null}}`, "chart/HTML": "<html><body>維護中</body></html>", "chart/DOWN": "",
	}, nil)
	f.check(t, "GET", "/api/stocks/quote?symbol=!", "", 400, `{"error":"股票代號格式不正確","status":"invalid"}`)
	f.check(t, "GET", "/api/stocks/quote?symbol=2330", "", 200,
		`{"status":"ok","market":"TW","currency":"TWD","symbol":"2330","name":"台積電","stockType":"stock","currentPrice":1050,"priceSource":"realtime","priceType":"即時成交價","dataDate":"2026/12/23","dataTime":"10:00"}`)
	f.check(t, "GET", "/api/stocks/quote?symbol=2881", "", 200,
		`{"status":"ok","market":"TW","currency":"TWD","symbol":"2881","name":"富邦金","stockType":"stock","currentPrice":42.75,"priceSource":"close","priceType":"收盤價","dataDate":"","dataTime":""}`)
	f.check(t, "GET", "/api/stocks/quote?symbol=0000", "", 200, `{"error":"找不到此股票代號","status":"not_found"}`)
	const rest = `"stockType":"stock","currentPrice":212.34,"priceSource":"yahoo","priceType":"Yahoo Finance","dataDate":"2025-01-02","dataTime":"2025-01-02T14:30:00.000Z"}`
	f.check(t, "GET", "/api/stocks/quote?market=us&symbol=aapl", "", 200, `{"status":"ok","market":"US","currency":"USD","symbol":"AAPL","name":"Apple Inc.",`+rest)
	f.check(t, "GET", "/api/stocks/quote?market=US&symbol=VOO", "", 200, `{"status":"ok","market":"US","currency":"USD","symbol":"VOO","name":"Apple",`+rest)
	f.check(t, "GET", "/api/stocks/quote?market=US&symbol=GONE", "", 200, `{"error":"找不到此美股代號","status":"not_found"}`)
	for symbol, reason := range map[string]string{
		"NOPE": "Yahoo Finance HTTP 404", "DOWN": "fetch failed", "HTML": `Unexpected token '<', \"<html><bod\"... is not valid JSON`,
	} {
		f.check(t, "GET", "/api/stocks/quote?market=US&symbol="+symbol, "", 503, `{"error":"股價服務暫時無法回應：`+reason+`","status":"service_unavailable"}`)
	}
}

func addStock(t *testing.T, s *store.Store, id, owner, market, symbol string, price float64, delisted int) {
	t.Helper()
	testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, market, name, shares, avg_cost, currency, account_id, created_at, updated_at, current_price, stock_type, delisted)
		VALUES ($1, $2, $3, $4, $1 || '名稱', 0, 0, 'TWD', '', 1, 1, $5, 'stock', $6)`, id, owner, symbol, market, price, delisted)
}

func TestBatchFetch(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	testdb.User(t, s, "other")
	addStock(t, s, "a", "u", "TW", "2330", 1, 0)
	addStock(t, s, "b", "u", "TW", "9999", 1, 0)
	addStock(t, s, "c", "u", "US", "AAPL", 1, 0)
	addStock(t, s, "d", "u", "US", "NOPE", 1, 0)
	addStock(t, s, "e", "u", "TW", "2330", 1, 1)
	addStock(t, s, "f", "other", "TW", "2330", 1, 0)
	f := setup(s, map[string]string{"tse_2330.tw": live2330, "chart/AAPL": aapl}, nil)
	const (
		a = `{"stockId":"a","symbol":"2330","status":"ok","currentPrice":1050,"priceSource":"realtime","priceType":"即時成交價","fetchedAt":"2026-12-23T02:00:00.000Z"}`
		b = `{"stockId":"b","symbol":"9999","status":"failed","error":"查詢失敗"}`
		c = `{"stockId":"c","symbol":"AAPL","market":"US","status":"ok","currentPrice":212.34,"priceSource":"yahoo","priceType":"Yahoo Finance","fetchedAt":"2026-12-23T02:00:00.000Z"}`
		d = `{"stockId":"d","symbol":"NOPE","status":"failed","error":"Yahoo Finance HTTP 404"}`
	)
	for body, want := range map[string]string{
		``: a + "," + b + "," + c + "," + d, `{"stockIds":[],"market":""}`: a + "," + b + "," + c + "," + d, `{"stockIds":["",""]}`: a + "," + b + "," + c + "," + d,
		`{"market":"US"}`: c + "," + d, `{"stockIds":["a","c","e","f"]}`: a + "," + c, `{"stockIds":["a","c"],"market":"tw"}`: a,
		`{"stockIds":[null]}`: "", `{"stockIds":[{}]}`: "", `{"stockIds":[0,false,true,5]}`: "",
	} {
		f.check(t, "POST", "/api/stocks/batch-fetch", body, 200, `{"results":[`+want+`]}`)
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM stocks WHERE current_price <> 1"); n != 0 {
		t.Error("查價不應寫入資料庫")
	}
}

func TestBatchPrice(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	testdb.User(t, s, "other")
	addStock(t, s, "a", "u", "TW", "1", 10, 0)
	addStock(t, s, "b", "u", "TW", "2", 20, 1)
	addStock(t, s, "c", "u", "TW", "3", 30, 0)
	addStock(t, s, "x", "other", "TW", "4", 40, 0)
	f := setup(s, nil, nil)
	const path = "/api/stocks/batch-price"
	saved := func(want string) {
		t.Helper()
		if got := testdb.One[string](t, s, "SELECT string_agg(id || trim_scale(current_price) || '/' || delisted || '/' || (updated_at = $1)::int, ' ' ORDER BY id) FROM stocks", tradingDay.UnixMilli()); got != want {
			t.Errorf("存成 %s，應為 %s", got, want)
		}
	}
	const badPrice = `{"error":"股價必須為大於或等於 0 的數字"}`
	f.check(t, "POST", path, `{"updates":"bad"}`, 400, `{"error":"無效資料"}`)
	f.check(t, "POST", path, ``, 400, `{"error":"無效資料"}`)
	f.check(t, "POST", path, `{"updates":[]}`, 200, `{"ok":true,"updated":0}`)
	f.check(t, "POST", path, `{"updates":[{"currentPrice":1},"x",{"stockId":"x","currentPrice":1},{"stockId":"missing","currentPrice":-1}]}`, 200, `{"ok":true,"updated":0}`)
	saved("a10/0/0 b20/1/0 c30/0/0 x40/0/0")
	// 沒有送股價時保留原價。同一檔出現兩次時，後面的以前面的結果為準。
	f.check(t, "POST", path, `{"updates":[{"stockId":"a","currentPrice":"12.345678901234567"},{"id":"a","delisted":true},{"stockId":"b","currentPrice":null,"delisted":false}]}`, 200, `{"ok":true,"updated":3}`)
	saved("a12.345678901234567/1/1 b20/0/1 c30/0/0 x40/0/0")
	// 和 Node 相同：有問題的那筆之前已經寫入，之後的不處理。
	f.check(t, "POST", path, `{"updates":[{"stockId":"a","currentPrice":0},{"stockId":"b","currentPrice":-1},{"stockId":"c","currentPrice":5}]}`, 400, badPrice)
	saved("a0/1/1 b20/0/1 c30/0/0 x40/0/0")
	f.check(t, "POST", path, `{"updates":[{"stockId":"a","currentPrice":1},null,{"stockId":"b","currentPrice":-1}]}`, 500, `{"error":"伺服器發生錯誤，請稍後再試"}`)
	saved("a1/1/1 b20/0/1 c30/0/0 x40/0/0")
	// 舊版 App 的格式不支援下市狀態。
	f.check(t, "POST", path, `{"prices":[{"id":"c","currentPrice":31,"delisted":true}]}`, 200, `{"ok":true,"updated":1}`)
	f.check(t, "POST", path, `{"prices":[{"id":"c","currentPrice":32},null]}`, 500, `{"error":"伺服器發生錯誤，請稍後再試"}`)
	f.check(t, "POST", path, `{"updates":[{"stockId":"c","currentPrice":"abc"}]}`, 400, badPrice)
	saved("a1/1/1 b20/0/1 c31/0/1 x40/0/0")
}

// 一個請求改股價，其他 19 個只改下市狀態。後者要讀出原價再寫回去，沒有鎖就會蓋掉新的股價。
func TestBatchPriceKeepsConcurrentPrice(t *testing.T) {
	const price = "SELECT current_price FROM stocks WHERE id = 'a'"
	prepare := func(t *testing.T) *store.Store {
		s := testdb.NewSize(t, testdb.Workers)
		testdb.User(t, s, "u")
		addStock(t, s, "a", "u", "TW", "1", 10, 0)
		testdb.Warm(t, s, testdb.Workers)
		return s
	}
	t.Run("不上鎖的對照組", func(t *testing.T) { // 照 Node 的步驟先讀再寫：全部讀完，先寫新股價，再寫其他人讀到的原價
		s := prepare(t)
		var read sync.WaitGroup
		read.Add(testdb.Workers)
		changed := make(chan struct{})
		testdb.Together(testdb.Workers, func(i int) {
			value := testdb.One[float64](t, s, price)
			read.Done()
			read.Wait()
			if i == 0 {
				value = 77
				defer close(changed)
			} else {
				<-changed
			}
			if _, err := s.Pool.Exec(t.Context(), "UPDATE stocks SET current_price = $1 WHERE id = 'a'", value); err != nil {
				t.Error(err)
			}
		})
		if got := testdb.One[float64](t, s, price); got != 10 {
			t.Errorf("對照組沒有重現股價被蓋掉，得到 %v", got)
		}
	})
	t.Run("上鎖", func(t *testing.T) {
		s := prepare(t)
		f := setup(s, nil, nil)
		waiting, release := hold(t, s, "SELECT FROM stocks WHERE id = 'a'")
		var done sync.WaitGroup
		done.Go(func() {
			got := testdb.Statuses(testdb.Contend(t, s, f, func(i int) *http.Request {
				body := `{"updates":[{"stockId":"a","delisted":false}]}`
				if i == 0 {
					body = `{"updates":[{"stockId":"a","currentPrice":77}]}`
				}
				return httptest.NewRequestWithContext(t.Context(), "POST", "/api/stocks/batch-price", strings.NewReader(body))
			}))
			if got[200] != testdb.Workers {
				t.Errorf("得到 %v", got)
			}
		})
		waiting(testdb.Workers)
		release()
		done.Wait()
		if got := testdb.One[float64](t, s, price); got != 77 {
			t.Errorf("股價是 %v，應為 77", got)
		}
	})
}

func TestHistory(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	testdb.User(t, s, "other")
	addStock(t, s, "a", "u", "TW", " 2330 ", 1, 0)
	addStock(t, s, "blank", "u", "TW", " ", 1, 0)
	addStock(t, s, "us", "u", "US", "AAPL", 1, 0)
	addStock(t, s, "x", "other", "TW", "2330", 1, 0)
	testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, fee, tax, created_at) VALUES
		('t2', 'u', 'a', '2026-01-13', 'sell', 5, 12.5, 0, 0, 2), ('t1', 'u', 'a', '2026-01-12', 'buy', 10, 11, 0, 0, 1), ('t0', 'u', 'a', '2026-01-11', 'buy', 1, 1, 0, 0, 0)`)
	f := setup(s, map[string]string{
		"date=20260101&stockNo=2330": `{"stat":"OK","data":[["115/01/12","1,000","9","10","12","9","11"],["115/01/13","1","1","--","--","--","--"]]}`,
	}, nil)
	path := func(id, q string) string { return "/api/stocks/" + id + "/history" + q }
	const missing = `{"error":"股票不存在"}`
	const badDate = `{"error":"日期格式錯誤，請使用 YYYY-MM-DD"}`
	f.check(t, "GET", path("x", ""), "", 404, missing)
	f.check(t, "GET", path("blank", ""), "", 404, missing)
	f.check(t, "GET", path("us", "?from=bad"), "", 400, `{"error":"目前僅支援台股歷史 K 線資料"}`)
	for _, q := range []string{"?from=bad", "?to=2026-02-30", "?from=2026-01-02&to=2026-01-01", "?from=%zz", "?from=2027-01-01"} {
		f.check(t, "GET", path("a", q), "", 400, badDate)
	}
	f.check(t, "GET", path("a", "?from=2021-01-31&to=2026-02-01"), "", 400, `{"error":"查詢區間不可超過 5 年"}`)
	f.check(t, "GET", path("a", "?from=2026-01-12&to=2026-01-15"), "", 200,
		`{"symbol":"2330","name":"a名稱","market":"TW","from":"2026-01-12","to":"2026-01-15","candles":[{"date":"2026-01-12","open":10,"high":12,"low":9,"close":11,"volume":1000}],`+
			`"transactions":[{"id":"t1","date":"2026-01-12","type":"buy","shares":10,"price":11},{"id":"t2","date":"2026-01-13","type":"sell","shares":5,"price":12.5}]}`)
	f.check(t, "GET", path("a", "?from=2025-01-01&to=2025-01-02"), "", 503, `{"error":"歷史股價暫時無法取得，請稍後再試"}`)
}
