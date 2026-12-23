package appauth_test

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"log/slog"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/app"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const origin = "https://asset.example.com"

// fixed 是整秒的固定時間，登入 Cookie 的秒數才不會因執行快慢差一秒。
var fixed = time.Date(2026, 12, 23, 7, 0, 0, 0, time.UTC)

type offline struct{}

func (offline) RoundTrip(*http.Request) (*http.Response, error) { return nil, io.ErrUnexpectedEOF }

func open(t *testing.T, db *store.Store) *app.App {
	t.Helper()
	c := db.Pool.Config().ConnConfig
	a, err := app.New(t.Context(), app.Options{
		Env: config.FromMap(map[string]string{
			"DATABASE_URL": fmt.Sprintf("postgres://%s:%s@%s/%s", c.User, c.Password, net.JoinHostPort(c.Host, fmt.Sprint(c.Port)), c.Database),
			"JWT_SECRET":   "test-jwt-secret-not-for-production", "ALLOWED_ORIGINS": origin, "GO_ROUTES": "login",
		}),
		Log: slog.New(slog.DiscardHandler), Now: func() time.Time { return fixed }, HTTP: &http.Client{Transport: offline{}}, Legacy: http.NotFoundHandler(),
	})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = a.Close(context.Background()) })
	if err := a.Check(t.Context()); err != nil {
		t.Fatal(err)
	}
	return a
}

func send(h http.Handler, r *http.Request) *httptest.ResponseRecorder {
	w := httptest.NewRecorder()
	h.ServeHTTP(w, r)
	return w
}

func want(t *testing.T, name string, w *httptest.ResponseRecorder, status int, message string) {
	t.Helper()
	if w.Code != status || w.Body.String() != `{"error":"`+message+`"}` || w.Header().Get("Set-Cookie") != "" {
		t.Errorf("%s：得到 %d %s %q，應為 %d %s", name, w.Code, w.Body, w.Header().Get("Set-Cookie"), status, message)
	}
}

// issue 用已登入的網頁發出票券。
func issue(t *testing.T, a *app.App, user, device string) string {
	t.Helper()
	session, err := a.Deps.Auth.CreateSession(t.Context(), httptest.NewRequest("POST", "/", nil), user, 0)
	if err != nil {
		t.Fatal(err)
	}
	r := httptest.NewRequest("POST", "/api/app/auth-ticket?deviceNonce="+device, nil)
	r.Header.Set("Cookie", "authToken="+session.Token)
	r.Header.Set("Origin", origin)
	w := send(a.Handler, r)
	var body map[string]string
	if err := json.Unmarshal(w.Body.Bytes(), &body); err != nil || w.Code != 200 || len(body) != 1 || len(body["ticket"]) != 43 {
		t.Fatalf("%d %s", w.Code, w.Body)
	}
	return body["ticket"]
}

// exchange 是 App 送出的兌換請求：沒有 Cookie 也沒有 Origin。
func exchange(body string) *http.Request {
	r := httptest.NewRequest("POST", "/api/app/auth-ticket/exchange", strings.NewReader(body))
	r.Header.Set("Content-Type", "application/json; charset=utf-8")
	r.Header.Set("X-Assetpilot-Device-Id", "test-device-0001")
	r.Header.Set("Cf-Ipcountry", "TW")
	return r
}

func use(ticket, device string) string {
	return fmt.Sprintf(`{"ticket":%q,"deviceNonce":%q}`, ticket, device)
}

const invalid = "App 登入憑證已過期或無效"

func TestCreateTicket(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	a := open(t, db)
	want(t, "沒有登入", send(a.Handler, httptest.NewRequest("POST", "/api/app/auth-ticket?deviceNonce=d", nil)), 401, "請先登入")
	session, err := a.Deps.Auth.CreateSession(t.Context(), httptest.NewRequest("POST", "/", nil), "u1", 0)
	if err != nil {
		t.Fatal(err)
	}
	for _, query := range []string{"", "?deviceNonce="} {
		r := httptest.NewRequest("POST", "/api/app/auth-ticket"+query, nil)
		r.Header.Set("Cookie", "authToken="+session.Token)
		r.Header.Set("Origin", origin)
		want(t, "沒有裝置代碼 "+query, send(a.Handler, r), 400, "缺少 deviceNonce，無法建立 App 登入憑證")
	}
}

func TestExchange(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	testdb.Exec(t, db, "UPDATE users SET apple_id = 'a', token_version = 0")
	a := open(t, db)
	ticket := issue(t, a, "u1", "device-1")

	// 被擋下的請求不能消耗票券，所以最後仍能兌換成功。
	r := exchange(use(ticket, "device-1"))
	r.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	want(t, "表單", send(a.Handler, r), 415, "不支援的請求格式")
	for _, bad := range []string{"https://evil.example", "null", origin + ".evil.example"} {
		r = exchange(use(ticket, "device-1"))
		r.Header.Set("Origin", bad)
		want(t, "來源 "+bad, send(a.Handler, r), 403, "不被信任的請求來源")
	}
	r = exchange(use(ticket, "device-1"))
	r.Header["Origin"] = []string{origin, "https://evil.example"}
	want(t, "兩個來源", send(a.Handler, r), 403, "不被信任的請求來源")
	for _, body := range []string{"", "{}", "null", `{"ticket":1,"deviceNonce":1}`, use("unknown", "device-1")} {
		want(t, "內容 "+body, send(a.Handler, exchange(body)), 401, invalid)
	}

	w := send(a.Handler, exchange(use(ticket, "device-1")))
	var reply struct {
		User         map[string]any `json:"user"`
		CurrentLogin map[string]any `json:"currentLogin"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &reply); err != nil || w.Code != 200 {
		t.Fatalf("%d %s", w.Code, w.Body)
	}
	if reply.User["id"] != "u1" || reply.User["appleLinked"] != true || reply.CurrentLogin["loginMethod"] != "passkey" || reply.CurrentLogin["isAdminLogin"] != false {
		t.Errorf("回應是 %s", w.Body)
	}
	cookie, err := http.ParseSetCookie(w.Header().Get("Set-Cookie"))
	if err != nil || cookie.Name != "authToken" || !cookie.HttpOnly || !cookie.Secure || cookie.SameSite != http.SameSiteStrictMode || cookie.MaxAge != 90*86400 {
		t.Errorf("登入 Cookie 是 %+v %v", cookie, err)
	}
	me := httptest.NewRequest("GET", "/api/auth/me", nil)
	me.Header.Set("Cookie", "authToken="+cookie.Value)
	if w := send(a.Handler, me); w.Code != 200 {
		t.Errorf("兌換到的登入不能用：%d %s", w.Code, w.Body)
	}
	row := testdb.One[string](t, db, `SELECT concat_ws('|', (SELECT count(*) FROM login_sessions WHERE device_id = 'test-device-0001'),
		(SELECT string_agg(user_id || ' ' || login_method, ',') FROM login_audit_logs),
		(SELECT string_agg(user_id || ' ' || login_method || ' ' || is_success, ',') FROM login_attempt_logs))`)
	if row != "1|u1 passkey|u1 passkey 1" {
		t.Errorf("登入紀錄是 %s", row)
	}
	want(t, "第二次兌換", send(a.Handler, exchange(use(ticket, "device-1"))), 401, invalid)

	// 網頁代為兌換時會帶 Origin，在信任清單內就可以。
	r = exchange(use(issue(t, a, "u1", "d2"), "d2"))
	r.Header.Set("Origin", origin)
	if w := send(a.Handler, r); w.Code != 200 {
		t.Errorf("信任的來源得到 %d %s", w.Code, w.Body)
	}
}

// 發出票券的登入失效之後，票券也不能再換到新的登入。
func TestTicketFollowsLogin(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	a := open(t, db)
	for name, revoke := range map[string]func() error{
		"登出所有裝置": func() error { return a.Deps.Auth.RevokeAllSessions(t.Context(), db.Pool, "u1") },
		"改變登入版本": func() error {
			testdb.Exec(t, db, "UPDATE users SET token_version = token_version + 1")
			return nil
		},
	} {
		testdb.Exec(t, db, "UPDATE users SET token_version = 0")
		ticket := issue(t, a, "u1", "d")
		if err := revoke(); err != nil {
			t.Fatal(err)
		}
		want(t, name, send(a.Handler, exchange(use(ticket, "d"))), 401, invalid)
	}
}

func TestExchangeAccountState(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	a := open(t, db)
	for _, c := range []struct {
		change, message string
		status          int
	}{
		{"UPDATE users SET is_active = 0", "帳號已停用，請聯繫管理員", 403},
		{"UPDATE users SET is_active = NULL", "帳號已停用，請聯繫管理員", 403},
		{"DELETE FROM users", "使用者不存在", 401},
	} {
		testdb.Exec(t, db, "UPDATE users SET is_active = 1")
		ticket := issue(t, a, "u1", "d")
		testdb.Exec(t, db, c.change)
		want(t, c.change, send(a.Handler, exchange(use(ticket, "d"))), c.status, c.message)
	}
	if n := testdb.One[int](t, db, "SELECT count(*) FROM login_audit_logs"); n != 0 {
		t.Errorf("沒有成功登入卻留下 %d 筆紀錄", n)
	}
}

// CON-07 的完整請求：20 個請求拿同一張票券，只有一個得到登入。
func TestConcurrentExchange(t *testing.T) {
	db := testdb.NewSize(t, testdb.Workers)
	testdb.User(t, db, "u1")
	a := open(t, db)
	ticket := issue(t, a, "u1", "d")
	testdb.Warm(t, db, testdb.Workers)
	responses := testdb.Contend(t, db, a.Handler, func(int) *http.Request { return exchange(use(ticket, "d")) })
	if got := testdb.Statuses(responses); got[200] != 1 || got[401] != testdb.Workers-1 {
		t.Errorf("回應 %v", got)
	}
	if n := testdb.One[int](t, db, "SELECT count(*) FROM login_sessions WHERE device_id <> ''"); n != 1 {
		t.Errorf("建立了 %d 個登入", n)
	}
}

func TestNonceEndpoint(t *testing.T) {
	a := open(t, testdb.New(t))
	r := httptest.NewRequest("GET", "/api/app/integrity/nonce", nil)
	want(t, "沒有 Cookie", send(a.Handler, r.Clone(t.Context())), 401, "請先登入")
	r.Header.Set("Cookie", "authToken=anything") // 只檢查有沒有 Cookie，與 Node 相同
	w := send(a.Handler, r)
	var body map[string]string
	if err := json.Unmarshal(w.Body.Bytes(), &body); err != nil || w.Code != 200 || len(body["nonce"]) != 32 || w.Header().Get("Cache-Control") != "no-store" {
		t.Errorf("%d %s %v", w.Code, w.Body, w.Header())
	}
}
