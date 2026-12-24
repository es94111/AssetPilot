package stocks

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// gated 同時送出 Workers 個請求，等每一個都已回應或卡在鎖上，才放行 stock_transactions 的寫入。
// 這樣不管電腦多忙，不上鎖的請求都已經檢查過持股、還沒寫入，對照組一定會賣超。
func gated(t *testing.T, s *store.Store, h http.Handler, requests []*http.Request) map[int]int {
	t.Helper()
	gate, err := s.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = gate.Rollback(context.WithoutCancel(t.Context())) }()
	if _, err := gate.Exec(t.Context(), "LOCK TABLE stock_transactions IN SHARE MODE"); err != nil { // 擋寫入，不擋讀取與 FOR UPDATE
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

// 每種寫入各送出 20 個請求，剩下的股數都只夠成功一次。包含 CON-02：20 個人同時賣出同一批股票。
func TestConcurrentTrades(t *testing.T) {
	const workers = testdb.Workers
	buy := func(i int) string { return fmt.Sprintf("b%02d", i) }
	for _, c := range []struct {
		name    string
		status  int     // 成功的狀態碼
		shares  float64 // 每個請求原有的買進股數
		sold    float64
		change  float64 // 成功一次會少掉的股數
		request func(h *testapi.API, i int) *http.Request
	}{
		{"賣出", 201, 50, 0, 1000, func(h *testapi.API, _ int) *http.Request {
			return h.Request("u", "POST", trades, body("tw", "sell", day, 1000, ""))
		}},
		{"修改買進", 200, 2, 2*workers - 1, 1, func(h *testapi.API, i int) *http.Request {
			return h.Request("u", "PUT", trades+"/"+buy(i), body("tw", "buy", "2026-01-02", 1, ""))
		}},
		{"單筆與整批刪除", 200, 1, workers - 1, 1, func(h *testapi.API, i int) *http.Request {
			if i%2 == 0 {
				return h.Request("u", "POST", trades+"/batch-delete", `{"ids":["`+buy(i)+`"]}`)
			}
			return h.Request("u", "DELETE", trades+"/"+buy(i), "")
		}},
	} {
		for _, locked := range []bool{false, true} {
			t.Run(fmt.Sprintf("%s/上鎖=%v", c.name, locked), func(t *testing.T) {
				const conns = workers + 2 // gated 自己要用兩條
				s := testdb.NewSize(t, conns)
				h := ledgerWith(t, s)
				for i := range workers {
					addTrades(t, s, "u", row{id: buy(i), stock: "tw", date: "2026-01-02", kind: "buy", shares: c.shares, price: 1})
				}
				if c.sold > 0 {
					addTrades(t, s, "u", row{id: "sold", stock: "tw", date: day, kind: "sell", shares: c.sold, price: 1})
				}
				send(t, h, "GET", trades, "") // 先建立個人帳本，免得請求在那裡互相等待
				if !locked {
					testdb.DisableLocks(t, s)
				}
				testdb.Warm(t, s, conns)
				requests := make([]*http.Request, workers)
				for i := range requests {
					requests[i] = c.request(h, i)
				}
				got := gated(t, s, h, requests)
				held := testdb.One[float64](t, s, `SELECT sum(CASE WHEN type = 'buy' THEN shares ELSE -shares END)::float8 FROM stock_transactions`)
				if want := c.shares*workers - c.sold - c.change*float64(got[c.status]); held != want || got[c.status]+got[400] != workers {
					t.Fatalf("回應 %v 和剩下的 %v 股不符", got, held)
				}
				if locked && (got[c.status] != 1 || held != 0) {
					t.Errorf("上鎖後應只成功一次，得到 %v，剩 %v 股", got, held)
				}
				if !locked && (got[c.status] != workers || held >= 0) {
					t.Errorf("對照組沒有出錯，這個測試抓不到問題：%v，剩 %v 股", got, held)
				}
			})
		}
	}
}
