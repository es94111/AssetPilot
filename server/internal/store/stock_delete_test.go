package store_test

import (
	"errors"
	"fmt"
	"sync/atomic"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func stockLedger(t *testing.T) *store.Store {
	t.Helper()
	s := open(t)
	exec(t, s, `CREATE TABLE stock_transactions (
        id text PRIMARY KEY, user_id text NOT NULL, stock_id text NOT NULL, date text NOT NULL,
        type text NOT NULL, shares numeric NOT NULL, price numeric NOT NULL DEFAULT 50,
        note text, linked_dividend_id text, account_id text DEFAULT '', day_trade bigint DEFAULT 0)`)
	exec(t, s, `CREATE TABLE stock_dividends (id text PRIMARY KEY, user_id text, stock_id text, date text, stock_dividend_shares numeric)`)
	return s
}

func TestStockDeletion(t *testing.T) {
	s := stockLedger(t)
	exec(t, s, `INSERT INTO stock_transactions (id,user_id,stock_id,date,type,shares) VALUES
        ('a','owner','A','2026-01-05','buy',100),
        ('b','owner','A','2026-01-06','buy',100),
        ('sale','owner','A','2026-01-07','sell',100),
        ('later','owner','A','2026-01-08','buy',100),
        ('safe','owner','B','2026-01-05','buy',200),
        ('foreign','other','A','2026-01-05','buy',300),
        ('first','owner','C','2026-01-05','buy',1),
        ('early-sale','owner','C','2026-01-06','sell',0.3),
        ('small','owner','C','2026-01-06','buy',0.1),
        ('larger','owner','C','2026-01-06','buy',0.2)`)
	// The later buy, another stock and a different owner must not cover the shortage.
	check := func(want int64, conflict string, ids ...string) {
		t.Helper()
		n, err := stocks.DeleteTransactions(t.Context(), s, "owner", ids)
		if n != want || (conflict == "" && err != nil) || (conflict != "" && (err == nil || err.Error() != "刪除會造成 "+conflict+" 持有量為負")) {
			t.Fatalf("delete %v: count=%d error=%v", ids, n, err)
		}
	}
	check(0, "2026-01-07", "safe", "b", "a")
	check(1, "", "a")
	check(0, "2026-01-07", "b")
	check(3, "", "b", "sale", "b", "safe", "missing", "foreign")
	check(0, "", "b")
	check(1, "", "first")
	check(0, "2026-01-06", "small")
	var remaining string
	if err := s.Pool.QueryRow(t.Context(), `SELECT string_agg(id,',' ORDER BY id) FROM stock_transactions`).Scan(&remaining); err != nil || remaining != "early-sale,foreign,larger,later,small" {
		t.Fatalf("remaining=%s error=%v", remaining, err)
	}
}

func TestStockDeletionProtections(t *testing.T) {
	s := stockLedger(t)
	exec(t, s, `INSERT INTO stock_transactions (id,user_id,stock_id,date,type,shares,account_id,day_trade,note,price,linked_dividend_id) VALUES
        ('cash','u','A','2026-01-05','buy',10,'bank',0,'',50,''),
        ('other','u','A','2026-01-05','buy',10,'other',0,'',50,''),
        ('sell','u','A','2026-01-05','sell',10,'bank',1,'',50,''),
        ('drip','u','A','2026-01-05','buy',10,'bank',0,'  [DRIP] 股利再投資',50,'d1'),
        ('linked','u','A','2026-01-05','buy',10,'bank',0,'[SYNTH] 股票股利配發',0,'d2'),
        ('legacy','u','A','2026-01-05','buy',9,'bank',0,'股票股利配發',0,NULL),
        ('gift','u','A','2026-01-05','buy',8,'bank',0,'尾牙抽中',0,NULL)`)
	exec(t, s, `INSERT INTO stock_dividends VALUES ('d1','u','A','2026-01-05',0), ('d2','u','A','2026-01-05',10), ('d3','u','A','2026-01-05',9)`)
	for _, id := range []string{"drip", "linked", "legacy"} {
		if n, err := stocks.DeleteTransactions(t.Context(), s, "u", []string{"other", id}); n != 0 || !errors.Is(err, stocks.ErrSyntheticTrade) {
			t.Fatalf("protected %s: count=%d error=%v", id, n, err)
		}
	}
	if n, err := stocks.DeleteTransactions(t.Context(), s, "u", []string{"cash"}); n != 0 || !errors.Is(err, stocks.ErrDayTradeCoverage) {
		t.Fatalf("day trade: count=%d error=%v", n, err)
	}
	if n, err := stocks.DeleteTransactions(t.Context(), s, "u", []string{"gift"}); n != 1 || err != nil {
		t.Fatalf("gift: count=%d error=%v", n, err)
	}
	if n, err := stocks.DeleteTransactions(t.Context(), s, "u", []string{"cash", "other", "sell"}); n != 3 || err != nil {
		t.Fatalf("whole set: count=%d error=%v", n, err)
	}
}

// 20 個請求各刪一筆不同的買進，只能成功一個。
//
// 不同的買進不會在 FOR UPDATE 互相等待，所以只有擁有者鎖能擋住。testdb.Held 等每一個請求都檢查完持股、
// 卡在寫入前才一起放行，對照組不靠時間差，電腦多忙都會重現負持股。
func TestConcurrentStockDeletion(t *testing.T) {
	testdb.LockCases(t, []string{"stock_transactions"}, func(t *testing.T, s *store.Store, locked bool) {
		testdb.User(t, s, "u")
		testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name) VALUES ('A', 'u', '2330', '')`)
		testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price)
			SELECT 'buy-' || i, 'u', 'A', '2026-01-05', 'buy', 1, 50 FROM generate_series(1, $1::int) i`, testdb.Workers)
		testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price) VALUES ('sell', 'u', 'A', '2026-01-06', 'sell', $1, 50)`, testdb.Workers-1)
		var deleted atomic.Int32
		testdb.Held(t, s, "stock_transactions", func(i int) {
			n, err := stocks.DeleteTransactions(t.Context(), s, "u", []string{fmt.Sprint("buy-", i+1)})
			if err == nil && n == 1 {
				deleted.Add(1)
				return
			}
			var conflict *stocks.NegativeHoldingError
			if n != 0 || !errors.As(err, &conflict) || conflict.Date != "2026-01-06" {
				t.Errorf("刪除 %d 筆，錯誤 %v", n, err)
			}
		})
		balance := testdb.One[int](t, s, "SELECT sum(CASE WHEN type = 'buy' THEN shares ELSE -shares END)::int FROM stock_transactions")
		t.Logf("刪除 %d 筆，剩 %d 股", deleted.Load(), balance)
		if balance != 1-int(deleted.Load()) {
			t.Errorf("回報刪除 %d 筆，資料庫卻剩 %d 股", deleted.Load(), balance)
		}
		if locked && balance != 0 {
			t.Error("上鎖後應該只有一筆刪除成功")
		}
		if !locked && balance >= 0 {
			t.Error("不上鎖的對照組沒有重現負持股")
		}
	})
}
