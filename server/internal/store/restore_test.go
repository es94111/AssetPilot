package store_test

import (
	"context"
	"regexp"
	"slices"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/db"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 還原舊備份後補齊的結構，要和 schema.sql 建出來的完全相同。
func TestRestoreHelpers(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	before := fingerprint(t, s)
	run := func(fn func(context.Context, pgx.Tx) error) {
		t.Helper()
		if err := s.InTx(t.Context(), func(tx pgx.Tx) error { return fn(t.Context(), tx) }); err != nil {
			t.Fatal(err)
		}
	}
	testdb.Exec(t, s, "DROP TABLE "+strings.Join(store.LaterTables, ", ")+" CASCADE")
	testdb.Exec(t, s, "ALTER TABLE user_settings DROP COLUMN invoice_allocation_method")
	testdb.Exec(t, s, "ALTER TABLE mcp_credentials DROP COLUMN read_tools")
	testdb.Exec(t, s, `DROP FUNCTION protect_shared_ledger_owner, match_expense_invoices, match_expense_invoice_after_transaction,
		lock_invoice_before_transaction_delete CASCADE`)
	for range 2 { // 可以重複執行
		run(store.EnsureSharedLedgerOwnerProtection)
		run(store.EnsureInvoiceSchema)
		run(store.ApplyUpgrades)
	}
	if fingerprint(t, s) != before {
		extra, err := s.VerifySchema(t.Context())
		t.Error("補齊後的結構和 schema.sql 不同：", extra, err)
	}

	// 之後的升級再加資料表時，要一併加進 LaterTables，否則還原舊備份會被拒絕。
	for _, table := range regexp.MustCompile(`CREATE TABLE IF NOT EXISTS public\.(\w+)`).FindAllStringSubmatch(strings.Join(db.Upgrades, "\n"), -1) {
		if !slices.Contains(store.LaterTables, table[1]) {
			t.Errorf("LaterTables 少了 %s", table[1])
		}
	}

	for _, id := range []string{"mail", "none"} {
		testdb.User(t, s, id)
		testdb.Exec(t, s, `INSERT INTO report_schedules (id, user_id, freq, enabled, notify_email, created_at, updated_at)
			VALUES ($1, $1, 'daily', 1, CASE $1 WHEN 'mail' THEN 1 ELSE 0 END, 0, 0)`, id)
	}
	run(store.DisableReportsWithoutEmail)
	if got := testdb.One[string](t, s, "SELECT string_agg(id || enabled, ',' ORDER BY id) FROM report_schedules"); got != "mail1,none0" {
		t.Errorf("得到 %s", got)
	}
}
