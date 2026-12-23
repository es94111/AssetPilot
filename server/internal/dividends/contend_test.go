package dividends

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// gated 同時送出所有請求，等每一個都已回應或卡在鎖上，才放行這兩張表的寫入。
// 不管電腦多忙，不上鎖的請求都已經檢查過、還沒寫入，對照組一定會出錯。做法和 stocks 套件相同。
func gated(t *testing.T, s *store.Store, h http.Handler, requests []*http.Request) map[int]int {
	t.Helper()
	gate, err := s.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = gate.Rollback(context.WithoutCancel(t.Context())) }()
	if _, err := gate.Exec(t.Context(), "LOCK TABLE stock_dividends, stock_transactions IN SHARE MODE"); err != nil { // 擋寫入，不擋讀取
		t.Fatal(err)
	}
	var done atomic.Int64
	responses := make([]*httptest.ResponseRecorder, len(requests))
	finished := make(chan struct{})
	go func() {
		defer close(finished)
		testdb.Together(len(requests), func(i int) {
			defer done.Add(1)
			responses[i] = httptest.NewRecorder()
			h.ServeHTTP(responses[i], requests[i])
		})
	}()
	ready := false
	for range 2000 {
		waiting := testdb.One[int](t, s, "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'")
		if ready = int(done.Load())+waiting >= len(requests); ready {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	if err := gate.Commit(t.Context()); err != nil {
		t.Fatal(err)
	}
	<-finished
	if !ready {
		t.Error("不是每個請求都走到寫入前")
	}
	return testdb.Statuses(responses)
}

// contend 各跑一次不上鎖的對照組與正常上鎖。資料準備好之後要呼叫 start。
func contend(t *testing.T, name string, run func(t *testing.T, s *store.Store, locked bool, start func())) {
	const conns = testdb.Workers + 2 // gated 自己要用兩條
	for _, locked := range []bool{false, true} {
		t.Run(fmt.Sprintf("%s/上鎖=%v", name, locked), func(t *testing.T) {
			s := testdb.NewSize(t, conns)
			seed(t, s)
			run(t, s, locked, func() {
				if !locked {
					testdb.DisableLocks(t, s)
				}
				testdb.Warm(t, s, conns)
			})
		})
	}
}

// 20 個請求同時減少持股，剩下的股數都只夠成功一次。股票交易也用同一把鎖。
func TestConcurrentRemovals(t *testing.T) {
	const workers = testdb.Workers
	dividend := func(i int) string { return fmt.Sprintf("d%02d", i) }
	for _, c := range []struct {
		name    string
		request func(h *testapi.API, i int) *http.Request
	}{
		{"修改", func(h *testapi.API, i int) *http.Request {
			return h.Request("u", "PUT", api+"/"+dividend(i), `{"date":"2026-01-05","cashDividend":5}`)
		}},
		{"單筆與批次刪除", func(h *testapi.API, i int) *http.Request {
			if i%2 == 0 {
				return h.Request("u", "POST", api+"/batch-delete", `{"ids":["`+dividend(i)+`"]}`)
			}
			return h.Request("u", "DELETE", api+"/"+dividend(i), "")
		}},
		{"刪除股利與賣出", func(h *testapi.API, i int) *http.Request {
			if i%2 == 0 {
				return h.Request("u", "POST", "/api/stock-transactions", `{"stockId":"tw","type":"sell","date":"2026-01-08","shares":1,"price":5,"accountId":"broker"}`)
			}
			return h.Request("u", "DELETE", api+"/"+dividend(i), "")
		}},
	} {
		contend(t, c.name, func(t *testing.T, s *store.Store, locked bool, start func()) {
			testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name, category) VALUES ('broker', 'u', '證券', 'securities')`)
			for i := range workers {
				testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, stock_dividend_shares) VALUES ($1, 'u', 'tw', $2, 1)`, dividend(i), day)
				addTrades(t, s, trade{id: "b" + dividend(i), date: day, shares: 1, note: StockNotePrefix, linked: dividend(i)})
			}
			addTrades(t, s, trade{id: "sold", date: "2026-01-07", shares: 1 - workers, price: 1})
			h := testapi.New(t, s, Register, stocks.RegisterTrades)
			h.Do("u", "GET", api, "") // 先建立個人帳本，免得請求在那裡互相等待
			start()
			requests := make([]*http.Request, workers)
			for i := range requests {
				requests[i] = c.request(h, i)
			}
			got := gated(t, s, h, requests)
			held := testdb.One[float64](t, s, `SELECT sum(CASE WHEN type = 'buy' THEN shares ELSE -shares END)::float8 FROM stock_transactions`)
			ok := got[200] + got[201]
			if held != float64(1-ok) || ok+got[400]+got[409] != workers {
				t.Fatalf("回應 %v 和剩下的 %v 股不符", got, held)
			}
			if locked && ok != 1 {
				t.Errorf("上鎖後應只成功一次，得到 %v", got)
			}
			if !locked && ok != workers {
				t.Errorf("對照組沒有出錯，這個測試抓不到問題：%v", got)
			}
		})
	}
}

// 20 個同步同時送出，每一筆除權息只能寫入一次。
func TestConcurrentSync(t *testing.T) {
	contend(t, "同步", func(t *testing.T, s *store.Store, locked bool, start func()) {
		addTrades(t, s, trade{id: "a", date: "2026-01-02", shares: 100, price: 5}, trade{id: "b", stock: "us", date: "2026-01-02", shares: 100, price: 5})
		m := &market{replies: map[string]any{
			twseList:   listOf(exRight("115年07月15日", "2330", "5", "權息"), exRight("115年09月15日", "2330", "5", "息")),
			twseDetail: detailOf("1", "10"), yahoo: yahooDividends(map[string]float64{"2026-02-09": 1}),
		}}
		h := m.api(t, s)
		h.Do("u", "GET", api, "")
		start()
		requests := make([]*http.Request, testdb.Workers)
		for i := range requests {
			requests[i] = h.Request("u", "POST", api+"/sync", "")
		}
		if got := gated(t, s, h, requests); got[200] != testdb.Workers {
			t.Fatalf("得到 %v", got)
		}
		want := "3 3" // 三筆股利、原有的兩筆買進與一筆配股
		if !locked {
			want = fmt.Sprintf("%d %d", 3*testdb.Workers, 2+testdb.Workers)
		}
		if got := rows(t, s); got != want {
			t.Errorf("共 %s，應為 %s", got, want)
		}
	})
}
