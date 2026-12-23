package account_test

import (
	"context"
	"fmt"
	"io"
	"log/slog"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/app"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const (
	origin  = "https://asset.example.com"
	cleared = "authToken=; Path=/; Expires=Thu, 01 Jan 1970 00:00:00 GMT"
	revoked = `{"error":"登入已失效，請重新登入"}`
)

// site 是和正式環境相同的組裝：入口檢查、路由、登入檢查與這個套件。
type site struct {
	*app.App
	db *store.Store
	ms atomic.Int64
}

func (s *site) now() time.Time { return time.UnixMilli(s.ms.Load()) }

type offline struct{}

func (offline) RoundTrip(*http.Request) (*http.Response, error) { return nil, io.ErrUnexpectedEOF }

// open 建立站台。addr 是資料庫位址，空字串代表直接連線。
func open(t *testing.T, db *store.Store, addr string) *site {
	t.Helper()
	s := &site{db: db}
	s.ms.Store(1_798_000_000_123)
	c := db.Pool.Config().ConnConfig
	if addr == "" {
		addr = net.JoinHostPort(c.Host, fmt.Sprint(c.Port))
	}
	a, err := app.New(t.Context(), app.Options{
		Env: config.FromMap(map[string]string{
			"DATABASE_URL": fmt.Sprintf("postgres://%s:%s@%s/%s", c.User, c.Password, addr, c.Database),
			"JWT_SECRET":   "test-jwt-secret-not-for-production", "ALLOWED_ORIGINS": origin,
			"GO_ROUTES": "account,login", "POSTGRES_CONNECTION_TIMEOUT_MS": "500",
		}),
		Log: slog.New(slog.DiscardHandler), Now: s.now, HTTP: &http.Client{Transport: offline{}}, Legacy: http.NotFoundHandler(),
	})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = a.Close(context.Background()) })
	s.App = a
	if err := a.Check(t.Context()); err != nil {
		t.Fatal(err)
	}
	return s
}

func (s *site) signIn(t *testing.T, user string) (id, token string) {
	t.Helper()
	session, err := s.Deps.Auth.CreateSession(t.Context(), httptest.NewRequest("POST", "/", nil), user, 0)
	if err != nil {
		t.Fatal(err)
	}
	return session.ID, session.Token
}

func request(method, path, token, body string) *http.Request {
	r := httptest.NewRequest(method, path, strings.NewReader(body))
	if token != "" {
		r.Header.Set("Cookie", "authToken="+token)
	}
	r.Header.Set("Origin", origin)
	return r
}

func (s *site) do(method, path, token, body string) *httptest.ResponseRecorder {
	w := httptest.NewRecorder()
	s.Handler.ServeHTTP(w, request(method, path, token, body))
	return w
}

func want(t *testing.T, name string, w *httptest.ResponseRecorder, status int, body string) {
	t.Helper()
	if w.Code != status || w.Body.String() != body {
		t.Errorf("%s：得到 %d %s，應為 %d %s", name, w.Code, w.Body, status, body)
	}
}

func fail(message string) string { return `{"error":"` + message + `"}` }

func TestLoginRequired(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	s := open(t, db, "")
	_, token := s.signIn(t, "u1")
	for _, op := range []string{
		"PUT /api/account/display-name", "PUT /api/account/settings/display-name", "PUT /api/account/theme", "PUT /api/account/settings/theme",
		"POST /api/account/settings/language", "GET /api/account/sessions", "DELETE /api/account/sessions/x", "GET /api/auth/me",
	} {
		method, path, _ := strings.Cut(op, " ")
		want(t, op+" 沒有 Cookie", s.do(method, path, "", "{}"), 401, fail("請先登入"))
		w := s.do(method, path, "invalid", "{}")
		want(t, op+" 無效的 Cookie", w, 401, fail("登入已失效"))
		if got := w.Header().Get("Set-Cookie"); got != cleared {
			t.Errorf("%s 沒有清掉 Cookie：%q", op, got)
		}
		if method == "GET" {
			continue
		}
		r := request(method, path, token, "{}")
		r.Header.Set("Origin", "https://evil.example")
		w = httptest.NewRecorder()
		s.Handler.ServeHTTP(w, r)
		want(t, op+" 其他網站", w, 403, fail("請求來源不被允許（CSRF 防護）"))
	}
}

func TestDisplayName(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	testdb.User(t, db, "u2")
	s := open(t, db, "")
	_, token := s.signIn(t, "u1")
	const (
		short, long = "/api/account/display-name", "/api/account/settings/display-name"
		ok          = `{"ok":true}`
	)
	blank := fail("顯示名稱不可空白")
	quote := func(v string) string { return `{"displayName":"` + v + `"}` }
	saved := "u1"
	for _, c := range []struct {
		path, body string
		status     int
		reply      string
		name       string // 空字串代表不應改變
	}{
		{short, quote("  測試姓名\u3000"), 200, `{"success":true,"displayName":"測試姓名"}`, "測試姓名"},
		{short, quote(strings.Repeat("🌕", 25)), 200, `{"success":true,"displayName":"` + strings.Repeat("🌕", 25) + `"}`, strings.Repeat("🌕", 25)},
		{short, quote(strings.Repeat("🌕", 25) + "a"), 400, fail("顯示名稱最多 50 字"), ""}, // emoji 算兩個字
		{short, `{"displayName":123}`, 200, `{"success":true,"displayName":"123"}`, "123"},
		{short, `{"displayName":0}`, 400, blank, ""},
		{short, quote(" \t"), 400, blank, ""},
		{short, `[]`, 400, blank, ""},
		{short, `{bad`, 400, blank, ""},
		{long, quote(" " + strings.Repeat("字", 64) + " "), 200, ok, strings.Repeat("字", 64)},
		{long, quote(strings.Repeat("字", 65)), 400, fail("顯示名稱最多 64 字"), ""},
		{long, `{}`, 400, blank, ""},
		{long, "", 400, blank, ""},
	} {
		want(t, c.path+" "+c.body, s.do("PUT", c.path, token, c.body), c.status, c.reply)
		if c.name != "" {
			saved = c.name
		}
		if got := testdb.One[string](t, db, "SELECT display_name FROM users WHERE id = 'u1'"); got != saved {
			t.Errorf("%s %s 之後資料庫是 %q", c.path, c.body, got)
		}
	}
	if got := testdb.One[string](t, db, "SELECT display_name FROM users WHERE id = 'u2'"); got != "u2" {
		t.Errorf("改到別人的名稱：%q", got)
	}
}

func TestTheme(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	s := open(t, db, "")
	_, token := s.signIn(t, "u1")
	const invalid = `{"error":"themeMode 必須為 light / dark / system 之一","code":"ValidationError","field":"themeMode"}`
	for _, c := range []struct{ body, mode, strict string }{
		{`{"themeMode":" DARK "}`, "dark", ""}, {`{"themeMode":"light"}`, "light", ""}, {`{"themeMode":"system"}`, "system", ""},
		{`{"themeMode":""}`, "system", ""}, {`{}`, "system", ""}, {`{bad`, "system", ""}, {`null`, "system", ""},
		{`{"themeMode":"unknown"}`, "system", invalid}, {`{"themeMode":1}`, "system", invalid},
	} {
		testdb.Exec(t, db, "UPDATE users SET theme_mode = 'before'")
		mode := func() string { return testdb.One[string](t, db, "SELECT theme_mode FROM users") }
		if c.strict != "" {
			want(t, "新網址 "+c.body, s.do("PUT", "/api/account/settings/theme", token, c.body), 400, c.strict)
			if mode() != "before" {
				t.Errorf("%s 被拒絕卻改了資料：%s", c.body, mode())
			}
		} else {
			want(t, "新網址 "+c.body, s.do("PUT", "/api/account/settings/theme", token, c.body), 200, `{"ok":true,"themeMode":"`+c.mode+`"}`)
			if mode() != c.mode {
				t.Errorf("新網址 %s 存成 %s", c.body, mode())
			}
		}
		want(t, "舊網址 "+c.body, s.do("PUT", "/api/account/theme", token, c.body), 200, `{"success":true,"themeMode":"`+c.mode+`"}`)
		if mode() != c.mode {
			t.Errorf("舊網址 %s 存成 %s", c.body, mode())
		}
	}
}

func TestLanguage(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	s := open(t, db, "")
	_, token := s.signIn(t, "u1")
	const path = "/api/account/settings/language"
	// 沒有設定時 Node 只更新、不建立。
	want(t, "沒有設定", s.do("POST", path, token, `{"locale":"en"}`), 200, `{"ok":true,"locale":"zh-TW"}`)
	if n := testdb.One[int](t, db, "SELECT count(*) FROM user_settings"); n != 0 {
		t.Errorf("建立了 %d 筆設定", n)
	}
	testdb.Exec(t, db, "INSERT INTO user_settings (user_id, language, updated_at) VALUES ('u1', 'en', 5)")
	row := func() string {
		return testdb.One[string](t, db, "SELECT language || '|' || updated_at FROM user_settings")
	}
	want(t, "不支援", s.do("POST", path, token, `{"locale":0}`), 400, fail("不支援的語言"))
	want(t, "格式錯誤", s.do("POST", path, token, `{bad`), 400, fail("無效的請求內容"))
	if row() != "en|5" {
		t.Errorf("被拒絕卻改了資料：%s", row())
	}
	w := s.do("POST", path, token, `{"locale":"en"}`)
	want(t, "成功", w, 200, `{"ok":true,"locale":"zh-TW"}`)
	if got := w.Header().Get("Set-Cookie"); !strings.HasPrefix(got, "locale=zh-TW; Path=/;") {
		t.Errorf("Cookie 是 %q", got)
	}
	if row() != "zh-TW|1798000000123" {
		t.Errorf("存成 %s", row())
	}
}

func TestPasswordGone(t *testing.T) {
	s := open(t, testdb.New(t), "")
	const gone = `{"error":"目前僅支援透過 Google、Apple 或 Passkey 登入／註冊","code":"password_auth_disabled"}`
	for _, path := range []string{"/api/account/password", "/api/account/settings/password"} {
		want(t, path+" 沒有 Cookie", s.do("PUT", path, "", "{}"), 401, fail("請先登入"))
		want(t, path, s.do("PUT", path, "invalid", "[]"), 410, gone)
	}
}

func TestMe(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	testdb.Exec(t, db, `UPDATE users SET google_id = 'g', apple_id = 'a', is_admin = 1, admin_role = 'readonly', avatar_url = NULL, theme_mode = NULL, has_password = 1`)
	s := open(t, db, "")
	_, token := s.signIn(t, "u1")
	// apple_id 有值，appleLinked 仍是 false：Node 的查詢沒有取這個欄位。
	reply := func(currency string) string {
		return `{"user":{"id":"u1","email":"u1@example.test","displayName":"u1","isAdmin":true,"adminRole":"readonly","isSuperAdmin":false,` +
			`"themeMode":null,"hasPassword":false,"googleLinked":true,"appleLinked":false,"avatarUrl":"","defaultCurrency":"` + currency + `"}}`
	}
	want(t, "沒有設定", s.do("GET", "/api/auth/me", token, ""), 200, reply("TWD"))
	if n := testdb.One[int](t, db, "SELECT count(*) FROM user_settings WHERE user_id = 'u1' AND default_currency = 'TWD'"); n != 1 {
		t.Errorf("應順便建立一筆設定，現在有 %d 筆", n)
	}
	testdb.Exec(t, db, "UPDATE user_settings SET default_currency = 'JPY'")
	want(t, "已有設定", s.do("GET", "/api/auth/me", token, ""), 200, reply("JPY"))
}

// 這些寫入都是單獨一句 UPDATE，不先讀資料，所以不需要另外上鎖。同時送出時最後一筆為準。
func TestConcurrentUpdates(t *testing.T) {
	db := testdb.NewSize(t, testdb.Workers)
	testdb.User(t, db, "u1")
	s := open(t, db, "")
	_, token := s.signIn(t, "u1")
	testdb.Warm(t, db, testdb.Workers)
	responses := testdb.Contend(t, db, s.Handler, func(i int) *http.Request {
		return request("PUT", "/api/account/display-name", token, fmt.Sprintf(`{"displayName":"名稱 %d"}`, i))
	})
	if got := testdb.Statuses(responses); got[200] != testdb.Workers {
		t.Errorf("回應 %v", got)
	}
	if got := testdb.One[string](t, db, "SELECT display_name FROM users"); !strings.HasPrefix(got, "名稱 ") {
		t.Errorf("存成 %q", got)
	}
}
