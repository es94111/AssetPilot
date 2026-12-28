package userdata_test

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/noderef"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapp"
)

// TestMain 換到 Node 參考版本的資料夾：資料包的版本號取自執行目錄的 changelog.json，
// 兩邊要讀到同一份，發布新版本以後仍然可以逐位元組比對。
func TestMain(m *testing.M) {
	if err := os.Chdir(noderef.Dir(setup{})); err != nil {
		panic(err)
	}
	os.Exit(m.Run())
}

// setup 讓 noderef 在還沒有 testing.T 的時候也能回報錯誤。
type setup struct{}

func (setup) Helper()             {}
func (setup) Fatal(reason ...any) { panic(fmt.Sprint(reason...)) }

type step struct {
	Action   string `json:"action"`
	UserID   string `json:"userId"`
	LedgerID string `json:"ledgerId"`
	File     string `json:"file"`
}

type nodeResult struct {
	Filename string                    `json:"filename"`
	Error    string                    `json:"error"`
	Known    bool                      `json:"known"` // BundleError
	PerTable map[string]map[string]int `json:"perTable"`
	Restored int                       `json:"attachmentsRestored"`
	Failed   int                       `json:"attachmentsFailed"`
}

// node 讓現行 Node 程式在同一個測試庫依序執行。沒有步驟時只執行 initDB()。
func node(t testing.TB, s *store.Store, photos string, steps ...step) []nodeResult {
	t.Helper()
	input, err := json.Marshal(map[string]any{"now": testapp.Now.UnixMilli(), "steps": append([]step{}, steps...)})
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(t.Context(), time.Minute)
	defer cancel()
	cmd := noderef.Command(t, ctx, "user-data.mjs")
	cmd.Env = []string{
		"PATH=" + os.Getenv("PATH"), "NODE_ENV=test", "TZ=UTC", "DATABASE_URL=" + s.Pool.Config().ConnString(),
		"ENV_PATH=" + filepath.Join(t.TempDir(), ".env"), "JWT_SECRET=" + testapp.JWTSecret, "API_TOKEN_ENCRYPTION_KEY=synthetic-only",
		"TRANSACTION_PHOTO_LOCAL_DIR=" + photos,
	}
	var stderr bytes.Buffer
	cmd.Stdin, cmd.Stderr = bytes.NewReader(input), &stderr
	out, err := cmd.Output()
	if err != nil {
		t.Fatalf("Node 執行失敗：%v\n%s", err, stderr.String())
	}
	var results []nodeResult
	if err := json.Unmarshal(out[bytes.LastIndexByte(bytes.TrimSpace(out), '\n')+1:], &results); err != nil || len(results) != len(steps) {
		t.Fatalf("Node 完成 %d 步，應為 %d 步（%v）", len(results), len(steps), err)
	}
	return results
}

func query(t testing.TB, s *store.Store, sql string, args ...any) []string {
	t.Helper()
	rows, err := s.Pool.Query(t.Context(), sql, args...)
	if err != nil {
		t.Fatal(err)
	}
	list, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		t.Fatal(err)
	}
	return list
}

func tableNames(t testing.TB, s *store.Store) []string {
	t.Helper()
	return query(t, s, "SELECT table_name::text FROM information_schema.tables WHERE table_schema = 'public' AND table_type = 'BASE TABLE' AND table_name NOT LIKE 'assetpilot_migration_%' ORDER BY 1")
}

// dump 讀出所有資料表的內容，每列一行，前面加上表名。
func dump(t testing.TB, s *store.Store) []string {
	t.Helper()
	var out []string
	for _, table := range tableNames(t, s) {
		out = append(out, query(t, s, fmt.Sprintf("SELECT '%s ' || to_jsonb(x)::text FROM %s x ORDER BY 1", table, table))...)
	}
	return out
}

// diff 回傳只在一邊出現的列。
func diff(a, b []string) (onlyA, onlyB []string) {
	count := map[string]int{}
	for _, v := range b {
		count[v]++
	}
	for _, v := range a {
		if count[v]--; count[v] < 0 {
			onlyA = append(onlyA, v)
		}
	}
	for _, v := range b {
		if count[v] > 0 {
			count[v]--
			onlyB = append(onlyB, v)
		}
	}
	return onlyA, onlyB
}

// fixed 是有檢查條件或格式要求的欄位，其餘文字欄位自動填入含有使用者名稱的值。
var fixed = map[string]string{
	"categories.type": "expense", "categories.parent_id": "", "recurring.type": "expense", "recurring.frequency": "monthly",
	"stock_recurring.frequency": "monthly", "stock_transactions.type": "buy", "expense_invoices.allocation_method": "manual",
	"ledger_invitations.role": "editor", "ledger_members.role": "owner", "transactions.type": "expense", "transactions.date": "2026-01-02",
	"transactions.currency": "TWD", "expense_invoices.issue_date": "2026-01-02", "stocks.market": "TW", "users.admin_role": "",
	"financial_ledgers.is_shared": "0", "users.is_admin": "0", "login_attempt_logs.is_success": "0", "users.timezone": "Asia/Taipei",
	"expense_invoices.details_discount_total": "0.5", "expense_invoice_items.subtotal": "1.25", "expense_invoice_items.adjusted_subtotal": "1",
	"expense_invoices.auto_match_blocked": "true", "monthly_report_send_log.send_status": "success", "web_push_send_log.send_status": "success",
	"web_push_send_log.category": "dividend", "push_devices.platform": "android", "invoice_carriers.status": "active", "invoice_imports.status": "draft",
}

// impersonal 是沒有個人資料的資料表。
// 新增資料表時要決定它有沒有個人資料：沒有就加進來，有就要能被刪除帳號清掉。
var impersonal = []string{
	"keyring_control", "keyring_keys", "keyring_rotation_instances", "keyring_rotation_readiness", "keyring_rotation_schedules",
	"keyring_rotation_settings", "keyring_rotations", "mcp_oauth_client_assertions", "mcp_oauth_clients", "notification_ai_settings",
	"restic_backup_runs", "restic_backup_settings", "stock_month_close_prices", "system_bootstrap", "system_settings",
	"web_push_scheduler_locks", "web_push_vapid_config", "exchange_rates_global", "apple_grant_flights",
}

type column struct {
	Table, Name, Type string
	RefTable, RefName string // 外鍵
}

// fill 替一個人在每張有個人資料的表各新增一列，內容依欄位型別產生。
func fill(t testing.TB, s *store.Store, user string) {
	t.Helper()
	rows, err := s.Pool.Query(t.Context(), `
		SELECT c.table_name::text, c.column_name::text, c.data_type::text, COALESCE(r.relname::text, ''), COALESCE(ra.attname::text, '')
		FROM information_schema.columns c
		LEFT JOIN pg_constraint k ON k.contype = 'f' AND k.conrelid = ('public.' || c.table_name)::regclass
			AND k.conkey[1] = (SELECT attnum FROM pg_attribute WHERE attrelid = k.conrelid AND attname = c.column_name)
		LEFT JOIN pg_class r ON r.oid = k.confrelid
		LEFT JOIN pg_attribute ra ON ra.attrelid = k.confrelid AND ra.attnum = k.confkey[1]
		WHERE c.table_schema = 'public' ORDER BY c.table_name, c.ordinal_position`)
	if err != nil {
		t.Fatal(err)
	}
	columns, err := pgx.CollectRows(rows, pgx.RowToStructByPos[column])
	if err != nil {
		t.Fatal(err)
	}
	var value func(c column) string
	value = func(c column) string {
		if v, ok := fixed[c.Table+"."+c.Name]; ok {
			return v
		}
		switch {
		case c.Table == "apple_grants" && c.Name == "id":
			return ids.New()
		case c.Table == "apple_grants" && c.Name == "client_id":
			return "stub-client"
		case c.Table == "apple_grants" && (c.Name == "refresh_secret" || c.Name == "subject_hash"):
			return "stub-encrypted-grant"
		case c.RefTable != "":
			for _, ref := range columns {
				if ref.Table == c.RefTable && ref.Name == c.RefName {
					return value(ref)
				}
			}
		case c.Table == "financial_ledgers" && c.Name == "id":
			return "personal:" + user // initDB() 會替每個人補建這個識別碼的帳本
		case c.Name == "user_id" || c.Name == "owner_user_id" || c.Name == "actor_user_id" || c.Name == "data_owner_id" || c.Table == "users" && c.Name == "id":
			return user
		case strings.HasSuffix(c.Name, "email") && c.Type == "text":
			return user + "@example.test"
		case c.Type == "text":
			return c.Table + "-" + c.Name + "-" + user
		case c.Type == "boolean":
			return "false"
		}
		return "1"
	}
	tx, err := s.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = tx.Rollback(t.Context()) }()
	// 暫時關閉觸發器與外鍵，就不必安排新增的順序。
	if _, err := tx.Exec(t.Context(), "SET LOCAL session_replication_role = replica"); err != nil {
		t.Fatal(err)
	}
	for part := range slices.Values(chunkByTable(columns)) {
		if slices.Contains(impersonal, part[0].Table) {
			continue
		}
		var names, marks []string
		var args []any
		for i, c := range part {
			names, marks, args = append(names, pgx.Identifier{c.Name}.Sanitize()), append(marks, fmt.Sprintf("$%d", i+1)), append(args, value(c))
		}
		sql := fmt.Sprintf("INSERT INTO %s (%s) VALUES (%s)", part[0].Table, strings.Join(names, ", "), strings.Join(marks, ", "))
		if _, err := tx.Exec(t.Context(), sql, args...); err != nil {
			t.Fatalf("%s：%v", part[0].Table, err)
		}
	}
	if err := tx.Commit(t.Context()); err != nil {
		t.Fatal(err)
	}
}

func chunkByTable(columns []column) (out [][]column) {
	for _, c := range columns {
		if n := len(out); n > 0 && out[n-1][0].Table == c.Table {
			out[n-1] = append(out[n-1], c)
		} else {
			out = append(out, []column{c})
		}
	}
	return out
}
