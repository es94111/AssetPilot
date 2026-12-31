package routes_test

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 跨帳號隔離（LED-06）的測試資料。甲（jia）是攻擊者，乙（yi）是受害者。
// 每個人在每張有個人資料的表都有一列，文字欄位都是「表名-欄位-擁有者」，
// 所以回應裡只要出現「-yi」結尾的內容，就看得出是哪張表、哪個欄位外洩。

// isoFixed 是有格式要求的欄位。
var isoFixed = map[string]string{
	"accounts.type": "", "accounts.category": "bank", "accounts.account_type": "銀行", "accounts.currency": "TWD", "accounts.linked_bank_id": "",
	"accounts.icon": "wallet", "accounts.statement_closing_day": "\x00", "accounts.exclude_from_total": "0", "accounts.color": "#111111",
	"categories.type": "expense", "categories.color": "#111111", "categories.is_default": "0",
	"budgets.year_month": "2026-12", "budgets.period": "month",
	"transactions.type": "expense", "transactions.date": "2026-12-10", "transactions.currency": "TWD", "transactions.fx_rate": "1",
	"transactions.linked_id": "", "transactions.transfer_to_account_id": "", "transactions.tags": "[]", "transactions.source_recurring_id": "",
	"transactions.repayment_summary_id": "", "transactions.scheduled_date": "", "transactions.is_fx_fee": "0", "transactions.fx_fee": "0",
	"transactions.exclude_from_stats":             "0",
	"credit_card_repayment_summaries.allocations": "[]", "credit_card_repayment_summaries.from_currency": "TWD", "credit_card_repayment_summaries.date": "2026-12-10",
	"credit_card_repayment_summaries.input_mode": "total",
	"recurring.type": "expense", "recurring.frequency": "monthly", "recurring.start_date": "2026-12-30", "recurring.currency": "TWD", "recurring.fx_rate": "1",
	"recurring.last_generated": "", "recurring.fx_fee": "0", "recurring.needs_attention": "0",
	"stock_recurring.frequency": "monthly", "stock_recurring.start_date": "2026-12-30", "stock_recurring.last_generated": "", "stock_recurring.freq": "monthly",
	"stock_recurring.next_date": "2026-12-30",
	"stock_transactions.type":   "buy", "stock_transactions.date": "2026-12-10", "stock_transactions.linked_dividend_id": "", "stock_transactions.day_trade": "0",
	"stock_transactions.recurring_plan_id": "", "stock_transactions.period_start_date": "",
	"stock_dividends.date": "2026-12-10", "stock_dividends.reinvest": "0", "stock_dividends.reinvest_shares": "0", "stock_dividends.stock_dividend_shares": "0",
	"stocks.market": "TW", "stocks.currency": "TWD", "stocks.stock_type": "stock", "stocks.delisted": "0",
	"savings_goals.start_date": "2026-01-01", "savings_goals.target_date": "2027-12-31", "savings_goals.category_id": "",
	"repayment_plans.start_date": "2026-01-01", "repayment_plans.periods": "12", "repayment_plans.principal": "12000",
	"expense_invoices.allocation_method": "proportional", "expense_invoices.issue_date": "2026-12-10", "expense_invoices.auto_match_blocked": "true",
	"expense_invoices.details_discount_total": "0", "expense_invoice_items.subtotal": "1", "expense_invoice_items.adjusted_subtotal": "1",
	"exchange_rates.currency": "USD", "exchange_rates.rate_to_twd": "30",
	"financial_ledgers.timezone": "Asia/Taipei", "ledger_members.role": "owner", "ledger_invitations.role": "editor",
	"users.is_admin": "0", "users.created_at": "2026-01-01", "users.admin_role": "", "users.timezone": "Asia/Taipei", "users.theme_mode": "system", "users.token_version": "0",
	"users.passkey_credentials": "[]", "users.google_sub": "", "users.line_id": "",
	"user_settings.pinned_currencies": `["TWD"]`, "user_settings.default_currency": "TWD", "user_settings.dashboard_layout": "{}",
	"user_settings.language": "zh-TW", "user_settings.invoice_allocation_method": "proportional",
	"reconciliation_import_profiles.config": `{"columns":{"date":"日期","amount":"金額"}}`, "reconciliation_items.date": "2026-12-10",
	"reconciliation_sessions.period_start": "2026-12-01", "reconciliation_sessions.period_end": "2026-12-31", "reconciliation_sessions.currency": "TWD",
	"reconciliation_sessions.skipped_types": "{}",
	"report_schedules.freq":                 "monthly", "line_expense_reminders.freq": "monthly",
	"monthly_report_send_log.send_status": "success", "web_push_send_log.send_status": "success", "web_push_send_log.category": "dividend", "push_devices.platform": "android",
	"webhook_subscriptions.events": "transaction.created", "webhook_deliveries.status": "success", "webhook_deliveries.event_type": "transaction.created",
	"transaction_attachments.storage": "local", "transaction_attachments.mime_type": "image/png", "transaction_attachments.object_key": "",
	"data_operation_audit_log.metadata": "{}", "data_operation_audit_log.result": "success", "data_operation_audit_log.timestamp": "2026-12-10T00:00:00Z",
	"mcp_oauth_tokens.token_type": "access", "login_attempt_logs.is_success": "0", "deleted_defaults.default_key": "x",
	"passkey_credentials.algorithm": "ES256", "passkey_credentials.transports": "[]",
	"invoice_carriers.status": "active", "invoice_imports.status": "draft",
}

// isoImpersonal 是沒有個人資料的表，和 userdata 的 impersonal 相同。
var isoImpersonal = []string{
	"keyring_control", "keyring_keys", "keyring_rotation_instances", "keyring_rotation_readiness", "keyring_rotation_schedules",
	"keyring_rotation_settings", "keyring_rotations", "mcp_oauth_client_assertions", "mcp_oauth_clients", "notification_ai_settings",
	"restic_backup_runs", "restic_backup_settings", "stock_month_close_prices", "system_bootstrap", "system_settings",
	"web_push_scheduler_locks", "web_push_vapid_config", "exchange_rates_global", "apple_grant_flights",
}

type isoColumn struct{ Table, Name, Type string }

func isoColumns(t testing.TB, s *store.Store) [][]isoColumn {
	t.Helper()
	rows, err := s.Pool.Query(t.Context(), `SELECT table_name::text, column_name::text, data_type::text FROM information_schema.columns
		WHERE table_schema = 'public' AND table_name IN (SELECT table_name FROM information_schema.tables WHERE table_schema = 'public' AND table_type = 'BASE TABLE' AND table_name NOT LIKE 'assetpilot_migration_%')
		ORDER BY table_name, ordinal_position`)
	if err != nil {
		t.Fatal(err)
	}
	all, err := pgx.CollectRows(rows, pgx.RowToStructByPos[isoColumn])
	if err != nil {
		t.Fatal(err)
	}
	var out [][]isoColumn
	for _, c := range all {
		if slices.Contains(isoImpersonal, c.Table) {
			continue
		}
		if n := len(out); n > 0 && out[n-1][0].Table == c.Table {
			out[n-1] = append(out[n-1], c)
		} else {
			out = append(out, []isoColumn{c})
		}
	}
	return out
}

// isoReferences 是指向別張表的欄位，填入同一個擁有者的識別碼。
var isoReferences = map[string]string{
	"account_id": "accounts-id", "from_account_id": "accounts-id", "category_id": "categories-id", "stock_id": "stocks-id", "to_account_id": "accounts-id", "carrier_id": "invoice_carriers-id", "transaction_id": "transactions-id",
	"tag_id": "transaction_tags-id", "invoice_id": "expense_invoices-id", "subscription_id": "webhook_subscriptions-id", "profile_id": "reconciliation_import_profiles-id",
	"code_id": "account_recovery_codes-id", "credential_id": "mcp_credentials-id",
}

func isoValue(c isoColumn, owner, user string) any {
	full := c.Table + "." + c.Name
	if v, ok := isoFixed[full]; ok {
		if v == "\x00" {
			return nil
		}
		return v
	}
	switch full {
	case "users.id", "financial_ledgers.owner_user_id", "ledger_members.user_id", "ledger_audit_log.actor_user_id", "ledger_invitations.invited_by":
		return user
	case "financial_ledgers.id", "ledger_members.ledger_id", "ledger_audit_log.ledger_id", "ledger_invitations.ledger_id":
		return isoLedger(owner)
	case "financial_ledgers.is_shared":
		if owner == user {
			return "0"
		}
		return "1"
	case "categories.parent_id":
		return "categories-parent-" + owner
	case "reconciliation_items.session_id":
		return "reconciliation_sessions-id-" + owner
	case "notification_capture_grants.session_id":
		return "login_sessions-id-" + owner
	case "passkey_credentials.credential_id":
		return "passkey_credentials-id-" + owner
	case "mcp_oauth_connections.client_id", "mcp_oauth_tokens.client_id", "mcp_oauth_authorization_codes.client_id":
		return "mcp-client-" + owner
	case "transaction_attachments.local_path":
		return owner + "/photo.png"
	case "users.email", "ledger_invitations.email":
		return user + "@example.test"
	}
	if ref, ok := isoReferences[c.Name]; ok {
		return ref + "-" + owner
	}
	switch {
	case c.Name == "user_id" || c.Name == "data_owner_id":
		return owner
	case c.Name == "ledger_id":
		return isoLedger(owner)
	case c.Type == "text" && strings.HasSuffix(c.Name, "email"):
		return owner + "@example.test"
	case c.Type == "text":
		return c.Table + "-" + c.Name + "-" + owner
	case c.Type == "boolean":
		return "false"
	case c.Name == "expires_at":
		return fmt.Sprint(testapp.Now.UnixMilli() + 1<<40)
	case c.Name == "revoked_at" || c.Name == "accepted_at" || c.Name == "declined_at" || c.Name == "consumed_at" || c.Name == "used_at" || c.Name == "disabled_at" || c.Name == "sort_order":
		return "0"
	case c.Name == "shares":
		return "1000"
	}
	return "1"
}

// isoLedger 是 owner 這份資料所在的帳本。共用帳本的資料擁有者不是使用者。
func isoLedger(owner string) string {
	if strings.HasSuffix(owner, "shared") {
		return "ledger-" + owner
	}
	return "personal:" + owner
}

// isoFill 替 owner 新增每張表的一列。user 是實際的人，owner 不同時代表共用帳本，只新增帳本的資料。
func isoFill(t testing.TB, s *store.Store, owner, user string) {
	t.Helper()
	ownData := owner == user
	personal := []string{"users", "user_settings", "login_sessions", "notification_capture_grants", "passkey_credentials", "account_recovery_codes",
		"account_recovery_sessions", "api_tokens", "user_photo_keys", "invos_connections", "apple_grants"}
	err := s.InTx(t.Context(), func(tx pgx.Tx) error {
		if _, err := tx.Exec(t.Context(), "SET LOCAL session_replication_role = replica"); err != nil {
			return err
		}
		insert := func(columns []isoColumn, change map[string]any) error {
			var names, marks []string
			var args []any
			for i, c := range columns {
				v, changed := change[c.Name]
				if !changed {
					v = isoValue(c, owner, user)
				}
				names, marks, args = append(names, pgx.Identifier{c.Name}.Sanitize()), append(marks, fmt.Sprintf("$%d", i+1)), append(args, v)
			}
			_, err := tx.Exec(t.Context(), "INSERT INTO "+columns[0].Table+" ("+strings.Join(names, ", ")+") VALUES ("+strings.Join(marks, ", ")+")", args...)
			if err != nil {
				return fmt.Errorf("%s: %w", columns[0].Table, err)
			}
			return nil
		}
		for _, columns := range isoColumns(t, s) {
			table := columns[0].Table
			if !ownData && slices.Contains(personal, table) {
				continue
			}
			if err := insert(columns, nil); err != nil {
				return err
			}
			switch table {
			case "categories": // 交易只能放在子分類
				if err := insert(columns, map[string]any{"id": "categories-parent-" + owner, "name": "categories-parentname-" + owner, "parent_id": ""}); err != nil {
					return err
				}
			case "accounts":
				for id, kind := range map[string][2]string{"card": {"credit_card", "信用卡"}, "broker": {"securities", "證券帳戶"}} {
					if err := insert(columns, map[string]any{"id": "accounts-" + id + "-" + owner, "name": "accounts-" + id + "name-" + owner, "category": kind[0], "account_type": kind[1],
						"linked_bank_id": "accounts-id-" + owner, "statement_closing_day": "5", "initial_balance": "0"}); err != nil {
						return err
					}
				}
			case "stock_transactions": // 有賣出才看得到已實現損益，另外多買一筆，刪掉原本那筆時持股才不會變成負數
				for id, change := range map[string][2]string{"extra": {"buy", "2026-12-09"}, "sold": {"sell", "2026-12-11"}} {
					if err := insert(columns, map[string]any{"id": "stock_transactions-" + id + "-" + owner, "type": change[0], "date": change[1]}); err != nil {
						return err
					}
				}
			case "passkey_credentials": // 至少要留一種登入方式，所以要有兩把才刪得掉
				if err := insert(columns, map[string]any{"credential_id": "passkey_credentials-other-" + owner}); err != nil {
					return err
				}
			case "transactions": // 信用卡要有欠款才能還款，另有一筆沒有綁發票的支出
				if err := insert(columns, map[string]any{"id": "transactions-card-" + owner, "account_id": "accounts-card-" + owner, "client_ref": "", "amount": "500", "original_amount": "500", "twd_amount": "500"}); err != nil {
					return err
				}
				if err := insert(columns, map[string]any{"id": "transactions-free-" + owner, "client_ref": ""}); err != nil {
					return err
				}
			}
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
}

// isoPhoto 是附件的內容，用來確認讀不到乙的照片。
func isoPhoto(t testing.TB, root, owner string) {
	t.Helper()
	path := filepath.Join(root, owner, "photo.png")
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte("photo-content-"+owner), 0o600); err != nil {
		t.Fatal(err)
	}
}

// isoToken 直接新增一組權限齊全的 API Token。每組有自己的額度，不會因為限流而漏測。
func isoToken(t testing.TB, s *store.Store, user string, n int) string {
	t.Helper()
	plain := fmt.Sprintf("ap_api_iso-%s-%d", user, n)
	sum := sha256.Sum256([]byte(plain))
	testdb.Exec(t, s, `INSERT INTO api_tokens (id, user_id, name, token_hash, token_prefix, scopes, created_at, last_used_at, expires_at, revoked_at)
		VALUES ($1, $2, 'x', $3, 'x', $4, 1, 0, 0, 0)`, fmt.Sprintf("iso-token-%s-%d", user, n), user, hex.EncodeToString(sum[:]),
		"transactions:read transactions:write accounts:read accounts:write categories:read categories:write invoices:read invoices:write invoices:sync invoices:settings:write webhooks:manage planning:read planning:write activity:read activity:write recurring:write investments:read investments:write reports:read rates:read rates:write reconciliation:read reconciliation:write batch:write attachments:read attachments:write exports:read receipts:recognize")
	return plain
}

// isoVictim 讀出乙的所有資料，每列一行。共用帳本的資料也算乙的。
func isoVictim(t testing.TB, s *store.Store) []string {
	t.Helper()
	var parts []string
	for _, columns := range isoColumns(t, s) {
		table := columns[0].Table
		parts = append(parts, fmt.Sprintf("SELECT '%s ' || to_jsonb(x)::text AS line FROM %s x", table, table))
	}
	rows, err := s.Pool.Query(t.Context(), "SELECT line FROM ("+strings.Join(parts, " UNION ALL ")+`) all_rows
		WHERE line ~ '"(user_id|owner_user_id|data_owner_id|invited_by|actor_user_id)": "(yi|yishared)"' OR line LIKE 'users {"id": "yi"%'
		   OR line ~ '"ledger_id": "(personal:yi|ledger-yishared)"' OR line ~ '"session_id": "[a-z_]+-id-yi"' ORDER BY line`)
	if err != nil {
		t.Fatal(err)
	}
	lines, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		t.Fatal(err)
	}
	return lines
}

// isoDiff 回傳只在一邊出現的列。
func isoDiff(before, after []string) (gone, added []string) {
	for _, line := range before {
		if !slices.Contains(after, line) {
			gone = append(gone, line)
		}
	}
	for _, line := range after {
		if !slices.Contains(before, line) {
			added = append(added, line)
		}
	}
	return gone, added
}

var isoSecret = regexp.MustCompile(`[a-z_]+-[a-z_]+-yi(?:shared)?\b|yi(?:shared)?@example\.test`)

// isoLeaks 找出回應裡屬於乙、而且不是甲自己送出去的內容。
func isoLeaks(body, sent string) []string {
	var out []string
	for _, secret := range isoSecret.FindAllString(body, -1) {
		if !strings.Contains(sent, secret) && !slices.Contains(out, secret) {
			out = append(out, secret)
		}
	}
	return out
}
