package store_test

import (
	"context"
	"errors"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func counters(t *testing.T, conns int32) *store.Store {
	t.Helper()
	s := testdb.NewSize(t, conns)
	testdb.Exec(t, s, "CREATE TABLE counters (id int PRIMARY KEY, n int NOT NULL)")
	testdb.Exec(t, s, "INSERT INTO counters VALUES (1, 0), (2, 0)")
	return s
}

func add(ctx context.Context, tx pgx.Tx, id int) error {
	_, err := tx.Exec(ctx, "UPDATE counters SET n = n + 1 WHERE id = $1", id)
	return err
}

func sqlState(err error) string {
	var pg *pgconn.PgError
	if errors.As(err, &pg) {
		return pg.Code
	}
	return ""
}

func TestInTxRetriesDeadlock(t *testing.T) {
	t.Parallel()
	s := counters(t, 5)
	var attempts atomic.Int32
	met := make(chan struct{})
	testdb.Together(2, func(i int) {
		first := true
		err := s.InTx(t.Context(), func(tx pgx.Tx) error {
			attempts.Add(1)
			if err := add(t.Context(), tx, i+1); err != nil {
				return err
			}
			if first { // 兩邊都鎖住自己的列之後，再去拿對方的
				first = false
				select {
				case met <- struct{}{}:
				case <-met:
				}
			}
			return add(t.Context(), tx, 2-i)
		})
		if err != nil {
			t.Errorf("死結後應重跑成功：%v", err)
		}
	})
	if got := attempts.Load(); got != 3 {
		t.Errorf("共執行 %d 次，應為 3 次（其中一邊重跑）", got)
	}
	if got := testdb.One[int](t, s, "SELECT min(n) + max(n) FROM counters"); got != 4 {
		t.Errorf("每列都應剛好加 2 次，合計得到 %d", got)
	}
}

func TestInTxRetriesSerializationFailure(t *testing.T) {
	t.Parallel()
	s := counters(t, 5)
	attempts := 0
	err := s.InTx(t.Context(), func(tx pgx.Tx) error {
		attempts++
		if _, err := tx.Exec(t.Context(), "SET TRANSACTION ISOLATION LEVEL REPEATABLE READ"); err != nil {
			return err
		}
		var n int
		if err := tx.QueryRow(t.Context(), "SELECT n FROM counters WHERE id = 1").Scan(&n); err != nil {
			return err
		}
		if attempts == 1 {
			testdb.Exec(t, s, "UPDATE counters SET n = 10 WHERE id = 1") // 另一條連線搶先修改
		}
		return add(t.Context(), tx, 1)
	})
	if err != nil || attempts != 2 {
		t.Fatalf("執行 %d 次：%v", attempts, err)
	}
	if got := testdb.One[int](t, s, "SELECT n FROM counters WHERE id = 1"); got != 11 {
		t.Errorf("得到 %d，應為 11", got)
	}
}

func TestInTxGivesUp(t *testing.T) {
	t.Parallel()
	s := counters(t, 5)
	for _, c := range []struct {
		code     string
		attempts int
	}{{"40P01", 3}, {"40001", 3}, {"23505", 1}} {
		attempts := 0
		err := s.InTx(t.Context(), func(tx pgx.Tx) error {
			attempts++
			if err := add(t.Context(), tx, 1); err != nil {
				return err
			}
			_, err := tx.Exec(t.Context(), "DO $$ BEGIN RAISE EXCEPTION 'x' USING ERRCODE = '"+c.code+"'; END $$")
			return err
		})
		if attempts != c.attempts || sqlState(err) != c.code {
			t.Errorf("%s 執行 %d 次：%v", c.code, attempts, err)
		}
	}
	if got := testdb.One[int](t, s, "SELECT n FROM counters WHERE id = 1"); got != 0 {
		t.Errorf("失敗的交易留下 %d 次修改", got)
	}
}

func TestInTxCancelRollsBack(t *testing.T) {
	t.Parallel()
	s := counters(t, 1) // 只有一條連線，沒有正確歸還就會測出來
	for name, wait := range map[string]func(context.Context, pgx.Tx) error{
		"查詢進行中": func(ctx context.Context, tx pgx.Tx) error { _, err := tx.Exec(ctx, "SELECT pg_sleep(30)"); return err },
		"準備提交時": func(ctx context.Context, _ pgx.Tx) error { <-ctx.Done(); return nil },
	} {
		ctx, cancel := context.WithCancel(t.Context())
		time.AfterFunc(100*time.Millisecond, cancel)
		err := s.InTx(ctx, func(tx pgx.Tx) error {
			if err := add(ctx, tx, 1); err != nil {
				return err
			}
			return wait(ctx, tx)
		})
		if !errors.Is(err, context.Canceled) || store.IsUnavailable(err) {
			t.Errorf("%s取消得到 %v", name, err)
		}
		if got := testdb.One[int](t, s, "SELECT n FROM counters WHERE id = 1"); got != 0 {
			t.Errorf("%s取消後留下 %d 次修改", name, got)
		}
	}
}

// FAIL-04：連線池用滿時，等待後逾時，不會一直卡住；有連線歸還就恢復。
func TestPoolExhaustion(t *testing.T) {
	t.Parallel()
	source := counters(t, 5)
	s, err := store.OpenTimeout(t.Context(), source.Pool.Config().ConnString(), 2, 500*time.Millisecond)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(s.Pool.Close)
	release := make(chan struct{})
	busy, done := make(chan struct{}, 2), make(chan error, 2)
	for i := range 2 {
		go func() {
			done <- s.InTx(t.Context(), func(tx pgx.Tx) error {
				err := add(t.Context(), tx, i+1)
				busy <- struct{}{}
				<-release
				return err
			})
		}()
	}
	<-busy
	<-busy
	testdb.Together(testdb.Workers, func(int) {
		started := time.Now()
		err := queries["InTx"](t.Context(), s)
		if took := time.Since(started); !store.IsUnavailable(err) || took < 400*time.Millisecond || took > 5*time.Second {
			t.Errorf("等了 %v，得到 %v", took, err)
		}
	})
	ctx, cancel := context.WithTimeout(t.Context(), 50*time.Millisecond)
	defer cancel()
	if err := queries["QueryRow"](ctx, s); !errors.Is(err, context.DeadlineExceeded) || store.IsUnavailable(err) {
		t.Errorf("請求自己的期限先到，得到 %v", err)
	}
	close(release)
	for range 2 {
		if err := <-done; err != nil {
			t.Errorf("占用連線的交易不應受影響：%v", err)
		}
	}
	if err := queries["InTx"](t.Context(), s); err != nil {
		t.Errorf("連線歸還後應恢復：%v", err)
	}
}

func TestReadSnapshot(t *testing.T) {
	t.Parallel()
	s := counters(t, 5)
	count := func(tx pgx.Tx) (n int) {
		if err := tx.QueryRow(t.Context(), "SELECT count(*) FROM counters").Scan(&n); err != nil {
			t.Fatal(err)
		}
		return n
	}
	err := s.ReadSnapshot(t.Context(), func(tx pgx.Tx) error {
		before := count(tx)
		testdb.Exec(t, s, "INSERT INTO counters VALUES (3, 0)")
		if after := count(tx); before != 2 || after != 2 {
			t.Errorf("同一個快照先後讀到 %d 和 %d 筆", before, after)
		}
		return add(t.Context(), tx, 1)
	})
	if sqlState(err) != "25006" {
		t.Errorf("快照內不能寫入，得到 %v", err)
	}
	stop := errors.New("stop")
	if err := s.ReadSnapshot(t.Context(), func(pgx.Tx) error { return stop }); !errors.Is(err, stop) {
		t.Errorf("fn 的錯誤應原樣回傳，得到 %v", err)
	}
}

// 設定只到交易結束，連線還給連線池後不能影響其他請求。
func TestBeforeBulkCommitEndsWithTransaction(t *testing.T) {
	s := testdb.NewSize(t, 1)
	const mode = "SELECT current_setting('plan_cache_mode')"
	err := s.InTx(t.Context(), func(tx pgx.Tx) error {
		if err := store.BeforeBulkCommit(t.Context(), tx); err != nil {
			return err
		}
		var got string
		if err := tx.QueryRow(t.Context(), mode).Scan(&got); err != nil || got != "force_generic_plan" {
			t.Errorf("交易裡是 %q：%v", got, err)
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if got := testdb.One[string](t, s, mode); got != "auto" {
		t.Errorf("交易結束後仍是 %q", got)
	}
}
