package apitoken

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

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tasks"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// people 是登入檢查的替身：Cookie 的值就是使用者。
//
// 發出憑證的端點會在寫入前再確認一次登入，所以第一次使用時補上登入紀錄。
type people struct {
	access.Ledgers
	db *store.Store
}

func (p people) Authenticate(r *http.Request) (auth.Identity, error) {
	id := httpapi.CookieValue(r.Header, "authToken")
	if id == "" {
		return auth.Identity{}, httpapi.Reject(401, "未登入")
	}
	_, err := p.db.Pool.Exec(r.Context(), `INSERT INTO login_sessions (id, user_id, token_hash, device_name, ip_address, login_at, revoked_at)
		VALUES ('session-' || $1::text, $1, '', '', '', 1, 0) ON CONFLICT DO NOTHING`, id)
	return auth.Identity{OwnerID: id, ActorID: id, SessionID: "session-" + id}, err
}
func (people) CheckAdmin(*http.Request, auth.Identity, bool) error { return nil }
func (people) IsDataPath(string) bool                              { return false }

type fixture struct {
	t    *testing.T
	d    *core.Deps
	ms   atomic.Int64
	logs bytes.Buffer
}

var start = time.Date(2026, 12, 23, 6, 0, 0, 0, time.UTC)

// setup 建立測試站。rules 有值時換成較小的額度，要在第一次呼叫 From 之前設定。
func setup(t *testing.T, s *store.Store, rules ...httpapi.APIRules) *fixture {
	t.Helper()
	f := &fixture{t: t}
	f.ms.Store(start.UnixMilli())
	log := slog.New(slog.NewTextHandler(&f.logs, &slog.HandlerOptions{Level: slog.LevelDebug}))
	env := config.FromMap(nil)
	now := func() time.Time { return time.UnixMilli(f.ms.Load()) }
	group := tasks.New(log)
	t.Cleanup(group.Wait)
	f.d = &core.Deps{
		Env: env, Store: s, Log: log, Now: now, Tasks: group, ClientIP: httpapi.ClientIPFunc(env),
		Access: &access.Guard{Auth: people{db: s}, Ledgers: people{}},
		Audit:  audit.New(audit.Options{Store: s, Env: env, Now: now, Log: log}),
	}
	f.d.Ledger = ledger.New(ledger.Options{Store: s, Env: env, Now: now, Log: log, Tasks: group, Hooks: &f.d.Access.Hooks})
	for _, r := range rules {
		sharedLimits(f.d, r)
	}
	return f
}

func (f *fixture) advance(d time.Duration) { f.ms.Add(d.Milliseconds()) }

// site 走完整的入口與路由。
func (f *fixture) site() http.Handler {
	rt := httpapi.NewRouter("integrations,v1", http.NotFoundHandler())
	rt.Log = f.d.Log
	RegisterSettings(rt, f.d)
	RegisterV1(rt, f.d)
	return httpapi.Entry(httpapi.EntryOptions{Env: f.d.Env, Now: f.d.Now, Log: f.d.Log})(rt)
}

func newRequest(method, target, user, body string) *http.Request {
	r := httptest.NewRequest(method, target, strings.NewReader(body))
	if user != "" {
		r.Header.Set("Cookie", "authToken="+user)
		r.Header.Set("Origin", "http://example.com")
	}
	return r
}

func bearerRequest(method, target, token, body string) *http.Request {
	r := newRequest(method, target, "", body)
	r.Header.Set("Authorization", "Bearer "+token)
	return r
}

func send(h http.Handler, r *http.Request) *httptest.ResponseRecorder {
	w := httptest.NewRecorder()
	h.ServeHTTP(w, r)
	return w
}

// serve 執行單一處理函式，不經過路由。
func (f *fixture) serve(h httpapi.Handler, r *http.Request) *httptest.ResponseRecorder {
	return send(httpapi.Serve(f.d.Log, h), r)
}

type created struct {
	Token  summary `json:"token"`
	Secret string  `json:"secret"`
}

func decode[T any](t *testing.T, w *httptest.ResponseRecorder) T {
	t.Helper()
	var v T
	if err := json.Unmarshal(w.Body.Bytes(), &v); err != nil {
		t.Fatalf("%d %s：%v", w.Code, w.Body, err)
	}
	return v
}

func (f *fixture) issue(user, body string) created {
	f.t.Helper()
	w := send(f.site(), newRequest("POST", "/api/user/api-tokens", user, body))
	if w.Code != 201 {
		f.t.Fatalf("建立權杖得到 %d %s", w.Code, w.Body)
	}
	return decode[created](f.t, w)
}

// insertToken 直接寫入資料庫，模擬 Node 先前建立的權杖。
func (f *fixture) insertToken(id, user, token, scopes string, expiresAt, revokedAt any) {
	f.t.Helper()
	testdb.Exec(f.t, f.d.Store, `INSERT INTO api_tokens (id, user_id, name, token_hash, token_prefix, scopes, created_at, last_used_at, expires_at, revoked_at)
		VALUES ($1, $2, $1, encode(sha256(convert_to($3, 'UTF8')), 'hex'), left($3, 14), $4, 1, 0, $5, $6)`, id, user, token, scopes, expiresAt, revokedAt)
}

func (f *fixture) lastUsed(id string) int64 {
	f.t.Helper()
	return testdb.One[int64](f.t, f.d.Store, "SELECT last_used_at FROM api_tokens WHERE id = $1", id)
}

func check(t *testing.T, name string, w *httptest.ResponseRecorder, status int, body string) {
	t.Helper()
	if w.Code != status || w.Body.String() != body {
		t.Errorf("%s：得到 %d %s，應為 %d %s", name, w.Code, w.Body, status, body)
	}
}
