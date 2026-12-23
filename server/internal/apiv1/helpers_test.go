package apiv1

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/invoices"
	"github.com/es94111/AssetPilot/server/internal/reports"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const base = "/api/v1"

type obj = map[string]any

type env struct {
	*testapi.API
	t  *testing.T
	s  *store.Store
	d  *core.Deps
	rt *httpapi.Router

	summary summarizer // 測試可以換掉，留空時用 reports.LoadIncomeExpense
}

// setup 建立使用者 u、viewer、other，以及資料屬於 home 的共用帳本 shared：u 可以編輯，viewer 唯讀。
// 每個人都有同名、擁有全部權限的權杖。
func setup(t *testing.T) *env {
	t.Helper()
	return prepare(t, testdb.New(t))
}

func prepare(t *testing.T, s *store.Store) *env {
	t.Helper()
	e := &env{t: t, s: s}
	for _, id := range []string{"u", "viewer", "other", "home"} {
		testdb.User(t, s, id)
		e.token(id, id, apitoken.Scopes()...)
	}
	e.exec(`INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at, updated_at)
		VALUES ('shared', '家庭', 'home', 'home', 'Pacific/Kiritimati', 1, 5, 5)`)
	e.exec(`INSERT INTO ledger_members (ledger_id, user_id, role, joined_at)
		VALUES ('shared', 'home', 'owner', 1), ('shared', 'u', 'editor', 1), ('shared', 'viewer', 'viewer', 1)`)
	e.API = testapi.New(t, s, func(rt *httpapi.Router, d *core.Deps) {
		d.Env = config.FromMap(map[string]string{
			"NODE_ENV": "test", "INVOS_CONNECTION_ENCRYPTION_KEY": base64.StdEncoding.EncodeToString(make([]byte, 32)),
		})
		e.d, e.rt = d, rt
		handlers{d, apitoken.From(d), invoices.From(d), func(ctx context.Context, db dbq.DBTX, now time.Time, owner, from, to, tz string) (reports.IncomeExpense, error) {
			if e.summary != nil {
				return e.summary(ctx, db, now, owner, from, to, tz)
			}
			return reports.LoadIncomeExpense(ctx, db, now, owner, from, to, tz)
		}}.register(rt)
	})
	return e
}

func (e *env) exec(sql string, args ...any) {
	e.t.Helper()
	testdb.Exec(e.t, e.s, sql, args...)
}

func (e *env) count(from string, args ...any) int {
	e.t.Helper()
	return testdb.One[int](e.t, e.s, "SELECT count(*) FROM "+from, args...)
}

// token 建立權杖，原文是 ap_api_ 加上 name。
func (e *env) token(name, user string, scopes ...apitoken.Scope) {
	e.t.Helper()
	list := make([]string, len(scopes))
	for i, s := range scopes {
		list[i] = string(s)
	}
	e.exec(`INSERT INTO api_tokens (id, user_id, name, token_hash, token_prefix, scopes, created_at, last_used_at, expires_at, revoked_at)
		VALUES ($1, $2, $1, encode(sha256(convert_to('ap_api_' || $1, 'UTF8')), 'hex'), 'ap_api_', $3, 1, 0, 0, 0)`, name, user, strings.Join(list, " "))
}

// basics 建立帳戶、分類與標籤，資料擁有者是 owner，識別碼加上 prefix。
func (e *env) basics(owner, prefix string) {
	e.t.Helper()
	for _, a := range []struct {
		id, category, kind, currency string
		fee                          float64
		active                       any
	}{
		{"bank", "bank", "銀行", "TWD", 0, 1}, {"usd", "bank", "銀行", "USD", 0, 1}, {"card", "credit_card", "信用卡", "TWD", 1.5, 1},
		{"off", "credit_card", "信用卡", "TWD", 1.5, 0}, {"unset", "", "信用卡", "TWD", 0, nil},
	} {
		e.exec(`INSERT INTO accounts (id, user_id, name, category, account_type, currency, overseas_fee_rate, is_active, initial_balance, created_at, updated_at)
			VALUES ($1, $2, $1, $3, $4, $5, $6, $7, 0, '2026-01-01', 7)`, prefix+a.id, owner, a.category, a.kind, a.currency, a.fee, a.active)
	}
	for i, c := range [][3]string{{"food", "expense", ""}, {"lunch", "expense", "food"}, {"dinner", "expense", "food"}, {"work", "income", ""}, {"salary", "income", "work"}} {
		parent := c[2]
		if parent != "" {
			parent = prefix + parent
		}
		e.exec(`INSERT INTO categories (id, user_id, name, type, color, parent_id, sort_order, is_default) VALUES ($1, $2, $1, $3, '#112233', $4, $5, 0)`,
			prefix+c[0], owner, c[1], parent, i)
	}
	e.exec(`INSERT INTO transaction_tags (id, user_id, name, name_key, color, is_active, created_at, updated_at) VALUES ($1, $2, $1, $1, '#112233', 1, 1, 1)`, prefix+"trip", owner)
}

// request 建立帶有權杖的請求。token 是空字串代表沒有帶權杖。
func (e *env) request(token, method, path, body string, headers ...string) *http.Request {
	if token != "" {
		headers = append(headers, "Authorization", "Bearer ap_api_"+token)
	}
	return e.Request("", method, base+path, body, headers...)
}

// do 送出請求，並確認回應不會被快取。
func (e *env) do(token, method, path, body string, headers ...string) *httptest.ResponseRecorder {
	e.t.Helper()
	w := httptest.NewRecorder()
	e.ServeHTTP(w, e.request(token, method, path, body, headers...))
	if got := w.Header().Get("Cache-Control"); got != "no-store" {
		e.t.Errorf("%s %s 的 Cache-Control 是 %q", method, path, got)
	}
	return w
}

// want 核對狀態碼與整份 JSON。數值前後的空白與欄位順序不影響結果。
func (e *env) want(token, method, path, body string, status int, want string, headers ...string) {
	e.t.Helper()
	w := e.do(token, method, path, body, headers...)
	if w.Code != status || canonical(e.t, w.Body.String()) != canonical(e.t, want) {
		e.t.Errorf("%s %s %s\n得到 %d %s\n應為 %d %s", method, path, body, w.Code, w.Body, status, want)
	}
}

func canonical(t *testing.T, text string) string {
	t.Helper()
	var v any
	if err := json.Unmarshal([]byte(text), &v); err != nil {
		t.Fatalf("不是 JSON：%q", text)
	}
	b, err := json.Marshal(v)
	if err != nil {
		t.Fatal(err)
	}
	return string(b)
}

func (e *env) read(status int, token, method, path, body string, headers ...string) obj {
	e.t.Helper()
	return testapi.Read[obj](e.t, e.do(token, method, path, body, headers...), status)
}

func failure(code, message string) string {
	return fmt.Sprintf(`{"error":%q,"code":%q}`, message, code)
}

func badField(field, message string) string {
	return fmt.Sprintf(`{"error":%q,"code":"ValidationError","field":%q}`, message, field)
}

// spend 直接寫入一筆交易。
func (e *env) spend(id, owner, kind string, amount float64, date string, createdAt int64, category, account, note any) {
	e.t.Helper()
	e.exec(`INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, currency, date, category_id, account_id, note, is_fx_fee, exclude_from_stats, created_at, updated_at)
		VALUES ($1, $2, $3, $4, $4, $4, 'TWD', $5, $7, $8, $9, 0, 0, $6, $6)`, id, owner, kind, amount, date, createdAt, category, account, note)
}

// events 依序列出寫入的 Webhook，每一則是「類型 內容」。
func (e *env) events() []string {
	e.t.Helper()
	rows, err := e.s.Pool.Query(e.t.Context(), "SELECT event_type || ' ' || (payload::jsonb->'data')::text FROM webhook_deliveries ORDER BY created_at, id")
	if err != nil {
		e.t.Fatal(err)
	}
	out, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		e.t.Fatal(err)
	}
	return out
}

func (e *env) subscribe(owner string) {
	e.t.Helper()
	e.exec(`INSERT INTO webhook_subscriptions (id, user_id, url, secret_encrypted, events, active, created_at, updated_at)
		VALUES ('hook', $1, 'https://hook.example.test', 'x', 'transaction.created transaction.updated transaction.deleted', 1, 1, 1)`, owner)
}
