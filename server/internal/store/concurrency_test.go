package store_test

import (
	"context"
	"encoding/json/v2"
	"errors"
	"net/url"
	"os"
	"regexp"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/es94111/AssetPilot/server/internal/recurring"
	"github.com/es94111/AssetPilot/server/internal/store"
)

const workers = 20

var testDatabase = regexp.MustCompile(`^/[a-zA-Z0-9_]+_(test|e2e)$`)

func TestPoolDeadlines(t *testing.T) {
	// Opening a pool is lazy. Do not dial the placeholder address.
	plain, err := store.Open(t.Context(), "postgres://127.0.0.1:1/unused_test", 0)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(plain.Pool.Close)
	if got := plain.Pool.Config().ConnConfig.ConnectTimeout; got != 5*time.Second {
		t.Fatalf("application connect timeout = %v, want 5s", got)
	}
	s := open(t)
	if got := s.Pool.Config().ConnConfig.ConnectTimeout; got != 30*time.Second {
		t.Fatalf("test connect timeout = %v, want 30s", got)
	}
}

func open(t *testing.T) *store.Store {
	t.Helper()
	u, err := url.Parse(os.Getenv("TEST_DATABASE_URL"))
	if err != nil || (u.Scheme != "postgres" && u.Scheme != "postgresql") || u.Hostname() == "" || !testDatabase.MatchString(u.Path) || u.RawQuery != "" {
		t.Fatal("請提供 TEST_DATABASE_URL，僅限無查詢參數且名稱以 _test 或 _e2e 結尾的隔離測試庫")
	}
	// 每次使用獨立 schema，所有連線只在其中建立測試表。
	schema := "parity_" + recurring.NewID()
	q := u.Query()
	q.Set("options", "-c search_path="+schema) // node-postgres 不認得 search_path 參數，這裡也一樣
	u.RawQuery = q.Encode()
	s, err := store.OpenTimeout(t.Context(), u.String(), workers, 30*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(s.Pool.Close)
	var db string
	if err := s.Pool.QueryRow(t.Context(), "SELECT current_database()").Scan(&db); err != nil {
		t.Fatal(err)
	}
	if "/"+db != u.Path {
		t.Fatal("測試資料庫與指定名稱不符")
	}
	quoted := pgx.Identifier{schema}.Sanitize()
	exec(t, s, "CREATE SCHEMA "+quoted)
	t.Cleanup(func() {
		ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		if _, err := s.Pool.Exec(ctx, "DROP SCHEMA "+quoted+" CASCADE"); err != nil {
			t.Error(err)
		}
	})
	return s
}

func exec(t *testing.T, s *store.Store, sql string, args ...any) {
	t.Helper()
	if _, err := s.Pool.Exec(t.Context(), sql, args...); err != nil {
		t.Fatal(err)
	}
}

// together 讓 n 個工作在同一瞬間起跑。
func together(n int, fn func()) {
	var ready, done sync.WaitGroup
	start := make(chan struct{})
	for range n {
		ready.Add(1)
		done.Go(func() { ready.Done(); <-start; fn() })
	}
	ready.Wait()
	close(start)
	done.Wait()
}

// Hold every connection until the last acquisition returns. A short SELECT
// alone can finish early and serve multiple workers on the same connection.
func warm(t *testing.T, s *store.Store) {
	t.Helper()
	ctx, cancel := context.WithTimeout(t.Context(), 30*time.Second)
	defer cancel()
	held := make(chan *pgxpool.Conn, workers)
	together(workers, func() {
		conn, err := s.Pool.Acquire(ctx)
		if err != nil {
			t.Error(err)
			return
		}
		held <- conn
	})
	close(held)
	backends := make(map[uint32]bool)
	for conn := range held {
		backends[conn.Conn().PgConn().PID()] = true
		conn.Release()
	}
	if len(backends) != workers || s.Pool.Stat().IdleConns() != workers {
		t.Fatalf("ready backends = %d, idle connections = %d, want %d", len(backends), s.Pool.Stat().IdleConns(), workers)
	}
	t.Logf("ready: %d PostgreSQL backends", len(backends))
}

func setup(t *testing.T, s *store.Store) {
	t.Helper()
	exec(t, s, `CREATE TABLE recurring (id text PRIMARY KEY, user_id text, type text, amount numeric,
		frequency text, start_date text, last_generated text, is_active bigint DEFAULT 1,
		needs_attention bigint DEFAULT 0, updated_at bigint)`)
	exec(t, s, `CREATE TABLE transactions (id text PRIMARY KEY, user_id text, type text, amount numeric,
		date text, source_recurring_id text, scheduled_date text, created_at bigint, updated_at bigint)`)
	exec(t, s, `CREATE TABLE stock_transactions (id text PRIMARY KEY, user_id text, type text, shares numeric)`)
}

func lockCases(t *testing.T, run func(*testing.T, bool)) {
	t.Helper()
	t.Run("unlocked", func(t *testing.T) { run(t, false) })
	t.Run("locked", func(t *testing.T) { run(t, true) })
}

// Both cases run the real transaction, including its writes and retries.
// Only the control removes the row lock from the schedule read.
type recurringStore struct {
	*store.Store
	lock bool
}

func (s recurringStore) InTx(ctx context.Context, fn func(pgx.Tx) error) error {
	return s.Store.InTx(ctx, func(tx pgx.Tx) error {
		return fn(recurringTx{tx, s.lock})
	})
}

type recurringTx struct {
	pgx.Tx
	lock bool
}

func (tx recurringTx) QueryRow(ctx context.Context, sql string, args ...any) pgx.Row {
	if !strings.Contains(sql, "FROM recurring") {
		return tx.Tx.QueryRow(ctx, sql, args...)
	}
	if !tx.lock {
		sql = strings.TrimSuffix(strings.TrimSpace(sql), "FOR UPDATE")
	}
	return delayedSchedule{tx.Tx.QueryRow(ctx, sql, args...)}
}

type delayedSchedule struct{ pgx.Row }

func (r delayedSchedule) Scan(dest ...any) error {
	if err := r.Row.Scan(dest...); err != nil {
		return err
	}
	// Pause after reading last_generated and before the first insert.
	time.Sleep(20 * time.Millisecond)
	return nil
}

// CON-01：20 個請求同時觸發固定收支，每一期只能產生一筆。
func TestRecurringGeneratedOnce(t *testing.T) {
	lockCases(t, checkRecurring)
}

func checkRecurring(t *testing.T, lock bool) {
	t.Helper()
	s := open(t)
	setup(t, s)
	exec(t, s, `INSERT INTO recurring VALUES ('r1','u1','expense',100,'monthly','2026-01-31',NULL,1,0,0)`)
	warm(t, s)
	want := []string{
		"2026-01-31", "2026-02-28", "2026-03-31", "2026-04-30", "2026-05-31", "2026-06-30",
		"2026-07-31", "2026-08-31", "2026-09-30", "2026-10-31", "2026-11-30",
	}
	created := make(chan int, workers)
	db := recurringStore{s, lock}
	together(workers, func() {
		n, err := recurring.GenerateOne(t.Context(), db, "r1", "2026-12-22", 1)
		if err != nil {
			t.Error(err)
			return
		}
		created <- n
	})
	close(created)
	if len(created) != workers {
		t.Fatalf("完成 %d 個請求，應為 %d 個", len(created), workers)
	}
	var reported, writers int
	for n := range created {
		if n > 0 {
			writers++
		}
		reported += n
	}
	var total int
	var dates []string
	if err := s.Pool.QueryRow(t.Context(), `SELECT count(*), array_agg(DISTINCT scheduled_date ORDER BY scheduled_date)
		FROM transactions`).Scan(&total, &dates); err != nil {
		t.Fatal(err)
	}
	t.Logf("固定收支：%d 個寫入者，%d 筆，%d 期", writers, total, len(dates))
	if !slices.Equal(dates, want) || reported != total {
		t.Fatalf("排程日期 %v，請求回報 %d 筆，資料庫有 %d 筆", dates, reported, total)
	}
	if lock && (total != len(want) || writers != 1) {
		t.Error("上鎖後應只有一個請求寫入，每期各一筆")
	}
	if !lock && (total <= len(want) || writers <= 1) {
		t.Error("未上鎖的對照組沒有重現多個請求重複寫入")
	}
	if n, err := recurring.GenerateOne(t.Context(), s, "r1", "2026-12-22", 2); err != nil || n != 0 {
		t.Fatalf("再次執行應不新增交易，得到 %d 筆 (%v)", n, err)
	}
}

var errShort = errors.New("持股不足")

func sell(ctx context.Context, s *store.Store, lock bool) error {
	return s.InTx(ctx, func(tx pgx.Tx) error {
		if lock {
			if err := store.LockOwner(ctx, tx, "stocks", "u1"); err != nil {
				return err
			}
		}
		var held int
		if err := tx.QueryRow(ctx, `SELECT coalesce(sum(CASE type WHEN 'buy' THEN shares ELSE -shares END),0)::int
			FROM stock_transactions WHERE user_id='u1'`).Scan(&held); err != nil {
			return err
		}
		if held < 1000 {
			return errShort
		}
		// 在「檢查」和「寫入」之間刻意停一下，讓競態每次都重現，而不是碰運氣
		time.Sleep(20 * time.Millisecond)
		_, err := tx.Exec(ctx, `INSERT INTO stock_transactions VALUES ($1,'u1','sell',1000)`, recurring.NewID())
		return err
	})
}

// CON-02：只有 1000 股，20 個請求同時各賣 1000 股，只能成功一筆。
func TestNoOversell(t *testing.T) {
	lockCases(t, func(t *testing.T, lock bool) {
		s := open(t)
		setup(t, s)
		exec(t, s, `INSERT INTO stock_transactions VALUES ('b1','u1','buy',1000)`)
		warm(t, s)
		var ok atomic.Int32
		together(workers, func() {
			if err := sell(t.Context(), s, lock); err == nil {
				ok.Add(1)
			} else if !errors.Is(err, errShort) {
				t.Error(err)
			}
		})
		var sold, held int
		if err := s.Pool.QueryRow(t.Context(), `SELECT count(*) FILTER (WHERE type = 'sell'),
			sum(CASE type WHEN 'buy' THEN shares ELSE -shares END)
			FROM stock_transactions WHERE user_id = 'u1'`).Scan(&sold, &held); err != nil {
			t.Fatal(err)
		}
		t.Logf("上鎖=%v：成功賣出 %d 筆，剩餘 %d 股", lock, ok.Load(), held)
		if sold != int(ok.Load()) || held != 1000-sold*1000 {
			t.Fatalf("持股寫入與回報不符：成功 %d 筆，資料庫賣出 %d 筆，剩餘 %d 股", ok.Load(), sold, held)
		}
		if lock && (sold != 1 || held != 0) {
			t.Error("上鎖後應只賣出 1 筆，剩餘 0 股")
		}
		if !lock && held >= 0 {
			t.Error("對照組沒有重現超賣，這個測試抓不到問題")
		}
	})
}

func TestRowMap(t *testing.T) {
	s := open(t)
	rows, err := s.Pool.Query(t.Context(), `SELECT 1734825600000::bigint AS created_at, 1200.50::numeric AS amount,
		0::bigint AS exclude_from_stats, NULL::numeric AS fx_fee, '' AS note, 0.1::numeric AS rate`)
	if err != nil {
		t.Fatal(err)
	}
	m, err := pgx.CollectExactlyOneRow(rows, store.RowMap)
	if err != nil {
		t.Fatal(err)
	}
	b, err := json.Marshal(m, json.Deterministic(true))
	want := `{"amount":1200.5,"created_at":1734825600000,"exclude_from_stats":0,"fx_fee":null,"note":"","rate":0.1}`
	if err != nil || string(b) != want {
		t.Fatalf("%s\n應為 %s (%v)", b, want, err)
	}
	// float64 寫進 NUMERIC 再讀出來不能多出尾數
	var text string
	if err := s.Pool.QueryRow(t.Context(), `SELECT ($1::numeric)::text`, 0.1).Scan(&text); err != nil || text != "0.1" {
		t.Fatalf("0.1 存成 %q (%v)", text, err)
	}
}

func TestNormalizeURL(t *testing.T) {
	t.Setenv("PGSSLMODE", "")
	for _, c := range []struct {
		in, out string
		pooler  bool
	}{
		{"postgresql://u:p@postgres:5432/a", "postgresql://u:p@postgres:5432/a?sslmode=disable", false},
		{"postgresql://u:p@db.example.com/a?sslmode=require", "postgresql://u:p@db.example.com/a?sslmode=verify-full", false},
		{"postgresql://u:p@x.pooler.supabase.com:6543/a?pgbouncer=true", "postgresql://u:p@x.pooler.supabase.com:6543/a?sslmode=verify-full", true},
		{"postgresql://u:p@x.pooler.supabase.com:5432/a", "postgresql://u:p@x.pooler.supabase.com:5432/a?sslmode=verify-full", false},
		{"postgresql://u:p@h/a?sslmode=no-verify", "postgresql://u:p@h/a?sslmode=require", false},
		{"postgresql://u:p@h/a?sslmode=require&uselibpqcompat=true", "postgresql://u:p@h/a?sslmode=require", false},
	} {
		got, pooler, err := store.NormalizeURL(c.in)
		if err != nil || got != c.out || pooler != c.pooler {
			t.Errorf("%s\n得到 %s %v (%v)\n應為 %s %v", c.in, got, pooler, err, c.out, c.pooler)
		}
	}
	t.Setenv("PGSSLMODE", "require")
	if got, _, _ := store.NormalizeURL("postgresql://u:p@h/a"); got != "postgresql://u:p@h/a?sslmode=verify-full" {
		t.Errorf("沒有沿用 PGSSLMODE：%s", got)
	}
}
