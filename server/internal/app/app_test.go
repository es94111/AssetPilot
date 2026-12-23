package app

import (
	"bytes"
	"context"
	"encoding/base64"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/db"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const offline = `{"error":"資料庫目前無法連線，請稍後再試","code":"DATABASE_UNAVAILABLE"}`

func start(t *testing.T, addr string, s *store.Store, extra map[string]string) *App {
	t.Helper()
	c := s.Pool.Config().ConnConfig
	if addr == "" {
		addr = net.JoinHostPort(c.Host, fmt.Sprint(c.Port))
	}
	env := map[string]string{
		"DATABASE_URL": fmt.Sprintf("postgres://%s:%s@%s/%s", c.User, c.Password, addr, c.Database),
		"JWT_SECRET":   "test-jwt-secret-not-for-production", "NODE_ENV": "test", "GO_ROUTES": "accounts",
		"POSTGRES_CONNECTION_TIMEOUT_MS": "500",
	}
	for k, v := range extra {
		env[k] = v
	}
	a, err := New(t.Context(), Options{
		Env: config.FromMap(env), Log: slog.New(slog.DiscardHandler), Now: time.Now, HTTP: &http.Client{Timeout: time.Second},
		Legacy: http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { _, _ = io.WriteString(w, "next") }),
	})
	if err != nil {
		t.Fatal(err)
	}
	a.retry = 20 * time.Millisecond
	t.Cleanup(func() { _ = a.Close(context.Background()) })
	a.Router.API("accounts", "GET /api/accounts/app-test", a.Deps.Access.User(func(_ *http.Request, id auth.Identity) (*httpapi.Response, error) {
		return httpapi.JSON(200, map[string]string{"owner": id.OwnerID, "ledger": id.Ledger.ID})
	}))
	return a
}

func get(a *App, path, token string) *httptest.ResponseRecorder {
	r := httptest.NewRequest("GET", path, nil)
	if token != "" {
		r.Header.Set("Cookie", auth.CookieName+"="+token)
	}
	w := httptest.NewRecorder()
	a.Handler.ServeHTTP(w, r)
	return w
}

func signIn(t *testing.T, a *App, user string) string {
	t.Helper()
	s, err := a.Deps.Auth.CreateSession(t.Context(), httptest.NewRequest("POST", "/", nil), user, 0)
	if err != nil {
		t.Fatal(err)
	}
	return s.Token
}

func TestLoginThroughEveryLayer(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u1")
	a := start(t, "", s, nil)
	token := signIn(t, a, "u1")
	if w := get(a, "/api/accounts/app-test", token); w.Code != 503 || w.Body.String() != offline || w.Header().Get("Set-Cookie") != "" {
		t.Errorf("啟動檢查通過以前應回 503 且不登出：%d %s %v", w.Code, w.Body, w.Header())
	}
	if err := a.Check(t.Context()); err != nil {
		t.Fatal(err)
	}
	if w := get(a, "/api/accounts/app-test", token); w.Code != 200 || w.Body.String() != `{"ledger":"personal:u1","owner":"u1"}` {
		t.Errorf("%d %s", w.Code, w.Body)
	}
	if w := get(a, "/api/accounts/app-test", ""); w.Code != 401 || w.Body.String() != `{"error":"請先登入"}` {
		t.Errorf("%d %s", w.Code, w.Body)
	}
	if w := get(a, "/api/budgets", token); w.Body.String() != "next" {
		t.Errorf("沒有開啟的群組應轉給 Next.js，得到 %s", w.Body)
	}
}

// 資料庫斷線時回 503，不能清掉使用者的登入。恢復後不必重啟、也不必重新登入。
func TestOutageKeepsPeopleSignedIn(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u1")
	c := s.Pool.Config().ConnConfig
	relay := newRelay(t, net.JoinHostPort(c.Host, fmt.Sprint(c.Port)))
	a := start(t, relay.addr, s, nil)
	if err := a.Check(t.Context()); err != nil {
		t.Fatal(err)
	}
	token := signIn(t, a, "u1")
	if w := get(a, "/api/accounts/app-test", token); w.Code != 200 {
		t.Fatalf("斷線前 %d %s", w.Code, w.Body)
	}
	relay.set(false)
	for range 3 {
		if w := get(a, "/api/accounts/app-test", token); w.Code != 503 || w.Body.String() != offline || w.Header().Get("Set-Cookie") != "" {
			t.Fatalf("斷線中 %d %s Set-Cookie=%q", w.Code, w.Body, w.Header().Get("Set-Cookie"))
		}
	}
	relay.set(true)
	deadline := time.Now().Add(5 * time.Second)
	for {
		w := get(a, "/api/accounts/app-test", token)
		if w.Code == 200 {
			return
		}
		if w.Code != 503 || time.Now().After(deadline) {
			t.Fatalf("恢復後 %d %s", w.Code, w.Body)
		}
		time.Sleep(20 * time.Millisecond)
	}
}

// 查詢逾時和斷線一樣，不能把人登出。金鑰環的資料表也包含在內。
func TestQueryTimeoutKeepsPeopleSignedIn(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u1")
	a := start(t, "", s, map[string]string{
		"KEYRING_ENABLE":           "true",
		"KEYRING_ROOT_KEK":         base64.StdEncoding.EncodeToString(bytes.Repeat([]byte{7}, 32)),
		"API_TOKEN_ENCRYPTION_KEY": "test-api-key-not-for-production",
	})
	if err := a.Check(t.Context()); err != nil {
		t.Fatal(err)
	}
	// 啟動檢查完才縮短查詢期限。檢查要讀取整個資料庫結構，電腦忙的時候會超過這個期限。
	testdb.Exec(t, s, "ALTER DATABASE "+pgx.Identifier{s.Pool.Config().ConnConfig.Database}.Sanitize()+" SET statement_timeout = '1s'")
	a.Deps.Store.Pool.Reset()
	token := signIn(t, a, "u1")
	encode := base64.RawURLEncoding.EncodeToString
	odd := encode([]byte(`{"alg":"HS256","kid":"\u0000"}`)) + "." + encode([]byte(`{"userId":"u1"}`)) + ".AAAA"
	if w := get(a, "/api/accounts/app-test", odd); w.Code != 401 {
		t.Errorf("金鑰編號看不懂是憑證無效，不是伺服器錯誤，得到 %d %s", w.Code, w.Body)
	}
	for _, table := range []string{"users", "login_sessions", "keyring_control", "keyring_keys"} {
		tx, err := s.Pool.Begin(t.Context())
		if err != nil {
			t.Fatal(err)
		}
		if _, err := tx.Exec(t.Context(), "LOCK TABLE "+table+" IN ACCESS EXCLUSIVE MODE"); err != nil {
			t.Fatal(err)
		}
		w := get(a, "/api/accounts/app-test", token)
		_ = tx.Rollback(t.Context())
		if w.Code < 500 || w.Header().Get("Set-Cookie") != "" {
			t.Errorf("%s 逾時得到 %d %s Set-Cookie=%q", table, w.Code, w.Body, w.Header().Get("Set-Cookie"))
		}
	}
	if w := get(a, "/api/accounts/app-test", token); w.Code != 200 {
		t.Errorf("恢復後 %d %s", w.Code, w.Body)
	}
}

// 關機期限到了，就算還有查詢占著連線也要結束。
func TestCloseReturnsAtDeadline(t *testing.T) {
	a := start(t, "", testdb.New(t), nil)
	held, err := a.Deps.Store.Pool.Acquire(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer held.Release()
	ctx, cancel := context.WithTimeout(t.Context(), 200*time.Millisecond)
	defer cancel()
	begin := time.Now()
	if err := a.Close(ctx); err == nil || time.Since(begin) > 3*time.Second {
		t.Errorf("花了 %v，得到 %v", time.Since(begin), err)
	}
}

// 過渡期由 Node 建立資料表。Go 先啟動時要等，不能停止也不能放行。
func TestCheckWaitsForNodeToCreateTables(t *testing.T) {
	s := testdb.New(t)
	testdb.Exec(t, s, "DROP SCHEMA public CASCADE")
	testdb.Exec(t, s, "CREATE SCHEMA public")
	a := start(t, "", s, map[string]string{"LEGACY_URL": "http://127.0.0.1:1"})
	done := make(chan error, 1)
	go func() { done <- a.Check(t.Context()) }()
	select {
	case err := <-done:
		t.Fatalf("資料表還沒建立就結束檢查：%v", err)
	case <-time.After(200 * time.Millisecond):
	}
	if a.ready() == nil {
		t.Error("資料表還沒建立就放行")
	}
	conn, err := s.Pool.Acquire(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	_, err = conn.Conn().PgConn().Exec(t.Context(), db.Schema+db.Seed).ReadAll()
	// schema.sql 會改變連線設定，關掉這條連線，不要還給連線池。
	err = errors.Join(err, conn.Conn().Close(t.Context()))
	conn.Release()
	if err != nil {
		t.Fatal(err)
	}
	if err := <-done; err != nil || a.ready() != nil {
		t.Errorf("資料表建好後應通過：%v", err)
	}
}

// 沒有 Node 時，空的資料庫由 Go 建立。結構不符就停止並說明怎麼辦，不改資料庫。
func TestCheckOwnsTheSchemaWithoutNode(t *testing.T) {
	s := testdb.New(t)
	testdb.Exec(t, s, "DROP SCHEMA public CASCADE")
	testdb.Exec(t, s, "CREATE SCHEMA public")
	a := start(t, "", s, nil)
	if err := a.Check(t.Context()); err != nil || a.ready() != nil {
		t.Fatalf("空的資料庫應該建好就通過：%v", err)
	}
	testdb.User(t, s, "u1")
	if w := get(a, "/api/accounts/app-test", signIn(t, a, "u1")); w.Code != 200 {
		t.Errorf("建好後不能登入：%d %s", w.Code, w.Body)
	}

	testdb.Exec(t, s, "ALTER TABLE users DROP COLUMN timezone")
	a = start(t, "", s, nil)
	if err := a.Check(t.Context()); err == nil || !strings.Contains(err.Error(), "欄位 users.timezone") || !strings.Contains(err.Error(), "v6") {
		t.Errorf("結構不符應停止，得到 %v", err)
	}
}

// 首次設定憑證只在後面沒有 Node、也還沒有使用者時印出。
func TestAnnounceSetup(t *testing.T) {
	s := testdb.New(t)
	var out bytes.Buffer
	start(t, "", s, map[string]string{"LEGACY_URL": "http://127.0.0.1:1"}).AnnounceSetup(t.Context(), &out)
	if out.Len() > 0 {
		t.Error("過渡期由 Node 印出，Go 再建立一次會讓它失效")
	}
	a := start(t, "", s, nil)
	a.AnnounceSetup(t.Context(), &out)
	if !strings.Contains(out.String(), "[setup] token: ap-setup-") {
		t.Errorf("得到 %q", out.String())
	}
	testdb.User(t, s, "u1")
	out.Reset()
	a.AnnounceSetup(t.Context(), &out)
	if out.Len() > 0 {
		t.Errorf("已經有使用者仍印出 %q", out.String())
	}
}

func TestCheckStopsOnKeyringProblem(t *testing.T) {
	a := start(t, "", testdb.New(t), map[string]string{"KEYRING_ENABLE": "true"})
	if err := a.Check(t.Context()); err == nil || !strings.Contains(err.Error(), "KEYRING_ROOT_KEK") {
		t.Errorf("金鑰設定錯誤應停止啟動，得到 %v", err)
	}
	if a.ready() == nil {
		t.Error("檢查失敗仍放行")
	}
}

// 還原備份時暫停服務。換成結構不完整的資料庫就維持 503，補齊後自動恢復，不必重新啟動。
func TestPauseRechecksDatabase(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u1")
	a := start(t, "", s, nil)
	if err := a.Check(t.Context()); err != nil {
		t.Fatal(err)
	}
	token := signIn(t, a, "u1")
	want := func(what string, code int) {
		t.Helper()
		if w := get(a, "/api/accounts/app-test", token); w.Code != code || w.Header().Get("Set-Cookie") != "" {
			t.Errorf("%s應回 %d，得到 %d %s", what, code, w.Code, w.Body)
		}
	}
	resume := a.Deps.Pause()
	want("還原期間", 503)
	resume(t.Context())
	want("還原後結構相同，", 200)

	resume = a.Deps.Pause()
	testdb.Exec(t, s, "ALTER TABLE users RENAME COLUMN timezone TO old_timezone")
	resume(t.Context())
	want("結構不完整時", 503)
	testdb.Exec(t, s, "ALTER TABLE users RENAME COLUMN old_timezone TO timezone")
	for deadline := time.Now().Add(10 * time.Second); a.ready() != nil && time.Now().Before(deadline); {
		time.Sleep(20 * time.Millisecond)
	}
	want("補齊結構後", 200)
}

// relay 站在程式和資料庫中間，可以隨時切斷。
type relay struct {
	addr, target string

	mu    sync.Mutex
	up    bool
	conns []net.Conn
}

func newRelay(t *testing.T, target string) *relay {
	t.Helper()
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	r := &relay{addr: l.Addr().String(), target: target, up: true}
	t.Cleanup(func() { _ = l.Close(); r.set(false) })
	go func() {
		for {
			c, err := l.Accept()
			if err != nil {
				return
			}
			go r.serve(c)
		}
	}()
	return r
}

func (r *relay) serve(client net.Conn) {
	server, err := net.Dial("tcp", r.target)
	if err != nil {
		_ = client.Close()
		return
	}
	r.mu.Lock()
	r.conns = append(r.conns, client, server)
	up := r.up
	r.mu.Unlock()
	if !up {
		_, _ = client.Close(), server.Close()
		return
	}
	go func() { _, _ = io.Copy(server, client); _ = server.Close() }()
	_, _ = io.Copy(client, server)
	_ = client.Close()
}

func (r *relay) set(up bool) {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.up = up
	if !up {
		for _, c := range r.conns {
			_ = c.Close()
		}
		r.conns = nil
	}
}
