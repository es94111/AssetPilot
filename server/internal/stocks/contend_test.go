package stocks

import (
	"fmt"
	"net/http"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const balance = `SELECT sum(CASE WHEN type = 'buy' THEN shares ELSE -shares END)::float8 FROM stock_transactions WHERE stock_id = 'tw'`

// CON-02：20 個人同時賣出同一批股票，只能成功一次。
func TestConcurrentSales(t *testing.T) {
	testdb.LockCases(t, []string{"stock_transactions"}, func(t *testing.T, s *store.Store, locked bool) {
		h := ledgerWith(t, s)
		addTrades(t, s, "u", row{id: "buy", stock: "tw", date: "2026-01-02", kind: "buy", shares: 1000, price: 1})
		got := testdb.Statuses(testdb.Contend(t, s, h, func(int) *http.Request {
			return request(t, "u", "POST", trades, body("tw", "sell", day, 1000, ""))
		}))
		held := testdb.One[float64](t, s, balance)
		t.Logf("上鎖=%v：%v，剩 %v 股", locked, got, held)
		if got[201]+got[400] != testdb.Workers || held != float64(1000-1000*got[201]) {
			t.Fatal("回應和資料庫不符")
		}
		if locked && got[201] != 1 {
			t.Error("上鎖後應只賣出一次")
		}
		if !locked && held >= 0 {
			t.Error("對照組沒有重現賣超")
		}
	})
}

// 20 個人同時把不同的買進各改少 1 股，剩下的股數只夠改一筆。
func TestConcurrentEdits(t *testing.T) {
	testdb.LockCases(t, []string{"stock_transactions"}, func(t *testing.T, s *store.Store, locked bool) {
		h := ledgerWith(t, s)
		for i := range testdb.Workers {
			addTrades(t, s, "u", row{id: fmt.Sprintf("b%d", i), stock: "tw", date: "2026-01-02", kind: "buy", shares: 2, price: 1})
		}
		addTrades(t, s, "u", row{id: "sell", stock: "tw", date: day, kind: "sell", shares: 2*testdb.Workers - 1, price: 1})
		got := testdb.Statuses(testdb.Contend(t, s, h, func(i int) *http.Request {
			return request(t, "u", "PUT", fmt.Sprintf("%s/b%d", trades, i), body("tw", "buy", "2026-01-02", 1, ""))
		}))
		held := testdb.One[float64](t, s, balance)
		t.Logf("上鎖=%v：%v，剩 %v 股", locked, got, held)
		if got[200]+got[400] != testdb.Workers || held != float64(1-got[200]) {
			t.Fatal("回應和資料庫不符")
		}
		if locked && got[200] != 1 {
			t.Error("上鎖後應只改成功一次")
		}
		if !locked && held >= 0 {
			t.Error("對照組沒有重現持股為負")
		}
	})
}

// 單筆與整批刪除同時進行，各刪掉不同的買進，剩下的股數只夠刪一筆。
func TestConcurrentRemovals(t *testing.T) {
	testdb.LockCases(t, []string{"stock_transactions"}, func(t *testing.T, s *store.Store, locked bool) {
		h := ledgerWith(t, s)
		for i := range testdb.Workers {
			addTrades(t, s, "u", row{id: fmt.Sprintf("b%d", i), stock: "tw", date: "2026-01-02", kind: "buy", shares: 1, price: 1})
		}
		addTrades(t, s, "u", row{id: "sell", stock: "tw", date: day, kind: "sell", shares: testdb.Workers - 1, price: 1})
		got := testdb.Statuses(testdb.Contend(t, s, h, func(i int) *http.Request {
			if i%2 == 0 {
				return request(t, "u", "POST", trades+"/batch-delete", fmt.Sprintf(`{"ids":["b%d"]}`, i))
			}
			return request(t, "u", "DELETE", fmt.Sprintf("%s/b%d", trades, i), "")
		}))
		held := testdb.One[float64](t, s, balance)
		t.Logf("上鎖=%v：%v，剩 %v 股", locked, got, held)
		if got[200]+got[400] != testdb.Workers || held != float64(1-got[200]) {
			t.Fatal("回應和資料庫不符")
		}
		if locked && got[200] != 1 {
			t.Error("上鎖後應只刪除一筆")
		}
		if !locked && held >= 0 {
			t.Error("對照組沒有重現持股為負")
		}
	})
}
