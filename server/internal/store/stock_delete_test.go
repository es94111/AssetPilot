package store_test

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/store"
)

func stockLedger(t *testing.T) *store.Store {
	t.Helper()
	s := open(t)
	exec(t, s, `CREATE TABLE stock_transactions (
        id text PRIMARY KEY, user_id text NOT NULL, stock_id text NOT NULL, date text NOT NULL,
        type text NOT NULL, shares numeric NOT NULL, price numeric NOT NULL DEFAULT 50,
        note text, linked_dividend_id text, account_id text DEFAULT '', day_trade bigint DEFAULT 0)`)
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
	exec(t, s, `INSERT INTO stock_transactions (id,user_id,stock_id,date,type,shares,account_id,day_trade,note) VALUES
        ('cash','u','A','2026-01-05','buy',10,'bank',0,''),
        ('other','u','A','2026-01-05','buy',10,'other',0,''),
        ('sell','u','A','2026-01-05','sell',10,'bank',1,''),
        ('drip','u','A','2026-01-05','buy',10,'bank',0,'  [DRIP] 股利再投資'),
        ('linked','u','A','2026-01-05','buy',10,'bank',0,'[SYNTH] 股票股利配發'),
        ('legacy','u','A','2026-01-05','buy',10,'bank',0,'股票股利配發')`)
	for _, id := range []string{"drip", "linked", "legacy"} {
		if n, err := stocks.DeleteTransactions(t.Context(), s, "u", []string{"other", id}); n != 0 || !errors.Is(err, stocks.ErrSyntheticTrade) {
			t.Fatalf("protected %s: count=%d error=%v", id, n, err)
		}
	}
	if n, err := stocks.DeleteTransactions(t.Context(), s, "u", []string{"cash"}); n != 0 || !errors.Is(err, stocks.ErrDayTradeCoverage) {
		t.Fatalf("day trade: count=%d error=%v", n, err)
	}
	if n, err := stocks.DeleteTransactions(t.Context(), s, "u", []string{"cash", "other", "sell"}); n != 3 || err != nil {
		t.Fatalf("whole set: count=%d error=%v", n, err)
	}
}

// In the control, omit only the owner lock. Different lots do not contend
// on FOR UPDATE. Both groups pause between the balance check and the write.
type deletionStore struct {
	*store.Store
	lock bool
}

func (s deletionStore) InTx(ctx context.Context, fn func(pgx.Tx) error) error {
	return s.Store.InTx(ctx, func(tx pgx.Tx) error { return fn(deletionTx{tx, s.lock}) })
}

type deletionTx struct {
	pgx.Tx
	lock bool
}

func (tx deletionTx) Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error) {
	if !tx.lock && strings.Contains(sql, "pg_advisory_xact_lock") {
		return pgconn.CommandTag{}, nil
	}
	if strings.HasPrefix(sql, "DELETE FROM stock_transactions") {
		time.Sleep(20 * time.Millisecond)
	}
	return tx.Tx.Exec(ctx, sql, args...)
}

func TestConcurrentStockDeletion(t *testing.T) {
	lockCases(t, checkConcurrentStockDeletion)
}

func checkConcurrentStockDeletion(t *testing.T, lock bool) {
	t.Helper()
	s := stockLedger(t)
	exec(t, s, `INSERT INTO stock_transactions (id,user_id,stock_id,date,type,shares)
        SELECT 'buy-'||i,'u','A','2026-01-05','buy',1 FROM generate_series(1,$1::int) i`, workers)
	exec(t, s, `INSERT INTO stock_transactions (id,user_id,stock_id,date,type,shares)
        VALUES ('sell','u','A','2026-01-06','sell',$1)`, workers-1)
	warm(t, s)
	db := deletionStore{s, lock}
	var next, deleted atomic.Int32
	together(workers, func() {
		id := fmt.Sprintf("buy-%d", next.Add(1))
		n, err := stocks.DeleteTransactions(t.Context(), db, "u", []string{id})
		if err == nil && n == 1 {
			deleted.Add(1)
			return
		}
		var conflict *stocks.NegativeHoldingError
		if n != 0 || !errors.As(err, &conflict) || conflict.Date != "2026-01-06" {
			t.Errorf("count=%d error=%v", n, err)
		}
	})
	var buys, balance int
	err := s.Pool.QueryRow(t.Context(), `SELECT count(*) FILTER (WHERE type='buy'),
		sum(CASE WHEN type='buy' THEN shares ELSE -shares END) FROM stock_transactions`).Scan(&buys, &balance)
	t.Logf("lock=%t deleted=%d buys=%d balance=%d", lock, deleted.Load(), buys, balance)
	if err != nil || buys != workers-int(deleted.Load()) || balance != buys-(workers-1) {
		t.Fatalf("incorrect reported or stored quantities: %v", err)
	}
	if lock && (deleted.Load() != 1 || balance != 0) {
		t.Error("expected exactly one successful deletion")
	}
	if !lock && balance >= 0 {
		t.Error("unlocked control failed to reproduce negative holdings")
	}
}
