package quotes

import (
	"context"
	"encoding/json/v2"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"testing/synctest"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
)

type roundTrip func(*http.Request) (*http.Response, error)

func (f roundTrip) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

// upstreams 是錄好的回應。鍵值是網址要包含的文字，值可以是內容、狀態碼或錯誤。
type upstreams struct {
	mu      sync.Mutex
	replies map[string]any
	seen    []string
	active  atomic.Int64
	peak    atomic.Int64
	delay   time.Duration
}

func (u *upstreams) set(key string, reply any) {
	u.mu.Lock()
	defer u.mu.Unlock()
	u.replies[key] = reply
}

func (u *upstreams) calls(part string) int {
	u.mu.Lock()
	defer u.mu.Unlock()
	n := 0
	for _, address := range u.seen {
		if strings.Contains(address, part) {
			n++
		}
	}
	return n
}

func (u *upstreams) RoundTrip(r *http.Request) (*http.Response, error) {
	u.peak.Store(max(u.peak.Load(), u.active.Add(1)))
	defer u.active.Add(-1)
	time.Sleep(u.delay)
	address := r.URL.String()
	u.mu.Lock()
	defer u.mu.Unlock()
	u.seen = append(u.seen, address)
	var reply any = 404
	longest := 0
	for key, value := range u.replies { // 取最具體的一筆
		if strings.Contains(address, key) && len(key) > longest {
			reply, longest = value, len(key)
		}
	}
	switch v := reply.(type) {
	case error:
		return nil, v
	case int:
		return &http.Response{StatusCode: v, Header: http.Header{}, Body: http.NoBody}, nil
	case string:
		return &http.Response{StatusCode: 200, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(v))}, nil
	}
	b, err := json.Marshal(reply)
	if err != nil {
		return nil, err
	}
	return &http.Response{StatusCode: 200, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(string(b)))}, nil
}

// inBubble 用假的時鐘執行，重試與快取期限不必真的等待。時間從 2000-01-01 開始。
func inBubble(t *testing.T, run func(t *testing.T, s *Service, u *upstreams)) {
	t.Helper()
	synctest.Test(t, func(t *testing.T) {
		u := &upstreams{replies: map[string]any{}, delay: 10 * time.Millisecond}
		s := From(&core.Deps{Now: time.Now, Log: slog.New(slog.DiscardHandler), HTTP: &http.Client{Transport: u}})
		run(t, s, u)
	})
}

const (
	mis       = "mis.twse.com.tw"
	twseDay   = "www.twse.com.tw/exchangeReport/STOCK_DAY"
	tpexDay   = "st43_result.php"
	twseAll   = "STOCK_DAY_ALL"
	tpexAll   = "tpex_mainboard_daily_close_quotes"
	tpexMonth = "www/zh-tw/afterTrading/tradingStock"
	yahooPath = "/v8/finance/chart/"
)

type object = map[string]any

func day(date string, price string) []string {
	return []string{date, "1,200", "1,000", price, price, price, price}
}

var january = object{"stat": "OK", "data": [][]string{
	{"114/01/02", "1,200", "1,000", "100.00", "105.00", "99.00", "104.00"},
	{"114/01/03", "2,300", "2,000", "104.00", "106.00", "101.00", "102.00"},
}}

func dates(candles []Candle) string {
	var out []string
	for _, c := range candles {
		out = append(out, c.Date)
	}
	return strings.Join(out, " ")
}

func TestRealtimeSharesOneFetch(t *testing.T) {
	inBubble(t, func(t *testing.T, s *Service, u *upstreams) {
		u.set(mis, object{"msgArray": []object{{"c": "2330", "n": "台積電", "z": "1,050", "y": "1040", "d": "20260112", "t": "09:01:02"}}})
		var wg sync.WaitGroup
		for range 20 {
			wg.Go(func() {
				if q := s.Realtime(t.Context(), "2330"); q == nil || q.Price != 1 || q.Time != "09:01" { // parseFloat 遇到逗號就停
					t.Errorf("得到 %+v", q)
				}
			})
		}
		wg.Wait()
		if n := u.calls(mis); n != 1 {
			t.Errorf("連線 %d 次，應為 1 次", n)
		}
		time.Sleep(realtimeTTL)
		s.Realtime(t.Context(), "2330")
		if n := u.calls(mis); n != 2 {
			t.Errorf("過期後連線 %d 次，應為 2 次", n)
		}
		// 查不到時上市、上櫃各問一次，結果不快取。
		s.Realtime(t.Context(), "9999")
		s.Realtime(t.Context(), "9999")
		if n := u.calls("9999"); n != 4 || u.calls("otc_9999.tw&json=1&delay=0") != 2 {
			t.Errorf("連線 %d 次", n)
		}
	})
}

func TestTaiwanFallsBack(t *testing.T) {
	inBubble(t, func(t *testing.T, s *Service, u *upstreams) {
		today := s.d.Now().Local().Format("20060102")
		u.set(mis, errors.New("斷線"))
		u.set(tpexDay, object{"stkName": "合成櫃買", "aaData": [][]string{day("88/12/30", "80.5")}})
		q := s.Taiwan(t.Context(), "6488")
		if q == nil || q.Price != 80.5 || q.Name != "合成櫃買" || q.Date != "1999/12/30" || q.Type != "收盤價（櫃買）" {
			t.Fatalf("得到 %+v", q)
		}
		if u.calls(twseDay+"?response=json&date="+today+"&stockNo=6488") != 1 {
			t.Errorf("應先查證交所：%v", u.seen)
		}
		// 證交所有回應但停牌時，繼續查櫃買。
		u.set(twseDay, object{"stat": "OK", "data": [][]string{day("88/12/30", "--")}})
		if q := s.Taiwan(t.Context(), "6488"); q == nil || q.Price != 80.5 {
			t.Errorf("得到 %+v", q)
		}
		if n := u.calls(tpexDay); n != 1 {
			t.Errorf("櫃買連線 %d 次，5 分鐘內應只有 1 次", n)
		}
		if q := s.Taiwan(t.Context(), "0000"); q == nil {
			t.Error("替身對所有代號都有櫃買資料")
		}
		if s.TWSEStockDay(t.Context(), "2330", "2026") != nil {
			t.Error("日期不完整應視為查不到")
		}
	})
}

func TestListKeepsLastGoodCopy(t *testing.T) {
	inBubble(t, func(t *testing.T, s *Service, u *upstreams) {
		if rows := s.List(t.Context()); len(rows) != 0 {
			t.Errorf("從來沒有成功過應為空的，得到 %v", rows)
		}
		u.set(twseAll, `[{"Code":"2881","Name":"合成持股","ClosingPrice":"42.75","TradeVolume":"1200","Date":"1150112","extra":1}]`)
		u.set(tpexAll, `[{"SecuritiesCompanyCode":"9999","CompanyName":"合成櫃買","Close":"80","Date":"20260112"}]`)
		rows := s.List(t.Context())
		if len(rows) != 2 || Find(rows, "9999").Type() != "收盤價（櫃買）" || Find(rows, "2881").Price() != 42.75 || Find(rows, "1") != nil {
			t.Fatalf("得到 %v", rows)
		}
		same(t, 0, Find(rows, "9999").JSON(), []byte(`{"found":true,"symbol":"9999","name":"合成櫃買","closingPrice":80,"openingPrice":0,"highestPrice":0,"lowestPrice":0,
			"change":0,"volume":0,"isRealtime":false,"priceType":"收盤價（櫃買）","dataDate":"2026/01/12","dataTime":""}`))
		// 清單裡的名稱優先於 STOCK_DAY 的標題。
		u.set(twseDay, object{"stat": "OK", "title": "115年01月 別的名稱 月份", "data": [][]string{day("115/01/12", "43")}})
		if q := s.TWSEStockDay(t.Context(), "2881", "20260112"); q == nil || q.Name != "合成持股" {
			t.Errorf("得到 %+v", q)
		}
		before := len(u.seen)
		s.List(t.Context())
		if len(u.seen) != before {
			t.Error("10 分鐘內不應重抓")
		}
		// 過期後上市失敗，整份沿用舊的。上市恢復但上櫃失敗，只沿用上櫃的部分。
		time.Sleep(listTTL)
		u.set(twseAll, `<html>`)
		u.set(tpexAll, 500)
		if rows := s.List(t.Context()); len(rows) != 2 {
			t.Errorf("應沿用上一次的清單，得到 %v", rows)
		}
		u.set(twseAll, `[]`)
		if rows := s.List(t.Context()); len(rows) != 1 || rows[0].Code != "9999" {
			t.Errorf("得到 %v", rows)
		}
	})
}

func TestUSQuote(t *testing.T) {
	inBubble(t, func(t *testing.T, s *Service, u *upstreams) {
		u.set(yahooPath+"BRK-B?range=1d", object{"chart": object{"result": []object{{"meta": object{"symbol": "BRK-B", "regularMarketPrice": 500.5}}}}})
		u.set(yahooPath+"NONE", object{"chart": object{"result": nil}})
		var wg sync.WaitGroup
		for _, symbol := range slices.Repeat([]string{"brk.b", " BRK-B"}, 10) {
			wg.Go(func() {
				if q, err := s.USQuote(t.Context(), symbol); err != nil || q.Price != 500.5 {
					t.Errorf("得到 %+v %v", q, err)
				}
			})
		}
		wg.Wait()
		if n := u.calls("BRK-B"); n != 1 {
			t.Errorf("連線 %d 次，應為 1 次", n)
		}
		for range 2 {
			if q, err := s.USQuote(t.Context(), "NONE"); err != nil || q.Price != 0 {
				t.Errorf("得到 %+v %v", q, err)
			}
		}
		if n := u.calls("NONE"); n != 2 {
			t.Errorf("查不到的結果不應快取，連線 %d 次", n)
		}
		if _, err := s.USQuote(t.Context(), "ERR"); err == nil || err.Error() != "Yahoo Finance HTTP 404" {
			t.Errorf("得到 %v", err)
		}
		u.set("SLOW", errors.New("斷線"))
		if _, err := s.USInfo(t.Context(), "SLOW"); err == nil || err.Error() != "fetch failed" {
			t.Errorf("得到 %v", err)
		}
	})
}

func TestUSRanges(t *testing.T) {
	inBubble(t, func(t *testing.T, s *Service, u *upstreams) {
		// 2025-01-02 的 00:00:00 與 23:59:59（UTC）。
		u.set("AAPL?period1=1735776000&period2=1735862399&interval=1d", object{"chart": object{"result": []object{{
			"timestamp":  []int{1735828200},
			"indicators": object{"quote": []object{{"close": []any{243.85, nil}}}},
			"events":     object{"dividends": object{"1735828200": object{"date": 1735828200, "amount": 0.25}}},
		}}}})
		if got, err := s.USCloseOnDate(t.Context(), "aapl", "2025-01-02"); got != 243.85 || err != nil {
			t.Errorf("得到 %v %v", got, err)
		}
		if got, err := s.USCloseRange(t.Context(), "aapl", "2025-01-02", "2025-01-02"); len(got) != 1 || got[0] != (ClosePoint{"2025-01-02", 243.85}) || err != nil {
			t.Errorf("得到 %v %v", got, err)
		}
		before := u.calls("AAPL")
		for range 2 {
			if got, err := s.USDividends(t.Context(), "aapl", "2025-01-02", "2025-01-02"); len(got) != 1 || got[0] != (Dividend{"2025-01-02", 0.25}) || err != nil {
				t.Errorf("得到 %v %v", got, err)
			}
		}
		if n := u.calls("AAPL") - before; n != 1 || u.calls("interval=1d&events=dividends") != 1 {
			t.Errorf("配息應快取，連線 %d 次", n)
		}
		total := len(u.seen)
		for _, c := range [][2]string{{"2025-01-03", "2025-01-02"}, {"bad", "2025-01-02"}, {"2025-01-01", ""}} {
			if got, err := s.USCloseRange(t.Context(), "aapl", c[0], c[1]); len(got) != 0 || err != nil {
				t.Errorf("%v 得到 %v %v", c, got, err)
			}
			if got, err := s.USDividends(t.Context(), "aapl", c[0], c[1]); len(got) != 0 || err != nil {
				t.Errorf("%v 得到 %v %v", c, got, err)
			}
		}
		if len(u.seen) != total {
			t.Error("日期不正確時不應連線")
		}
	})
}

// 以下對應 tests/lib/stockHistory.test.ts。

func TestHistoryCachesMonths(t *testing.T) {
	inBubble(t, func(t *testing.T, s *Service, u *upstreams) {
		u.set("date=20250101&stockNo=2330", january)
		for range 2 {
			got, err := s.History(t.Context(), "2330", "2025-01-03", "2025-01-31")
			if err != nil || len(got) != 1 || got[0] != (Candle{"2025-01-03", 104, 106, 101, 102, 2300}) {
				t.Fatalf("得到 %v %v", got, err)
			}
		}
		if len(u.seen) != 1 {
			t.Errorf("連線 %v，應只有一次", u.seen)
		}
		time.Sleep(historyTTL)
		_, _ = s.History(t.Context(), "2330", "2025-01-03", "2025-01-31")
		if len(u.seen) != 2 {
			t.Error("6 小時後應重抓")
		}
		// 這個月還會變動，只留 5 分鐘。假時鐘在 2000 年 1 月。
		u.set("date=20000101", object{"stat": "很抱歉，沒有符合條件的資料!"})
		u.set(tpexMonth, object{"stat": "ok", "tables": []object{}})
		for range 2 {
			if got, err := s.History(t.Context(), "2330", "2000-01-01", "2000-01-31"); err != nil || got == nil || len(got) != 0 {
				t.Errorf("沒有資料應是空的清單，得到 %v %v", got, err)
			}
		}
		if n := u.calls("date=20000101"); n != 1 {
			t.Errorf("連線 %d 次", n)
		}
		time.Sleep(currentMonthTTL)
		_, _ = s.History(t.Context(), "2330", "2000-01-01", "2000-01-31")
		if n := u.calls("date=20000101"); n != 2 {
			t.Errorf("5 分鐘後應重抓，連線 %d 次", n)
		}
	})
}

func TestHistoryFallsBackToTPEx(t *testing.T) {
	inBubble(t, func(t *testing.T, s *Service, u *upstreams) {
		u.set(twseDay, object{"stat": "NO DATA", "data": []any{}})
		u.set(tpexMonth, object{"stat": "ok", "tables": []object{{"data": [][]string{{"114/01/02", "10", "10", "20", "22", "19", "21"}}}}})
		got, err := s.History(t.Context(), "6488", "2025-01-01", "2025-01-31")
		if err != nil || len(got) != 1 || got[0] != (Candle{"2025-01-02", 20, 22, 19, 21, 10_000}) {
			t.Errorf("得到 %v %v", got, err)
		}
		if len(u.seen) != 2 || !strings.Contains(u.seen[1], "code=6488&date=2025%2F01%2F01") {
			t.Errorf("連線 %v", u.seen)
		}
	})
}

func TestHistoryRetries(t *testing.T) {
	inBubble(t, func(t *testing.T, s *Service, u *upstreams) {
		u.set("20250101", 429)
		go func() { time.Sleep(100 * time.Millisecond); u.set("20250101", january) }()
		if got, err := s.History(t.Context(), "1201", "2025-01-01", "2025-01-31"); err != nil || dates(got) != "2025-01-02 2025-01-03" || len(u.seen) != 2 {
			t.Errorf("得到 %v %v，連線 %d 次", got, err, len(u.seen))
		}
		// 流量過大時回 200 但 stat 不同，也要重試，最多三次。
		u.set("20250201", object{"stat": "請求過於頻繁"})
		u.set("2025%2F02%2F01", 503)
		start := time.Now()
		_, err := s.History(t.Context(), "1201", "2025-02-01", "2025-02-28")
		want := "TWSE and TPEx historical price requests failed: Error: Unexpected TWSE response: 請求過於頻繁; Error: Historical price service returned 503"
		if err == nil || err.Error() != want {
			t.Errorf("得到 %v", err)
		}
		if n := u.calls("20250201"); n != 3 || time.Since(start) != 2*750*time.Millisecond+6*u.delay {
			t.Errorf("連線 %d 次，花了 %v", n, time.Since(start))
		}
		// 失敗不快取。
		u.set("20250201", object{"stat": "OK", "data": [][]string{day("114/02/03", "5")}})
		if got, err := s.History(t.Context(), "1201", "2025-02-01", "2025-02-28"); err != nil || dates(got) != "2025-02-03" {
			t.Errorf("得到 %v %v", got, err)
		}
		// 櫃買沒有資料、證交所失敗時不能當成沒有交易。
		u.set("20250301", 503)
		u.set("2025%2F03%2F01", object{"stat": "ok", "tables": []object{}})
		if _, err := s.History(t.Context(), "1201", "2025-03-01", "2025-03-31"); err == nil || err.Error() != "Historical price service returned 503" {
			t.Errorf("得到 %v", err)
		}
		// 只有部分月份失敗時回傳其他月份。
		if got, err := s.History(t.Context(), "1201", "2025-01-01", "2025-03-31"); err != nil || dates(got) != "2025-01-02 2025-01-03 2025-02-03" {
			t.Errorf("得到 %v %v", got, err)
		}
	})
}

func TestHistoryLimitsConnections(t *testing.T) {
	inBubble(t, func(t *testing.T, s *Service, u *upstreams) {
		u.set(twseDay, january)
		var wg sync.WaitGroup
		for i := range 12 {
			wg.Go(func() {
				if got, err := s.History(t.Context(), fmt.Sprintf("10%02d", i), "2025-01-01", "2025-06-30"); err != nil || len(got) != 2 {
					t.Errorf("得到 %v %v", got, err)
				}
			})
		}
		wg.Wait()
		if peak := u.peak.Load(); peak != historyConnections || len(u.seen) != 72 {
			t.Errorf("同時最多 %d 個連線，共 %d 次", peak, len(u.seen))
		}
	})
}

func TestMonthRange(t *testing.T) {
	for want, c := range map[string][2]string{
		"2024-11 2024-12 2025-01": {"2024-11-30", "2025-01-01"}, "2025-01": {"2025-01-31", "2025-01-31"}, "": {"2025-02-01", "2025-01-01"},
	} {
		if got := strings.Join(monthRange(c[0], c[1]), " "); got != want {
			t.Errorf("%v 得到 %s，應為 %s", c, got, want)
		}
	}
}

func TestFetchAll(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		var active, peak atomic.Int64
		items := []int{0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10}
		got := FetchAll(t.Context(), items, 3, func(_ context.Context, i int) (string, error) {
			peak.Store(max(peak.Load(), active.Add(1)))
			defer active.Add(-1)
			time.Sleep(time.Duration(12-i) * time.Second) // 後面的先做完，順序仍要照原本的
			switch i {
			case 4:
				return "", errors.New("失敗")
			case 5:
				panic("壞掉")
			}
			return fmt.Sprint(i), nil
		})
		for i, r := range got {
			if r.Item != i || (r.Err != nil) != (i == 4 || i == 5) || r.Err == nil && r.Value != fmt.Sprint(i) {
				t.Errorf("第 %d 個得到 %+v", i, r)
			}
		}
		if peak.Load() != 3 || len(got) != len(items) {
			t.Errorf("同時 %d 個，共 %d 個結果", peak.Load(), len(got))
		}
		ctx, cancel := context.WithCancel(t.Context())
		calls := 0
		got = FetchAll(ctx, items, 1, func(context.Context, int) (string, error) { calls++; cancel(); return "", nil })
		if calls != 1 || !errors.Is(got[10].Err, context.Canceled) {
			t.Errorf("取消後仍執行 %d 次，最後一個是 %v", calls, got[10].Err)
		}
	})
}
