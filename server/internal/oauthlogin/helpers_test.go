package oauthlogin

import (
	"bytes"
	"context"
	"encoding/json"
	"io"
	"log/slog"
	"maps"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tasks"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const (
	site     = "https://asset.example.com"
	callback = site + "/app/google-callback"
)

// begin 是整秒，登入 Cookie 的秒數才不會因執行快慢差一秒。
var begin = time.Date(2026, 12, 23, 7, 0, 0, 0, time.UTC)

type fields = map[string]any

// provider 是假的 Google 與 Cloudflare。沒有列出的網址一律失敗。
type provider struct {
	mu       sync.Mutex
	profiles map[string]fields // 授權碼 → userinfo
	tokens   map[string]fields // ID token → tokeninfo
	calls    map[string]int
	reply    func(*http.Request) (int, string, bool) // 蓋過預設的回應
	forms    []string
}

func (p *provider) RoundTrip(r *http.Request) (*http.Response, error) {
	p.mu.Lock()
	defer p.mu.Unlock()
	path := r.URL.Host + r.URL.Path
	p.calls[path]++
	status, body := 200, any(nil)
	if p.reply != nil {
		if code, text, ok := p.reply(r); ok {
			if code == 0 {
				return nil, io.ErrUnexpectedEOF
			}
			return &http.Response{StatusCode: code, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(text))}, nil
		}
	}
	switch path {
	case "oauth2.googleapis.com/token":
		if err := r.ParseForm(); err != nil {
			return nil, err
		}
		p.forms = append(p.forms, r.PostForm.Encode())
		if code := r.PostForm.Get("code"); p.profiles[code] == nil || r.PostForm.Get("redirect_uri") != callback {
			status, body = 400, fields{"error": "invalid_grant", "error_description": "Bad Request"}
		} else {
			body = fields{"access_token": "at-" + code, "id_token": "id"}
		}
	case "www.googleapis.com/oauth2/v3/userinfo":
		body = p.profiles[strings.TrimPrefix(r.Header.Get("Authorization"), "Bearer at-")]
	case "oauth2.googleapis.com/tokeninfo":
		if body = p.tokens[r.URL.Query().Get("id_token")]; body.(fields) == nil {
			status, body = 400, fields{"error": "invalid_token"}
		}
	case "challenges.cloudflare.com/turnstile/v0/siteverify":
		if err := r.ParseForm(); err != nil {
			return nil, err
		}
		body = fields{"success": r.PostForm.Get("response") == "human", "action": "login"}
	default:
		return nil, io.ErrUnexpectedEOF
	}
	b, err := json.Marshal(body)
	if err != nil {
		return nil, err
	}
	return &http.Response{StatusCode: status, Header: http.Header{}, Body: io.NopCloser(bytes.NewReader(b))}, nil
}

func (p *provider) count(path string) int {
	p.mu.Lock()
	defer p.mu.Unlock()
	return p.calls[path]
}

func (p *provider) answer(reply func(*http.Request) (int, string, bool)) {
	p.mu.Lock()
	defer p.mu.Unlock()
	p.reply = reply
}

// fixture 是一套真的登入、帳本與資料庫，只有時間和對外連線是假的。
type fixture struct {
	*Service
	db       *store.Store
	now      atomic.Int64
	http     http.Handler
	provider *provider
	log      bytes.Buffer
}

func setup(t *testing.T, db *store.Store, extra map[string]string) *fixture {
	t.Helper()
	if db == nil {
		db = testdb.New(t)
	}
	env := map[string]string{
		"JWT_SECRET": "oauth-tests-only-secret-not-real", "NODE_ENV": "production", "APP_URL": site, "ALLOWED_ORIGINS": site,
		"GOOGLE_CLIENT_ID": "google-client", "GOOGLE_CLIENT_SECRET": "google-secret-not-real",
		"CLOUDFLARE_TURNSTILE_SECRET_KEY": "turnstile-not-real",
	}
	maps.Copy(env, extra)
	f := &fixture{db: db, provider: &provider{profiles: map[string]fields{}, tokens: map[string]fields{}, calls: map[string]int{}}}
	f.now.Store(begin.UnixMilli())
	now := func() time.Time { return time.UnixMilli(f.now.Load()) }
	e, log := config.FromMap(env), slog.New(slog.NewTextHandler(&f.log, nil))
	client := &http.Client{Transport: f.provider}
	background, clientIP, guard := tasks.New(log), httpapi.ClientIPFunc(e), &access.Guard{}
	users := auth.New(auth.Options{Store: db, Env: e, Keys: keyring.Static{}, Now: now, Log: log, HTTP: client, Tasks: background, ClientIP: clientIP})
	ledgers := ledger.New(ledger.Options{Store: db, Env: e, Now: now, Log: log, Tasks: background, Hooks: &guard.Hooks})
	guard.Auth, guard.Ledgers = users, ledgers
	d := &core.Deps{
		Env: e, Store: db, Log: log, Now: now, HTTP: client, Keys: keyring.Static{}, Tasks: background,
		Access: guard, Auth: users, Ledger: ledgers, ClientIP: clientIP,
	}
	f.Service = From(d)
	rt := httpapi.NewRouter("login,account", http.NotFoundHandler())
	rt.Log = log
	RegisterLogin(rt, d)
	RegisterAccount(rt, d)
	f.http = rt
	return f
}

// ready 讓系統看起來已經完成首次設定，並開放註冊。
func ready(t *testing.T, s *store.Store) {
	t.Helper()
	testdb.Exec(t, s, `INSERT INTO system_bootstrap (id, token_hash, created_at, expires_at, consumed_at, completed_at) VALUES (1, '', 1, 0, 0, 1)
		ON CONFLICT (id) DO UPDATE SET completed_at = 1`)
	testdb.Exec(t, s, "UPDATE system_settings SET public_registration = 1, allowed_registration_emails = '' WHERE id = 1")
}

func (f *fixture) session(t *testing.T, user string) string {
	t.Helper()
	s, err := f.d.Auth.CreateSession(t.Context(), httptest.NewRequest("POST", "/", nil), user, 0)
	if err != nil {
		t.Fatal(err)
	}
	return auth.CookieName + "=" + s.Token
}

func newRequest(ctx context.Context, method, path, cookie string, body any) *http.Request {
	b, err := json.Marshal(body)
	if err != nil {
		panic(err)
	}
	r := httptest.NewRequestWithContext(ctx, method, path, bytes.NewReader(b))
	r.Header.Set("Origin", site)
	r.Header.Set("Cf-Ipcountry", "TW")
	if cookie != "" {
		r.Header.Set("Cookie", cookie)
	}
	return r
}

func (f *fixture) do(t *testing.T, method, path, cookie string, body any) *httptest.ResponseRecorder {
	t.Helper()
	w := httptest.NewRecorder()
	f.http.ServeHTTP(w, newRequest(t.Context(), method, path, cookie, body))
	return w
}

// googleBody 取得新的 state，組出一次 Google 登入。
func (f *fixture) googleBody(code string) fields {
	key, entry := f.google.issue()
	return fields{"code": code, "redirect_uri": callback, "state": key, "bindingToken": entry.binding}
}

func (f *fixture) googleSignIn(t *testing.T, code string) *httptest.ResponseRecorder {
	t.Helper()
	return f.do(t, "POST", "/api/auth/google", "", f.googleBody(code))
}

func wantError(t *testing.T, name string, w *httptest.ResponseRecorder, status int, message string) {
	t.Helper()
	if w.Code != status || w.Body.String() != `{"error":"`+message+`"}` || w.Header().Get("Set-Cookie") != "" {
		t.Errorf("%s：得到 %d %s，應為 %d %s", name, w.Code, w.Body, status, message)
	}
}

func decode(t *testing.T, w *httptest.ResponseRecorder) fields {
	t.Helper()
	out := fields{}
	if err := json.Unmarshal(w.Body.Bytes(), &out); err != nil || w.Code != 200 {
		t.Fatalf("得到 %d %s", w.Code, w.Body)
	}
	return out
}

func count(t *testing.T, s *store.Store, from string, args ...any) int {
	t.Helper()
	return testdb.One[int](t, s, "SELECT count(*) FROM "+from, args...)
}

// lastFailure 讀出最近寫入的登入失敗原因，並清空紀錄。
func lastFailure(t *testing.T, s *store.Store) string {
	t.Helper()
	got := testdb.One[string](t, s, "SELECT COALESCE(string_agg(login_method || ' ' || email || ' ' || failure_reason, ','), '') FROM login_attempt_logs WHERE is_success = 0")
	testdb.Exec(t, s, "DELETE FROM login_attempt_logs")
	return got
}
