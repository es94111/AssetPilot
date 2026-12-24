package main

import (
	"io"
	"slices"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func dial(t *testing.T, s *store.Store) *pgx.Conn {
	t.Helper()
	conn, err := pgx.Connect(t.Context(), s.Pool.Config().ConnString())
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = conn.Close(t.Context()) })
	return conn
}

func TestCompareFindsEveryKindOfDrift(t *testing.T) {
	node, file := testdb.NewFresh(t), testdb.NewFresh(t)
	if differences, count, err := compare(t.Context(), dial(t, node), dial(t, file)); err != nil || len(differences) != 0 || count < 1000 {
		t.Fatalf("相同的結構比出 %q，共 %d 項 (%v)", differences, count, err)
	}
	for _, c := range []struct{ sql, want string }{
		{"CREATE TABLE extra (id text)", "只有 Node 有 table extra"},
		{"ALTER TABLE accounts ALTER COLUMN name DROP NOT NULL", "column accounts.name"},
		{"DROP INDEX idx_stocks_user", "只有結構檔有 index idx_stocks_user"},
		{"ALTER TABLE budgets DROP CONSTRAINT budgets_amount_check", "只有結構檔有 constraint budgets.budgets_amount_check"},
		{"DROP TRIGGER protect_shared_ledger_owner ON users", "只有結構檔有 trigger users.protect_shared_ledger_owner"},
		{"CREATE FUNCTION extra() RETURNS int LANGUAGE sql AS 'SELECT 1'", "只有 Node 有 function extra()"},
		{"CREATE TYPE extra_kind AS ENUM ('a')", "只有 Node 有 type extra_kind"},
		{"ALTER TABLE stocks DROP COLUMN currency, ADD COLUMN currency text DEFAULT 'TWD'", "column order stocks"},
		{"UPDATE restic_backup_settings SET retention_days = 15", "rows restic_backup_settings"},
		{"UPDATE keyring_control SET updated_at = 0", "rows keyring_control"},
	} {
		testdb.Exec(t, node, c.sql)
		differences, _, err := compare(t.Context(), dial(t, node), dial(t, file))
		if err != nil || !slices.ContainsFunc(differences, func(d string) bool { return strings.HasPrefix(d, c.want) }) {
			t.Errorf("%s 沒有比出 %s：%q (%v)", c.sql, c.want, differences, err)
		}
	}
}

func TestOnlyDisposableDatabases(t *testing.T) {
	for _, url := range []string{"", "postgres://u:p@127.0.0.1/assetpilot", "postgres://u:p@127.0.0.1/a_test?host=example.com", "mysql://127.0.0.1/a_test"} {
		t.Setenv("TEST_DATABASE_URL", url)
		if err := run(t.Context(), []string{"fingerprint"}, io.Discard); err == nil {
			t.Errorf("%q 應拒絕執行", url)
		}
	}
}
