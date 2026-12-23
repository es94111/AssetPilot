package dividends

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const (
	twseList   = "TWT49U?"
	twseDetail = "TWT49UDetail?"
	yahoo      = "/v8/finance/chart/"
)

// market 是假的證交所與 Yahoo。replies 的鍵值是網址要包含的文字，值是內容、狀態碼或錯誤。
type market struct {
	mu      sync.Mutex
	replies map[string]any
	calls   []string
	waits   []time.Duration
	later   time.Duration    // 時鐘往後撥多少
	on      func(url string) // 每次連線時執行，還沒回應
}

func (m *market) RoundTrip(r *http.Request) (*http.Response, error) {
	address := r.URL.String()
	m.mu.Lock()
	m.calls = append(m.calls, address)
	reply, on := any(404), m.on
	for key, v := range m.replies {
		if strings.Contains(address, key) {
			reply = v
		}
	}
	m.mu.Unlock()
	if on != nil {
		on(address)
	}
	status, body := 200, ""
	switch v := reply.(type) {
	case error:
		return nil, v
	case int:
		status = v
	case string:
		body = v
	default:
		b, err := json.Marshal(v)
		if err != nil {
			return nil, err
		}
		body = string(b)
	}
	return &http.Response{StatusCode: status, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(body))}, nil
}

func (m *market) set(key string, reply any, later time.Duration) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if key != "" {
		m.replies[key] = reply
	}
	m.later = later
}

// take 取出到目前為止的連線與等待。
func (m *market) take() (calls []string, waits []time.Duration) {
	m.mu.Lock()
	defer m.mu.Unlock()
	calls, waits = m.calls, m.waits
	m.calls, m.waits = nil, nil
	return calls, waits
}

func (m *market) api(t testing.TB, s *store.Store) *testapi.API {
	return testapi.New(t, s, func(rt *httpapi.Router, d *core.Deps) {
		now := d.Now
		d.Now = func() time.Time {
			m.mu.Lock()
			defer m.mu.Unlock()
			return now().Add(m.later)
		}
		d.HTTP = &http.Client{Transport: m}
		From(d).wait = func(_ context.Context, d time.Duration) error {
			m.mu.Lock()
			defer m.mu.Unlock()
			m.waits = append(m.waits, d)
			return nil
		}
		Register(rt, d)
	})
}

type object = map[string]any

// exRight 是證交所清單的一列。
func exRight(date, symbol, value, kind string) []any {
	return []any{date, symbol, "名稱", "100", "98", value, kind, "", "", "", "", symbol + "," + date}
}

func listOf(rows ...[]any) object { return object{"stat": "OK", "data": append([][]any{}, rows...)} } // 沒有列時是空陣列，不是 null

func detailOf(cash, shares string) object {
	return object{"stat": "ok", "data": [][]any{{"2881", "名稱", cash, "", shares}}}
}

func yahooDividends(amounts map[string]float64) object {
	events := object{}
	for date, amount := range amounts {
		at, _ := time.Parse(time.DateOnly, date)
		events[date] = object{"date": at.Unix() + 14*3600, "amount": amount}
	}
	return object{"chart": object{"result": []any{object{"events": object{"dividends": events}}}}}
}

func dividends(t testing.TB, s *store.Store) string {
	t.Helper()
	return testdb.One[string](t, s, `SELECT COALESCE(string_agg(concat_ws(' ', stock_id, date, trim_scale(cash_dividend), trim_scale(stock_dividend_shares),
		COALESCE(account_id, '空'), note), E'\n' ORDER BY date, stock_id), '') FROM stock_dividends`)
}

func TestSync(t *testing.T) {
	s := testdb.New(t)
	seed(t, s)
	addTrades(t, s,
		trade{id: "a", date: "2026-01-02", shares: 1000, price: 5, account: "bank"},
		trade{id: "b", date: "2026-01-05", shares: 1, price: 5, account: "sec"},
		trade{id: "c", date: "2026-01-06", shares: 1, price: 5, account: "theirs"}, // 不是自己的帳戶不能用
		trade{id: "d", stock: "tw2", date: "2026-01-02", shares: 333, price: 5},
		trade{id: "e", stock: "tw2", date: "2026-08-03", shares: -400, price: 5},
		trade{id: "f", stock: "us", date: "2026-01-02", shares: 10.5, price: 5, account: "sec"})
	m := &market{replies: map[string]any{
		twseList: listOf(
			exRight("115年07月15日", "2330", "1,002.5", "息"),
			exRight("115年07月15日", "2330", "1,002.5", "息"), // 同一筆出現兩次，不列入略過
			exRight("115年07月20日", "2330", "3", "息"),       // 同一個月的第二次也要寫入
			exRight("115年07月16日", "2881", "9.9", "權息"),
			exRight("115年09月01日", "2881", "9.9", "權"), // 已經賣光
			exRight("114年12月31日", "2330", "9", "息"),   // 還沒買
			exRight("115年07月15日", "1101", "9", "息"),   // 沒有這檔，不列入略過
			exRight("看不懂", "2330", "9", "息"),
			exRight("115年10月01日", "2330", "0.0001", "息")), // 捨去後是 0
		twseDetail: detailOf("1.5元/股", "30.0股"),
		yahoo:      yahooDividends(map[string]float64{"2026-02-09": 0.255}),
	}}
	h := m.api(t, s)
	h.Want("u", "POST", api+"/sync", "", 200, `{"synced":4,"skipped":4,"needsReview":0,"errors":[]}`)
	want := `us 2026-02-09 2.68 0 sec Yahoo Finance自動同步（每股$0.255）
tw 2026-07-15 1004505 0 sec TWSE自動同步（每股$1002.5）
tw2 2026-07-16 499 9 空 TWSE自動同步（每股$1.5, 每千股配30股）；不滿一股的 0.99 股由公司折付現金，請依實際入帳金額調整
tw 2026-07-20 3006 0 sec TWSE自動同步（每股$3）`
	if got := dividends(t, s); got != want {
		t.Errorf("股利\n得到 %s\n應為 %s", got, want)
	}
	id := testdb.One[string](t, s, `SELECT id FROM stock_dividends WHERE stock_id = 'tw2'`)
	if got := buys(t, s, id); got != "2026-07-16 9@0 空 [SYNTH] 股票股利配發 | TWSE自動同步（每股$1.5, 每千股配30股）；不滿一股的 0.99 股由公司折付現金，請依實際入帳金額調整" {
		t.Errorf("配股的合成買進：%s", got)
	}
	calls, waits := m.take()
	if len(calls) != 3 || !strings.HasSuffix(calls[0], "&startDate=20260101&endDate=20261223") ||
		!strings.HasSuffix(calls[2], "&STK_NO=2881&T1=20260716") || !slices.Equal(waits, []time.Duration{detailGap}) {
		t.Errorf("連線 %q，等待 %v", calls, waits)
	}
	// 再同步一次什麼都不會增加，也不必連外。
	h.Want("u", "POST", api+"/sync", "", 200, `{"synced":0,"skipped":8,"needsReview":0,"errors":[]}`)
	if calls, waits = m.take(); len(calls)+len(waits) != 0 || dividends(t, s) != want {
		t.Errorf("第二次連線 %q，等待 %v\n%s", calls, waits, dividends(t, s))
	}
}

func TestSyncAnswersWithoutSources(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	m := &market{}
	h := m.api(t, s)
	h.Want("u", "POST", api+"/sync", "", 200, `{"synced":0,"skipped":0,"needsReview":0,"errors":[]}`)
	testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, market) VALUES ('tw', 'u', '2330', '', 'TW')`)
	h.Want("u", "POST", api+"/sync?year=", "", 200, `{"synced":0,"skipped":0,"needsReview":0,"errors":[],"message":"尚無交易紀錄"}`)
	for _, year := range []string{"2009", "2100", "abc", "-1", "99999999999999999999"} {
		h.Want("u", "POST", api+"/sync?year="+year, "", 400, `{"error":"year 參數必須為 2010-2099"}`)
	}
	if calls, _ := m.take(); len(calls) != 0 {
		t.Errorf("不應該連外：%q", calls)
	}
}

// 沒有指定年度時，台股從第一次買進的年度逐年查詢，每年之間停兩秒；美股一次查完。
func TestSyncRange(t *testing.T) {
	s := testdb.New(t)
	seed(t, s)
	addTrades(t, s, trade{id: "a", date: "2024-03-04", shares: 1, price: 5}, trade{id: "b", stock: "us", date: "2023-05-06", shares: 1, price: 5})
	m := &market{replies: map[string]any{twseList: listOf(), yahoo: yahooDividends(nil)}}
	h := m.api(t, s)
	for _, c := range []struct {
		query string
		years []string
		from  string // 美股的起始日，空字串代表用快取
		waits []time.Duration
	}{
		{"", []string{"20240101&endDate=20241231", "20250101&endDate=20251231", "20260101&endDate=20261223"}, "2023-05-06", []time.Duration{listGap, listGap}},
		{"?year=2025", []string{"20250101&endDate=20261223"}, "2025-01-01", nil}, // 結束日仍是今天，和 Node 相同
		{"?year=2025x", nil, "", nil},
	} {
		h.Want("u", "POST", api+"/sync"+c.query, "", 200, `{"synced":0,"skipped":0,"needsReview":0,"errors":[]}`)
		var want []string
		for _, year := range c.years {
			want = append(want, "startDate="+year)
		}
		if c.from != "" {
			at, _ := time.Parse(time.DateOnly, c.from)
			want = append(want, fmt.Sprintf("period1=%d", at.Unix()))
		}
		calls, waits := m.take()
		if !slices.EqualFunc(calls, want, strings.Contains) || !slices.Equal(waits, c.waits) {
			t.Errorf("%s 連線 %q\n應依序包含 %q；等待 %v", c.query, calls, want, waits)
		}
	}
}

// 清單與明細都快取 30 分鐘，查不到的結果不快取。
func TestSyncCache(t *testing.T) {
	s := testdb.New(t)
	seed(t, s)
	addTrades(t, s, trade{id: "a", date: "2026-01-02", shares: 1000, price: 5})
	m := &market{replies: map[string]any{twseList: 503, twseDetail: detailOf("1", "0")}}
	h := m.api(t, s)
	run := func(calls int) {
		t.Helper()
		testdb.Exec(t, s, "DELETE FROM stock_dividends")
		if w := h.Do("u", "POST", api+"/sync", ""); w.Code != 200 {
			t.Fatalf("得到 %d %s", w.Code, w.Body)
		}
		if got, _ := m.take(); len(got) != calls {
			t.Errorf("連線 %d 次，應為 %d 次：%q", len(got), calls, got)
		}
	}
	run(1)
	run(1) // 失敗不快取
	m.set(twseList, listOf(exRight("115年07月15日", "2330", "5", "權息")), 0)
	run(2)
	m.set("", nil, 29*time.Minute)
	run(0)
	m.set("", nil, 31*time.Minute)
	run(2)
}

// 證交所的清單或明細失敗時，其他來源照樣同步；Yahoo 失敗則整次失敗，什麼都不寫入。
// 明細失敗時，權息和權都要略過並列出，不能把清單上的「權值加息值」當成現金股利。
func TestSyncSourceFailures(t *testing.T) {
	refused := errors.New("連線失敗")
	good := listOf(exRight("115年07月15日", "2330", "5", "權息"), exRight("115年08月15日", "2881", "5", "權"), exRight("115年09月15日", "2881", "5", "息"))
	const usOnly, noList = `{"synced":1,"skipped":0,"needsReview":0,"errors":[]}`, `{"synced":1,"skipped":0,"needsReview":0,"errors":["台股 2026 年的除權息清單查詢失敗，請稍後再同步"]}`
	const noDetail = `{"synced":1,"skipped":3,"needsReview":3,"errors":["2330 2026-07-15 無法取得除權明細，請稍後再同步，或手動新增這次的股利","2881 2026-08-15 無法取得除權明細，請稍後再同步，或手動新增這次的股利",` +
		`"2881 2026-09-15 要等 2026-08-15 的除權入帳才能計算，請稍後再同步，或手動新增 2026-08-15 的股利"]}`
	for _, c := range []struct {
		name                string
		list, detail, yahoo any
		status              int
		want, rows          string
	}{
		{"清單連不上", refused, 404, nil, 200, noList, "1 3"},
		{"清單是 503", 503, 404, nil, 200, noList, "1 3"},
		{"清單不是 JSON", "<html>", 404, nil, 200, noList, "1 3"},
		{"清單的狀態不認得", object{"stat": "系統忙碌中"}, 404, nil, 200, noList, "1 3"},
		{"清單的內容不對", object{"stat": "OK", "data": []any{5}}, 404, nil, 200, noList, "1 3"},
		{"清單沒有內容", object{"stat": "OK"}, 404, nil, 200, noList, "1 3"},
		{"清單多一欄", listOf(append([]any{"1"}, good["data"].([][]any)[0]...)), 404, nil, 200, noList, "1 3"},
		{"這段期間沒有除權息", object{"stat": "很抱歉，沒有符合條件的資料!"}, 404, nil, 200, usOnly, "1 3"},
		{"日期太早", object{"stat": "查詢開始日期小於92年5月5日，請重新查詢!"}, 404, nil, 200, usOnly, "1 3"},
		{"明細連不上", good, refused, nil, 200, noDetail, "1 3"},
		{"明細沒有資料", good, object{"stat": "ok", "data": []any{}}, nil, 200, noDetail, "1 3"},
		{"Yahoo 失敗", good, detailOf("1", "10"), 502, 500, `{"error":"同步失敗：Yahoo Finance HTTP 502"}`, "0 3"},
	} {
		t.Run(c.name, func(t *testing.T) {
			s := testdb.New(t)
			seed(t, s)
			for _, stock := range []string{"tw", "tw2", "us"} {
				addTrades(t, s, trade{id: "b" + stock, stock: stock, date: "2026-01-02", shares: 100, price: 5})
			}
			if c.yahoo == nil {
				c.yahoo = yahooDividends(map[string]float64{"2026-02-09": 1})
			}
			m := &market{replies: map[string]any{twseList: c.list, twseDetail: c.detail, yahoo: c.yahoo}}
			m.api(t, s).Want("u", "POST", api+"/sync", "", c.status, c.want)
			if got := rows(t, s); got != c.rows {
				t.Errorf("共 %s，應為 %s", got, c.rows)
			}
		})
	}
}

// 沒有寫入的原因要全部列出，網頁才能讓使用者逐筆處理。
func TestSyncListsEveryError(t *testing.T) {
	s := testdb.New(t)
	seed(t, s)
	addTrades(t, s, trade{id: "a", date: "2026-01-02", shares: 100, price: 5})
	var list [][]any
	for month := range 12 {
		list = append(list, exRight(fmt.Sprintf("115年%d月9日", month+1), "2330", "5", "權"))
	}
	m := &market{replies: map[string]any{twseList: listOf(list...)}}
	got := testapi.Read[syncBody](t, m.api(t, s).Do("u", "POST", api+"/sync", ""), 200)
	if got.Skipped != 12 || len(got.Errors) != 12 || got.Errors[0] != "2330 2026-01-09 無法取得除權明細，請稍後再同步，或手動新增這次的股利" {
		t.Errorf("得到 %+v", got)
	}
}

// 對外查詢期間不能佔住交易或鎖，而且寫入前要用當時的資料重新判斷。
func TestSyncRechecksAfterFetching(t *testing.T) {
	const existing = `INSERT INTO stock_dividends (id, user_id, stock_id, date) VALUES ('d', 'u', 'tw', '2026-07-15')`
	const written, skipped = `{"synced":1,"skipped":0,"needsReview":0,"errors":[]}`, `{"synced":0,"skipped":1,"needsReview":0,"errors":[]}`
	for _, c := range []struct{ name, before, during, want, rows string }{
		{"沒有變動", "", "", written, "1 2"},
		{"期間有人新增同一筆", "", existing, skipped, "1 1"},
		{"期間賣光了", "", `UPDATE stock_transactions SET date = '2026-07-16'`, skipped, "0 1"},
		{"期間股票沒有交易了", "", `DELETE FROM stock_transactions`, skipped, "0 0"},
		// 一開始已經有這筆，不需要明細；上鎖後才發現被刪掉，要放掉鎖去查，再重來一次。
		{"期間既有的股利被刪除", existing, `DELETE FROM stock_dividends`, written, "1 2"},
	} {
		t.Run(c.name, func(t *testing.T) {
			s := testdb.New(t)
			seed(t, s)
			addTrades(t, s, trade{id: "a", date: "2026-01-02", shares: 100, price: 5})
			if c.before != "" {
				testdb.Exec(t, s, c.before)
			}
			m := &market{replies: map[string]any{twseList: listOf(exRight("115年07月15日", "2330", "5", "權息")), twseDetail: detailOf("1", "10")}}
			m.on = func(url string) {
				if n := testdb.One[int](t, s, `SELECT (SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND state LIKE 'idle in transaction%')
					+ (SELECT count(*) FROM pg_locks l JOIN pg_database d ON d.oid = l.database WHERE d.datname = current_database() AND l.locktype = 'advisory')`); n != 0 {
					t.Errorf("連線 %s 時還有 %d 個交易或鎖", url, n)
				}
				if c.during != "" && strings.Contains(url, twseList) {
					testdb.Exec(t, s, c.during)
				}
			}
			m.api(t, s).Want("u", "POST", api+"/sync", "", 200, c.want)
			if got := rows(t, s); got != c.rows {
				t.Errorf("共 %s，應為 %s", got, c.rows)
			}
			if calls, _ := m.take(); len(calls) != 2 { // 清單與明細各一次
				t.Errorf("連線 %q", calls)
			}
		})
	}
}

// 使用者關掉頁面後仍要做完，和 Node 相同。
func TestSyncOutlivesRequest(t *testing.T) {
	s := testdb.New(t)
	seed(t, s)
	addTrades(t, s, trade{id: "a", date: "2026-01-02", shares: 100, price: 5})
	ctx, cancel := context.WithCancel(t.Context())
	m := &market{replies: map[string]any{twseList: listOf(exRight("115年07月15日", "2330", "5", "息"))}, on: func(string) { cancel() }}
	h := m.api(t, s)
	h.ServeHTTP(httptest.NewRecorder(), h.Request("u", "POST", api+"/sync", "").WithContext(ctx))
	if got := rows(t, s); got != "1 1" {
		t.Errorf("共 %s，股利沒有寫入", got)
	}
}
