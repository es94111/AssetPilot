// Package testapp 用正式的組裝啟動整個 API，測試從入口檢查、登入到路由的完整流程。
//
// 登入者有真正的工作階段，管理員與唯讀管理員的檢查也是正式的。正式程式不可匯入這個套件。
package testapp

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"log/slog"
	"net"
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/app"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// JWTSecret 是測試專用的簽章密鑰，和 Node 對照時兩邊要相同。
const JWTSecret = "testapp-only-secret-not-for-production"

// Now 是伺服器固定的時間。
var Now = time.Date(2026, 12, 23, 4, 0, 0, 0, time.UTC)

// Options 的欄位都可以省略。
type Options struct {
	Routes string            // GO_ROUTES，預設 all
	Env    map[string]string // 其他環境變數
	HTTP   http.RoundTripper // 預設拒絕所有對外連線
}

type App struct {
	*app.App
	t      testing.TB
	mu     sync.Mutex
	tokens map[string]string
}

type offline struct{ t testing.TB }

func (o offline) RoundTrip(r *http.Request) (*http.Response, error) {
	o.t.Errorf("測試不應對外連線：%s", r.URL.Host)
	return nil, fmt.Errorf("測試不可連到 %s", r.URL.Host)
}

// New 建立伺服器，和測試共用 s 的連線池，併發測試先開滿的連線才用得到。
func New(t testing.TB, s *store.Store, o Options) *App {
	t.Helper()
	c := s.Pool.Config().ConnConfig
	env := map[string]string{
		"DATABASE_URL": fmt.Sprintf("postgres://%s:%s@%s/%s", c.User, c.Password, net.JoinHostPort(c.Host, fmt.Sprint(c.Port)), c.Database),
		"JWT_SECRET":   JWTSecret, "NODE_ENV": "test", "GO_ROUTES": "all", "TRANSACTION_PHOTO_LOCAL_DIR": t.TempDir(),
	}
	if o.Routes != "" {
		env["GO_ROUTES"] = o.Routes
	}
	for k, v := range o.Env {
		env[k] = v
	}
	if o.HTTP == nil {
		o.HTTP = offline{t}
	}
	a, err := app.New(t.Context(), app.Options{
		Env: config.FromMap(env), Now: func() time.Time { return Now }, HTTP: &http.Client{Transport: o.HTTP},
		Log:    slog.New(slog.NewTextHandler(t.Output(), &slog.HandlerOptions{Level: slog.LevelError})),
		Legacy: http.NotFoundHandler(),
	})
	if err != nil {
		t.Fatal(err)
	}
	if err := a.Check(t.Context()); err != nil {
		t.Fatal(err)
	}
	own := a.Deps.Store.Pool
	a.Deps.Store.Pool = s.Pool
	t.Cleanup(func() {
		_ = a.Deps.Tasks.Close(context.Background())
		own.Close()
	})
	return &App{App: a, t: t, tokens: map[string]string{}}
}

// User 新增使用者。role 是 super、readonly，或空字串代表一般使用者。
func User(t testing.TB, s *store.Store, id, role string) {
	t.Helper()
	testdb.User(t, s, id)
	if role != "" {
		testdb.Exec(t, s, "UPDATE users SET is_admin = 1, admin_role = $2 WHERE id = $1", id, role)
	}
}

// Token 回傳這個人的登入憑證，第一次使用時才登入。
func (a *App) Token(user string) string {
	a.mu.Lock()
	defer a.mu.Unlock()
	if a.tokens[user] == "" {
		s, err := a.Deps.Auth.CreateSession(a.t.Context(), httptest.NewRequest("POST", "/", nil), user, 0)
		if err != nil {
			a.t.Fatal(err)
		}
		a.tokens[user] = s.Token
	}
	return a.tokens[user]
}

// Request 建立一個請求。user 是空字串代表沒有登入。body 可以是 nil、位元組或任何能轉成 JSON 的值。
func (a *App) Request(user, method, target string, body any, headers ...string) *http.Request {
	a.t.Helper()
	var content io.Reader
	switch b := body.(type) {
	case nil:
	case []byte:
		content = bytes.NewReader(b)
	default:
		text, err := json.Marshal(b)
		if err != nil {
			a.t.Fatal(err)
		}
		content = bytes.NewReader(text)
	}
	r := httptest.NewRequestWithContext(a.t.Context(), method, target, content)
	r.Header.Set("Origin", "http://"+r.Host)
	if user != "" {
		r.Header.Set("Cookie", auth.CookieName+"="+a.Token(user))
	}
	for i := 0; i+1 < len(headers); i += 2 {
		r.Header.Set(headers[i], headers[i+1])
	}
	return r
}

// Do 送出請求。
func (a *App) Do(user, method, target string, body any, headers ...string) *httptest.ResponseRecorder {
	a.t.Helper()
	w := httptest.NewRecorder()
	a.Handler.ServeHTTP(w, a.Request(user, method, target, body, headers...))
	return w
}

// Want 送出請求，並核對狀態碼與整份 JSON。欄位順序不影響結果。
func (a *App) Want(user, method, target string, body any, status int, want string) {
	a.t.Helper()
	w := a.Do(user, method, target, body)
	if got := w.Body.String(); w.Code != status || Canonical(got) != Canonical(want) {
		a.t.Errorf("%s %s（%s）\n得到 %d %s\n應為 %d %s", method, target, user, w.Code, got, status, want)
	}
}

// Canonical 讓兩份 JSON 可以直接比較。不是 JSON 時原樣回傳。
func Canonical(text string) string {
	var v any
	if json.Unmarshal([]byte(text), &v) != nil {
		return text
	}
	b, _ := json.Marshal(v)
	return string(b)
}
