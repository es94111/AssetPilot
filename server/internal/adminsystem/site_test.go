package adminsystem_test

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"log/slog"
	"maps"
	"net"
	"net/http"
	"net/http/httptest"
	"path/filepath"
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
	origin = "https://asset.example.com"
	start  = 1_798_000_000_000
)

// site 是和正式環境相同的組裝。mail 收到寄信服務的請求，沒有設定時任何對外連線都會失敗。
type site struct {
	*app.App
	t      *testing.T
	db     *store.Store
	ssl    string
	log    *strings.Builder
	mail   func(*http.Request) (*http.Response, error)
	sent   atomic.Int64
	tokens map[string]string
}

func (s *site) RoundTrip(r *http.Request) (*http.Response, error) {
	s.sent.Add(1)
	if s.mail == nil {
		return nil, io.ErrUnexpectedEOF
	}
	return s.mail(r)
}

func reply(status int, body string) *http.Response {
	return &http.Response{StatusCode: status, Header: http.Header{"Content-Type": {"application/json"}}, Body: io.NopCloser(strings.NewReader(body))}
}

// open 建立站台，並準備超級管理員 root、唯讀管理員 reader 與一般使用者 user。
func open(t *testing.T, db *store.Store, extra map[string]string) *site {
	t.Helper()
	s := &site{t: t, db: db, ssl: filepath.Join(t.TempDir(), "ssl"), log: &strings.Builder{}, tokens: map[string]string{}}
	c := db.Pool.Config().ConnConfig
	env := map[string]string{
		"DATABASE_URL": fmt.Sprintf("postgres://%s:%s@%s/%s", c.User, c.Password, net.JoinHostPort(c.Host, fmt.Sprint(c.Port)), c.Database),
		"JWT_SECRET":   "test-jwt-secret-not-for-production", "ALLOWED_ORIGINS": origin, "GO_ROUTES": "admin",
		"SSL_PATH": s.ssl, "TZ": "Asia/Taipei", "DATABASE_POOL_MAX": fmt.Sprint(db.Pool.Config().MaxConns),
	}
	maps.Copy(env, extra)
	a, err := app.New(t.Context(), app.Options{
		Env: config.FromMap(env), Log: slog.New(slog.NewTextHandler(s.log, nil)), Now: func() time.Time { return time.UnixMilli(start) },
		HTTP: &http.Client{Transport: s}, Legacy: http.NotFoundHandler(),
	})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = a.Close(context.Background()) })
	s.App = a
	if err := a.Check(t.Context()); err != nil {
		t.Fatal(err)
	}
	for _, u := range []struct {
		id    string
		admin int
		role  string
	}{{"root", 1, "super"}, {"reader", 1, "readonly"}, {"user", 0, ""}} {
		testdb.User(t, db, u.id)
		testdb.Exec(t, db, "UPDATE users SET is_admin = $2, admin_role = $3 WHERE id = $1", u.id, u.admin, u.role)
		session, err := a.Deps.Auth.CreateSession(t.Context(), httptest.NewRequest("POST", "/", nil), u.id, 0)
		if err != nil {
			t.Fatal(err)
		}
		s.tokens[u.id] = session.Token
	}
	return s
}

func (s *site) request(user, method, path, body string) *http.Request {
	r := httptest.NewRequest(method, path, strings.NewReader(body))
	if user != "" {
		r.Header.Set("Cookie", "authToken="+s.tokens[user])
	}
	r.Header.Set("Origin", origin)
	r.Header.Set("X-Forwarded-For", "203.0.113.9")
	return r
}

func (s *site) do(user, method, path, body string) *httptest.ResponseRecorder {
	w := httptest.NewRecorder()
	s.Handler.ServeHTTP(w, s.request(user, method, path, body))
	return w
}

// want 核對狀態碼與整份 JSON，欄位順序不影響結果。
func (s *site) want(user, method, path, body string, status int, expected string) {
	s.t.Helper()
	w := s.do(user, method, path, body)
	if w.Code != status || canonical(w.Body.String()) != canonical(expected) {
		s.t.Errorf("%s %s %.80s\n得到 %d %s\n應為 %d %s", method, path, body, w.Code, w.Body, status, expected)
	}
}

func canonical(text string) string {
	var v any
	if json.Unmarshal([]byte(text), &v) != nil {
		return "不是 JSON：" + text
	}
	b, _ := json.Marshal(v)
	return string(b)
}

func fail(message string) string {
	b, _ := json.Marshal(map[string]string{"error": message})
	return string(b)
}

// audits 取出並清空操作稽核。
func (s *site) audits() string {
	s.t.Helper()
	return testdb.One[string](s.t, s.db, `WITH gone AS (DELETE FROM data_operation_audit_log RETURNING *)
		SELECT COALESCE(string_agg(user_id || ' ' || action || ' ' || metadata, E'\n' ORDER BY "timestamp", id), '') FROM gone`)
}

// 每個操作都要登入、要是管理員，寫入時唯讀管理員也不行。
func TestAdminOnly(t *testing.T) {
	s := open(t, testdb.New(t), nil)
	for _, op := range []string{
		"GET /api/admin/system-settings", "PUT /api/admin/system-settings", "GET /api/admin/email-providers", "POST /api/admin/test-email",
		"GET /api/admin/certs", "POST /api/admin/certs/origin", "DELETE /api/admin/certs/origin", "POST /api/admin/certs/origin/ca", "DELETE /api/admin/certs/origin/ca",
		"GET /api/admin/server-time", "PUT /api/admin/server-time", "POST /api/admin/server-time/ntp-sync",
		"GET /api/admin/report-schedule", "PUT /api/admin/report-schedule", "POST /api/admin/report-schedule/run-now",
		"GET /api/admin/report-schedules", "POST /api/admin/report-schedules", "PUT /api/admin/report-schedules/x",
		"DELETE /api/admin/report-schedules/x", "POST /api/admin/report-schedules/x/run-now",
	} {
		method, path, _ := strings.Cut(op, " ")
		if w := s.do("", method, path, "{}"); w.Code != 401 {
			t.Errorf("%s 沒有登入得到 %d %s", op, w.Code, w.Body)
		}
		if w := s.do("user", method, path, "{}"); w.Code != 403 {
			t.Errorf("%s 一般使用者得到 %d %s", op, w.Code, w.Body)
		}
		if w := s.do("reader", method, path, "{}"); (w.Code == 403) != (method != "GET") {
			t.Errorf("%s 唯讀管理員得到 %d %s", op, w.Code, w.Body)
		}
	}
	if got := s.audits(); got != "" {
		t.Errorf("被拒絕的請求不應留下操作稽核：%s", got)
	}
}
