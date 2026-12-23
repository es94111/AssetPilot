package mcpserver

import (
	"bytes"
	"encoding/json"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const appURL = "https://assets.example.test"

var start = time.Date(2026, 12, 23, 4, 0, 0, 0, time.UTC)

func quiet(t testing.TB) *slog.Logger {
	return slog.New(slog.NewTextHandler(t.Output(), &slog.HandlerOptions{Level: slog.LevelError}))
}

type obj = map[string]any

// site 是只有 MCP 端點的伺服器，時間由測試控制。
type site struct {
	http.Handler
	t     testing.TB
	db    *store.Store
	d     *core.Deps
	clock atomic.Int64
	log   *bytes.Buffer
}

func newSite(t testing.TB, db *store.Store) *site {
	t.Helper()
	s := &site{t: t, db: db, log: &bytes.Buffer{}}
	s.clock.Store(start.UnixMilli())
	now := func() time.Time { return time.UnixMilli(s.clock.Load()) }
	env := config.FromMap(map[string]string{"APP_URL": appURL, "NODE_ENV": "production"})
	log := slog.New(slog.NewTextHandler(s.log, nil))
	s.d = &core.Deps{
		Env: env, Store: db, Log: log, Now: now, Audit: audit.New(audit.Options{Store: db, Env: env, Now: now, Log: log}),
		Ledger: ledger.New(ledger.Options{Store: db, Env: env, Now: now, Log: log}), ClientIP: httpapi.ClientIPFunc(env),
	}
	rt := httpapi.NewRouter("mcp", http.NotFoundHandler())
	rt.Log = log
	Register(rt, s.d)
	s.Handler = rt
	return s
}

// setup 建立使用者 u、viewer、other，以及 home 建立的共用帳本 shared，資料擁有者是 pool：u 可以編輯，viewer 唯讀。
// 個人存取憑證的原文是 ap_mcp_ 加上名稱：u 有全部權限，read 唯讀，create 與 note 各開一項，都屬於 u。
func setup(t testing.TB, db *store.Store) *site {
	t.Helper()
	s := newSite(t, db)
	for _, id := range []string{"u", "viewer", "other", "home"} {
		testdb.User(t, db, id)
	}
	s.exec(`INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at, updated_at)
		VALUES ('shared', '家庭', 'home', 'pool', 'Pacific/Kiritimati', 1, 5, 5)`)
	s.exec(`INSERT INTO ledger_members (ledger_id, user_id, role, joined_at)
		VALUES ('shared', 'home', 'owner', 1), ('shared', 'u', 'editor', 1), ('shared', 'viewer', 'viewer', 1)`)
	// 和 Node 啟動時補上的個人帳本相同。
	s.exec(`INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, is_shared, created_at, updated_at) SELECT 'personal:' || id, 'Personal ledger', id, id, 0, 0, 0 FROM users`)
	s.exec(`INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) SELECT id, owner_user_id, 'owner', 0 FROM financial_ledgers WHERE is_shared = 0`)
	for _, c := range []struct {
		name, user   string
		create, note int
	}{{"u", "u", 1, 1}, {"read", "u", 0, 0}, {"create", "u", 1, 0}, {"note", "u", 0, 1}, {"viewer", "viewer", 1, 1}, {"other", "other", 1, 1}} {
		s.exec(`INSERT INTO mcp_credentials (id, user_id, name, token_hash, created_at, last_used_at, expires_at, revoked_at, allow_create, allow_update_note)
			VALUES ('cred-' || $1, $2, '憑證 ' || $1, encode(sha256(convert_to('ap_mcp_' || $1, 'UTF8')), 'hex'), 1, 0, 0, 0, $3, $4)`, c.name, c.user, c.create, c.note)
	}
	return s
}

func (s *site) exec(sql string, args ...any) {
	s.t.Helper()
	testdb.Exec(s.t, s.db, sql, args...)
}

func (s *site) count(from string, args ...any) int {
	s.t.Helper()
	return testdb.One[int](s.t, s.db, "SELECT count(*) FROM "+from, args...)
}

func (s *site) text(sql string, args ...any) string {
	s.t.Helper()
	return testdb.One[string](s.t, s.db, sql, args...)
}

// headers 是 MCP 用戶端送出的標頭。
func headers(token string) map[string]string {
	h := map[string]string{"Accept": "application/json, text/event-stream", "Content-Type": "application/json"}
	if token != "" {
		h["Authorization"] = "Bearer ap_mcp_" + token
	}
	return h
}

func request(method, body string, headers map[string]string) *http.Request {
	r := httptest.NewRequest(method, "/api/mcp", strings.NewReader(body))
	for name, value := range headers {
		r.Header.Set(name, value)
	}
	return r
}

func callBody(name string, args obj) string {
	params := obj{"name": name}
	if args != nil {
		params["arguments"] = args
	}
	b, err := json.Marshal(obj{"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": params})
	if err != nil {
		panic(err)
	}
	return string(b)
}

// result 讀出工具的文字結果。
func result(t testing.TB, w *httptest.ResponseRecorder) (text string, failed bool) {
	t.Helper()
	data, _, _ := strings.Cut(strings.TrimPrefix(w.Body.String(), "event: message\ndata: "), "\n")
	var v struct {
		Result struct {
			Content []struct{ Type, Text string }
			IsError bool
		}
	}
	if err := json.Unmarshal([]byte(data), &v); err != nil || w.Code != http.StatusOK || len(v.Result.Content) != 1 {
		t.Fatalf("不是工具的結果：%d %s", w.Code, w.Body)
	}
	return v.Result.Content[0].Text, v.Result.IsError
}

// call 以指定的憑證呼叫工具。
func (s *site) call(token, name string, args obj) (string, bool) {
	s.t.Helper()
	w := httptest.NewRecorder()
	s.ServeHTTP(w, request(http.MethodPost, callBody(name, args), headers(token)))
	return result(s.t, w)
}

// must 呼叫工具並確認成功。
func (s *site) must(token, name string, args obj) obj {
	s.t.Helper()
	text, failed := s.call(token, name, args)
	var v obj
	if failed || json.Unmarshal([]byte(text), &v) != nil {
		s.t.Fatalf("%s %v 失敗：%s", name, args, text)
	}
	return v
}

// refuse 呼叫工具，並確認錯誤文字完全相同。
func (s *site) refuse(token, name string, args obj, want string) {
	s.t.Helper()
	if text, failed := s.call(token, name, args); !failed || text != want {
		s.t.Errorf("%s %v 得到 %v %s，應拒絕並回覆 %s", name, args, failed, text, want)
	}
}

// account 建立帳戶。信用卡的 debt 是初始欠款，由 bank 扣款。
func (s *site) account(owner, id, category, kind, currency string, balance float64, bank string) {
	s.t.Helper()
	s.exec(`INSERT INTO accounts (id, user_id, name, category, account_type, currency, initial_balance, linked_bank_id, overseas_fee_rate, is_active, created_at, updated_at)
		VALUES ($1, $2, '帳戶 ' || $1, $3, $4, $5, $6, $7, 1.5, 1, '2026-01-01', 7)`, id, owner, category, kind, currency, balance, bank)
}
