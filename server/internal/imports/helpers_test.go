package imports

import (
	"bytes"
	"context"
	"encoding/json"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func newDeps(s *store.Store) *core.Deps {
	log := slog.New(slog.NewTextHandler(io.Discard, nil))
	return &core.Deps{
		Store: s, Log: log, Now: time.Now,
		Audit: audit.New(audit.Options{Store: s, Env: config.FromMap(nil), Now: time.Now, Log: log}),
	}
}

type response struct {
	Status int            `json:"status"`
	Body   map[string]any `json:"body"`
}

func handler(d *core.Deps, kind string) access.Handler {
	h := handlers{d}
	switch kind {
	case "accounts":
		return h.importRows("import_accounts", PhaseValidating, importAccounts)
	case "categories":
		return h.importRows("import_categories", PhaseValidating, importCategories)
	}
	return h.importRows("import_transactions", stageUnknown, importTransactions)
}

// send 以 user 的身分直接呼叫處理函式，不經過登入檢查。
func send(t testing.TB, d *core.Deps, kind, user, body string) response {
	t.Helper()
	return sendContext(t.Context(), t, d, kind, user, body)
}

func sendContext(ctx context.Context, t testing.TB, d *core.Deps, kind, user, body string) response {
	t.Helper()
	r := httptest.NewRequestWithContext(ctx, http.MethodPost, "/api/"+kind+"/import", strings.NewReader(body))
	r.Header.Set("User-Agent", "import-test")
	got, err := handler(d, kind)(r, auth.Identity{OwnerID: user, ActorID: user})
	resp := httpapi.Settle(d.Log, r, got, err)
	out := response{Status: resp.Status}
	if err := json.Unmarshal(resp.Body, &out.Body); err != nil {
		t.Errorf("回應不是 JSON：%v %s", err, resp.Body)
	}
	return out
}

type nodeRequest struct {
	User string `json:"user"`
	Kind string `json:"kind"`
	Body string `json:"body"`
}

// nodeImports 讓現行 Node 路由在同一個測試庫依序處理請求。
func nodeImports(t *testing.T, s *store.Store, requests []nodeRequest) []response {
	t.Helper()
	ctx, cancel := context.WithTimeout(t.Context(), 6*time.Minute)
	defer cancel()
	in, err := json.Marshal(requests)
	if err != nil {
		t.Fatal(err)
	}
	cmd := exec.CommandContext(ctx, "node", "--experimental-transform-types", "--import", "./tests/setup/register.mjs",
		"server/testdata/import-routes.mjs")
	cmd.Dir = "../../.." // Node 從目前目錄尋找 lib/pgSyncWorker.cjs，找不到時會一直等待
	cmd.Env = []string{
		"PATH=" + os.Getenv("PATH"), "NODE_ENV=test", "DATABASE_URL=" + s.Pool.Config().ConnString(),
		"ENV_PATH=" + filepath.Join(t.TempDir(), ".env"), "JWT_SECRET=synthetic-only", "API_TOKEN_ENCRYPTION_KEY=synthetic-only",
	}
	var stderr bytes.Buffer
	cmd.Stdin, cmd.Stderr = bytes.NewReader(in), &stderr
	raw, err := cmd.Output()
	if err != nil {
		t.Fatalf("Node 無法處理匯入：%v\n%s", err, stderr.String())
	}
	lines := bytes.Split(bytes.TrimSpace(raw), []byte("\n"))
	var out []response
	if err := json.Unmarshal(lines[len(lines)-1], &out); err != nil || len(out) != len(requests) {
		t.Fatalf("Node 的輸出不完整：%v，%d 筆", err, len(out))
	}
	return out
}

// snapshot 讀出一個使用者的所有資料，每一欄都轉成文字。
// 識別碼換成名稱或備註，時間只留下有沒有值，才能互相比較。
func snapshot(t *testing.T, s *store.Store, user string) []string {
	t.Helper()
	var out []string
	for _, query := range []string{
		`SELECT 'account ' || (to_jsonb(a) - 'id' - 'user_id' - 'updated_at' - 'linked_bank_id')::text || (updated_at > 1700000000000) || ' 連結 ' ||
			COALESCE((SELECT b.name || b.initial_balance FROM accounts b WHERE b.id = a.linked_bank_id AND b.user_id = a.user_id), '[' || a.linked_bank_id || ']', 'NULL')
			FROM accounts a WHERE user_id = $1 ORDER BY 1`,
		`SELECT 'category ' || (to_jsonb(c) - 'id' - 'user_id' - 'parent_id')::text || ' 上層 ' ||
			COALESCE((SELECT p.type || p.name FROM categories p WHERE p.id = c.parent_id AND p.user_id = c.user_id), '[' || c.parent_id || ']', 'NULL')
			FROM categories c WHERE user_id = $1 ORDER BY 1`,
		`SELECT 'tag ' || (to_jsonb(g) - 'id' - 'user_id' - 'created_at' - 'updated_at')::text || (created_at > 1700000000000) FROM transaction_tags g WHERE user_id = $1 ORDER BY 1`,
		`SELECT 'transaction ' || (to_jsonb(t) - 'id' - 'user_id' - 'created_at' - 'updated_at' - 'category_id' - 'account_id' - 'linked_id' - 'transfer_to_account_id')::text
			|| (created_at > 1700000000000) || (created_at = updated_at) || ' 分類 ' ||
			COALESCE((SELECT c.type || c.name || c.sort_order FROM categories c WHERE c.id = t.category_id AND c.user_id = t.user_id), '[' || t.category_id || ']', 'NULL') || ' 帳戶 ' ||
			COALESCE((SELECT a.name || a.initial_balance FROM accounts a WHERE a.id = t.account_id AND a.user_id = t.user_id), '[' || t.account_id || ']', 'NULL') || ' 轉入 ' ||
			COALESCE((SELECT a.name || a.initial_balance FROM accounts a WHERE a.id = t.transfer_to_account_id AND a.user_id = t.user_id), '[' || t.transfer_to_account_id || ']', 'NULL') || ' 配對 ' ||
			COALESCE((SELECT o.type || o.date || o.amount || o.note FROM transactions o WHERE o.id = t.linked_id AND o.user_id = t.user_id), '[' || t.linked_id || ']', 'NULL') || ' 標籤 ' ||
			COALESCE((SELECT string_agg(g.name, '|' ORDER BY g.name_key) FROM transaction_tag_links l JOIN transaction_tags g ON g.id = l.tag_id WHERE l.transaction_id = t.id AND l.user_id = t.user_id), '')
			FROM transactions t WHERE user_id = $1 ORDER BY 1`,
		`SELECT 'audit ' || (to_jsonb(x) - 'id' - 'user_id' - 'timestamp' - 'ip_address')::text FROM data_operation_audit_log x WHERE user_id = $1 ORDER BY 1`,
	} {
		rows, err := s.Pool.Query(t.Context(), query, user)
		if err != nil {
			t.Fatal(err)
		}
		list, err := pgx.CollectRows(rows, pgx.RowTo[string])
		if err != nil {
			t.Fatal(err)
		}
		out = append(out, list...)
	}
	return out
}

// seed 建立匯入前就有的資料，包含同名帳戶、不同收支類型的同名分類、停用的標籤與欄位為 NULL 的舊交易。
func seed(t *testing.T, s *store.Store, user string) {
	t.Helper()
	testdb.User(t, s, user)
	for _, sql := range []string{
		`INSERT INTO accounts (id, user_id, name, initial_balance, category) VALUES
			($1 || 'a1', $1, '現金', 1, 'cash'), ($1 || 'a2', $1, '主要銀行', 2, 'bank'), ($1 || 'a3', $1, '現金', 3, 'cash')`,
		`INSERT INTO categories (id, user_id, name, type, parent_id, sort_order) VALUES
			($1 || 'c1', $1, '餐飲', 'expense', '', 3), ($1 || 'c2', $1, '早餐', 'expense', $1 || 'c1', 4),
			($1 || 'c3', $1, '薪資', 'income', NULL, 5), ($1 || 'c4', $1, '其他', 'income', '', 6),
			($1 || 'c5', $1, '其他', 'expense', '', 7), ($1 || 'c6', $1, '其他', 'expense', $1 || 'c1', 8),
			($1 || 'c7', $1, '孤兒', 'expense', 'missing', 9)`,
		`INSERT INTO transaction_tags (id, user_id, name, name_key, is_active, created_at, updated_at) VALUES
			($1 || 'g1', $1, 'Trip', 'trip', 1, 1, 1), ($1 || 'g2', $1, '停用', '停用', 0, 1, 1)`,
		`INSERT INTO transactions (id, user_id, type, amount, date, category_id, account_id, note, created_at, updated_at) VALUES
			($1 || 't1', $1, 'expense', 12.50, '2026-01-02', $1 || 'c1', $1 || 'a2', '已存在', 1, 1),
			($1 || 't2', $1, 'income', 0.1, '2026-01-03', NULL, NULL, NULL, 1, 1)`,
	} {
		testdb.Exec(t, s, sql, user)
	}
}
