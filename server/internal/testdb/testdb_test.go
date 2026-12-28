package testdb

import (
	"testing"

	"github.com/jackc/pgx/v5"
)

func TestNewMatchesNodeSchema(t *testing.T) {
	s := NewFresh(t)
	for _, c := range []struct {
		what, sql string
		want      int
	}{
		{"資料表", `SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'public' AND c.relkind = 'r'`, 75},
		{"Apple 授權資料表", `SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
			WHERE n.nspname = 'public' AND c.relkind = 'r' AND c.relname IN ('apple_grants', 'apple_grant_flights')`, 2},
		{"觸發器", `SELECT count(*) FROM pg_trigger WHERE NOT tgisinternal`, 3},
		{"函式", `SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace WHERE n.nspname = 'public'`, 4},
		{"預設資料", `SELECT (SELECT count(*) FROM keyring_control) + (SELECT count(*) FROM keyring_rotation_schedules) +
			(SELECT count(*) FROM keyring_rotation_settings) + (SELECT count(*) FROM restic_backup_settings) +
			(SELECT count(*) FROM system_settings) + (SELECT count(*) FROM web_push_scheduler_locks)`, 8},
	} {
		if got := One[int](t, s, c.sql); got != c.want {
			t.Errorf("%s有 %d 個，應為 %d 個", c.what, got, c.want)
		}
	}
	if ms := One[int64](t, s, `SELECT updated_at FROM system_settings WHERE id = 1`); ms < 1_700_000_000_000 {
		t.Errorf("預設資料的時間應為毫秒，得到 %d", ms)
	}
}

func TestDatabasesAreIsolated(t *testing.T) {
	a, b := New(t), New(t)
	User(t, a, "only-in-a")
	if got := One[int](t, a, "SELECT count(*) FROM users"); got != 1 {
		t.Fatalf("a 有 %d 位使用者", got)
	}
	if got := One[int](t, b, "SELECT count(*) FROM users"); got != 0 {
		t.Fatalf("b 看到了 a 的資料：%d 位使用者", got)
	}
}

func TestWarmOpensEveryConnection(t *testing.T) {
	s := NewSize(t, Workers)
	Warm(t, s, Workers)
	pids := make([]uint32, Workers)
	Together(Workers, func(i int) {
		err := s.InTx(t.Context(), func(tx pgx.Tx) error {
			_, err := tx.Exec(t.Context(), "SELECT pg_sleep(0.05)")
			pids[i] = tx.Conn().PgConn().PID()
			return err
		})
		if err != nil {
			t.Error(err)
		}
	})
	seen := map[uint32]bool{}
	for _, pid := range pids {
		seen[pid] = true
	}
	if len(seen) != Workers {
		t.Errorf("同時只用到 %d 條連線，應為 %d 條", len(seen), Workers)
	}
}
