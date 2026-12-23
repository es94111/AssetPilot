package reconciliation

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const base = "/api/reconciliation/"

type obj = map[string]any

type site struct {
	*testapi.API
	t *testing.T
	s *store.Store
	d *core.Deps
}

func newSite(t *testing.T, s *store.Store) site {
	t.Helper()
	e := site{t: t, s: s}
	e.API = testapi.New(t, s, func(rt *httpapi.Router, d *core.Deps) {
		d.Audit = audit.New(audit.Options{Store: s, Env: d.Env, Now: d.Now, Log: d.Log})
		e.d = d
		Register(rt, d)
	})
	return e
}

func (e site) request(user, method, path, body string) *http.Request {
	return e.Request(user, method, base+path, body, "User-Agent", "recon-test")
}

type response struct {
	Status int `json:"status"`
	Body   obj `json:"body"`
}

func (e site) send(user, method, path, body string) response {
	e.t.Helper()
	w := httptest.NewRecorder()
	e.ServeHTTP(w, e.request(user, method, path, body))
	return decode(e.t, w)
}

func decode(t *testing.T, w *httptest.ResponseRecorder) response {
	t.Helper()
	out := response{Status: w.Code}
	if err := json.Unmarshal(w.Body.Bytes(), &out.Body); err != nil {
		t.Errorf("回應不是 JSON：%v %s", err, w.Body)
	}
	return out
}

func text(v any) string { b, _ := json.Marshal(v); return string(b) }

type nodeRequest struct {
	User   string `json:"user"`
	Method string `json:"method"`
	Path   string `json:"path"`
	Body   string `json:"body"`
}

// nodeAnswers 讓現行 Node 路由在同一個測試庫依序處理請求。
func nodeAnswers(t *testing.T, s *store.Store, requests []nodeRequest) []response {
	t.Helper()
	ctx, cancel := context.WithTimeout(t.Context(), 6*time.Minute)
	defer cancel()
	cmd := exec.CommandContext(ctx, "node", "--experimental-transform-types", "--import", "./tests/setup/register.mjs",
		"server/testdata/reconciliation-routes.mjs")
	cmd.Dir = "../../.." // Node 從目前目錄尋找 lib/pgSyncWorker.cjs，找不到時會一直等待
	cmd.Env = []string{
		"PATH=" + os.Getenv("PATH"), "NODE_ENV=test", "DATABASE_URL=" + s.Pool.Config().ConnString(),
		"ENV_PATH=" + filepath.Join(t.TempDir(), ".env"), "JWT_SECRET=synthetic-only", "API_TOKEN_ENCRYPTION_KEY=synthetic-only",
	}
	var stderr bytes.Buffer
	cmd.Stdin, cmd.Stderr = strings.NewReader(text(requests)), &stderr
	raw, err := cmd.Output()
	if err != nil {
		t.Fatalf("Node 無法處理對帳：%v\n%s", err, stderr.String())
	}
	lines := bytes.Split(bytes.TrimSpace(raw), []byte("\n"))
	var out []response
	if err := json.Unmarshal(lines[len(lines)-1], &out); err != nil || len(out) != len(requests) {
		t.Fatalf("Node 的輸出不完整：%v，%d 筆", err, len(out))
	}
	return out
}

// comparable 拿掉每次都不同的識別碼與時間，並把清單排序。順序由 TestSessionsAndItemsOrder 核對。
func comparable(v any, user string) any {
	switch x := v.(type) {
	case obj:
		out := obj{}
		for name, value := range x {
			if slices.Contains([]string{"id", "sessionId", "createdAt", "updatedAt"}, name) {
				value = value != nil && value != "" && value != 0.0
			}
			out[name] = comparable(value, user)
			if name == "items" || name == "sessions" || name == "profiles" {
				slices.SortFunc(out[name].([]any), func(a, b any) int { return strings.Compare(text(a), text(b)) })
			}
		}
		return out
	case []any:
		out := make([]any, len(x))
		for i, item := range x {
			out[i] = comparable(item, user)
		}
		return out
	case string:
		return strings.ReplaceAll(x, user, "USER")
	}
	return v
}

// snapshot 讀出一個使用者寫入的所有資料，每一欄都轉成文字。
func snapshot(t *testing.T, s *store.Store, user string) []string {
	t.Helper()
	var out []string
	for _, query := range []string{
		`SELECT 'profile ' || (to_jsonb(p) - 'id' - 'created_at' - 'updated_at')::text || (created_at > 1700000000000) || (updated_at >= created_at)
			FROM reconciliation_import_profiles p WHERE user_id = $1 ORDER BY 1`,
		`SELECT 'session ' || (to_jsonb(r) - 'id' - 'created_at' - 'profile_id')::text || (created_at > 1700000000000) || (profile_id <> '')
			FROM reconciliation_sessions r WHERE user_id = $1 ORDER BY 1`,
		`SELECT 'item ' || (to_jsonb(i) - 'id' - 'created_at' - 'session_id')::text || (i.created_at = r.created_at) || r.filename
			FROM reconciliation_items i JOIN reconciliation_sessions r ON r.id = i.session_id WHERE i.user_id = $1 ORDER BY 1`,
		`SELECT 'audit ' || (to_jsonb(x) - 'id' - 'timestamp' - 'ip_address' - 'metadata')::text ||
			regexp_replace(metadata, '"(reconciliation_session_id|reconciliation_profile_id)":"[0-9a-f]{32}"', '"\1":"ID"', 'g')
			FROM data_operation_audit_log x WHERE user_id = $1 ORDER BY 1`,
	} {
		rows, err := s.Pool.Query(t.Context(), query, user)
		if err != nil {
			t.Fatal(err)
		}
		list, err := pgx.CollectRows(rows, pgx.RowTo[string])
		if err != nil {
			t.Fatal(err)
		}
		for _, line := range list {
			out = append(out, strings.ReplaceAll(line, user, "USER"))
		}
	}
	slices.Sort(out)
	return out
}

// seed 建立對帳前就有的帳本，包含手續費、轉帳、沒有台幣金額的舊交易，以及剛好在期間邊界的日期。
func seed(t *testing.T, s *store.Store, user string) {
	t.Helper()
	testdb.User(t, s, user)
	// 舊版升級的資料庫沒有這個檢查條件，舊交易的台幣金額可能是負數。
	testdb.Exec(t, s, "ALTER TABLE transactions DROP CONSTRAINT IF EXISTS transactions_twd_amount_nonnegative")
	for _, sql := range []string{
		`INSERT INTO accounts (id, user_id, name) VALUES ($1 || 'bank', $1, '銀行'), ($1 || 'cash', $1, '現金')`,
		`INSERT INTO categories (id, user_id, name, type) VALUES ($1 || 'food', $1, '餐飲', 'expense')`,
		`INSERT INTO transactions (id, user_id, type, amount, twd_amount, date, category_id, account_id, note, is_fx_fee, created_at, updated_at)
			SELECT $1 || x.id, $1, x.type, x.amount, x.twd, x.date, CASE WHEN x.food THEN $1 || 'food' END, $1 || x.account, x.note, x.fee, 1, 1 FROM (VALUES
			('t01', 'expense', 10, 320.5, '2026-09-10', true, 'bank', '外幣午餐', 0),
			('t02', 'expense', 1, 4.8, '2026-09-10', false, 'bank', '手續費', 1),
			('t03', 'expense', 100, 0, '2026-09-10', true, 'bank', '', 0),
			('t04', 'expense', 100, NULL, '2026-09-10', false, 'cash', NULL, 0),
			('t05', 'income', 500, 500, '2026-09-07', false, 'bank', '薪資', 0),
			('t06', 'transfer_in', 60, 60, '2026-09-12', false, 'cash', '轉入', 0),
			('t07', 'transfer_out', 60, 60, '2026-09-12', false, 'bank', '轉出', 0),
			('t08', 'expense', 70, -70, '2026-09-13', false, 'bank', repeat('長', 600), 0),
			('t09', 'expense', 100, 100, '2026-09-06', false, 'bank', '早四天', 0),
			('t10', 'expense', 88, 88, '2026-09-16', false, 'bank', '晚三天', 0),
			('t11', 'expense', 88, 88, '2026-09-17', false, 'bank', '晚四天', 0),
			('t12', 'expense', 1, 1, '2026-2-31', false, 'bank', '壞日期', 0)
			) AS x(id, type, amount, twd, date, food, account, note, fee)`,
	} {
		testdb.Exec(t, s, sql, user)
	}
}
