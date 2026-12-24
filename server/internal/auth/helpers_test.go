package auth_test

import (
	"io"
	"log/slog"
	"maps"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tasks"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

var _ access.Authenticator = (*auth.Service)(nil)

const (
	testSecret = "auth-tests-only-secret-not-real"
	day        = 24 * time.Hour
)

var start = time.UnixMilli(1_798_000_000_123)

// clock 可以在測試中往前撥，多個請求同時讀取也安全。
type clock struct{ ms atomic.Int64 }

func (c *clock) Now() time.Time      { return time.UnixMilli(c.ms.Load()) }
func (c *clock) Add(d time.Duration) { c.ms.Add(d.Milliseconds()) }
func (c *clock) Set(t time.Time)     { c.ms.Store(t.UnixMilli()) }

// roundTrip 代替外部網站，測試不會連到外網。
type roundTrip func(*http.Request) (*http.Response, error)

func (f roundTrip) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

func reply(status int, body string) *http.Response {
	return &http.Response{StatusCode: status, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(body))}
}

type fixture struct {
	*auth.Service
	db    *store.Store
	clock *clock
}

func baseEnv(extra map[string]string) map[string]string {
	env := map[string]string{"JWT_SECRET": testSecret, "NODE_ENV": "production", "ALLOWED_ORIGINS": "https://asset.example.com"}
	maps.Copy(env, extra)
	return env
}

func setup(t *testing.T, db *store.Store, env map[string]string, change ...func(*auth.Options)) *fixture {
	t.Helper()
	if db == nil {
		db = testdb.New(t)
	}
	c := new(clock)
	c.Set(start)
	log := slog.New(slog.DiscardHandler)
	e := config.FromMap(baseEnv(env))
	o := auth.Options{
		Store: db, Env: e, Keys: keyring.Static{}, Now: c.Now, Log: log, Tasks: tasks.New(log), ClientIP: httpapi.ClientIPFunc(e),
		HTTP: &http.Client{Transport: roundTrip(func(r *http.Request) (*http.Response, error) {
			t.Errorf("不應對外連線：%s", r.URL.Host)
			return reply(500, ""), nil
		})},
	}
	for _, f := range change {
		f(&o)
	}
	return &fixture{auth.New(o), db, c}
}

func request(method, token string, headers map[string]string) *http.Request {
	r := httptest.NewRequest(method, "/api/admin/reference", nil)
	if token != "" {
		r.Header.Set("Cookie", "authToken="+token)
	}
	r.Header.Set("Origin", "https://asset.example.com")
	r.Header.Set("X-Forwarded-For", "203.0.113.9")
	for k, v := range headers {
		if v == "" {
			r.Header.Del(k)
		} else {
			r.Header.Set(k, v)
		}
	}
	return r
}

func (f *fixture) signIn(t *testing.T, userID string, version int64, headers map[string]string) auth.Session {
	t.Helper()
	s, err := f.CreateSession(t.Context(), request("POST", "", headers), userID, version)
	if err != nil {
		t.Fatal(err)
	}
	return s
}

type answer struct {
	Status  int
	Body    string
	Cookies []string
}

// respond 走完正式的回應流程，回傳使用者實際收到的內容。
func respond(h httpapi.Handler, r *http.Request) answer {
	w := httptest.NewRecorder()
	httpapi.Serve(slog.New(slog.DiscardHandler), h)(w, r)
	return answer{w.Code, w.Body.String(), w.Header().Values("Set-Cookie")}
}

func (f *fixture) authenticate(r *http.Request) answer {
	return respond(func(r *http.Request) (*httpapi.Response, error) {
		if _, err := f.Authenticate(r); err != nil {
			return nil, err
		}
		return httpapi.Empty(200), nil
	}, r)
}

const cleared = "authToken=; Path=/; Expires=Thu, 01 Jan 1970 00:00:00 GMT"

// want 檢查狀態碼、錯誤文字，以及有沒有清掉登入 Cookie。
func want(t *testing.T, name string, got answer, status int, message string, clears bool) {
	t.Helper()
	body := ""
	if message != "" {
		body = `{"error":"` + message + `"}`
	}
	if got.Status != status || got.Body != body {
		t.Errorf("%s：得到 %d %s，應為 %d %s", name, got.Status, got.Body, status, body)
	}
	if clears != (len(got.Cookies) == 1 && got.Cookies[0] == cleared) || !clears && len(got.Cookies) != 0 {
		t.Errorf("%s：Set-Cookie 是 %q，是否應清除：%v", name, got.Cookies, clears)
	}
}
