package statsreport_test

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"log/slog"
	"maps"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/app"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/statsreport"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const (
	origin = "https://asset.example.com"
	start  = 1_798_000_000_000 // 2026-12-23T04:26:40Z，台北時間星期三 12:26
	mine   = "/api/user/report-schedules"
	admins = "/api/admin/report-schedules"
	batch  = "/api/admin/report-schedule"
)

type letter struct {
	To      []string `json:"to"`
	Subject string   `json:"subject"`
	HTML    string   `json:"html"`
	Text    string   `json:"text"`

	Attachments []struct {
		ContentID string `json:"content_id"`
	} `json:"attachments"`
}

// site 是一個和正式環境相同組裝的伺服器程序。同一個資料庫可以開好幾個。
type site struct {
	*app.App
	t      *testing.T
	db     *store.Store
	ms     atomic.Int64
	logs   syncBuffer
	tokens map[string]string

	mu      sync.Mutex
	letters []letter
	// mail 決定寄信服務的回應，nil 代表成功。
	mail func(*http.Request) (*http.Response, error)
}

type syncBuffer struct {
	mu sync.Mutex
	b  bytes.Buffer
}

func (b *syncBuffer) Write(p []byte) (int, error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.b.Write(p)
}

func (b *syncBuffer) String() string {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.b.String()
}

func (s *site) RoundTrip(r *http.Request) (*http.Response, error) {
	b, err := io.ReadAll(r.Body)
	var l letter
	if err != nil || json.Unmarshal(b, &l) != nil {
		return nil, io.ErrUnexpectedEOF
	}
	s.mu.Lock()
	s.letters = append(s.letters, l)
	s.mu.Unlock()
	if s.mail != nil {
		return s.mail(r)
	}
	return reply(200, `{"id":"m1"}`), nil
}

// sent 取出並清空已經寄出的信。
func (s *site) sent() []letter {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := s.letters
	s.letters = nil
	return out
}

func reply(status int, body string) *http.Response {
	return &http.Response{StatusCode: status, Header: http.Header{"Content-Type": {"application/json"}}, Body: io.NopCloser(strings.NewReader(body))}
}

// users 準備管理員 root 與一般使用者 u1、u2。每個資料庫只呼叫一次。
func users(t *testing.T, db *store.Store) {
	t.Helper()
	for _, id := range []string{"root", "u1", "u2"} {
		testdb.User(t, db, id)
	}
	testdb.Exec(t, db, "UPDATE users SET is_admin = 1, admin_role = 'super' WHERE id = 'root'")
}

func open(t *testing.T, db *store.Store, extra map[string]string) *site {
	t.Helper()
	s := &site{t: t, db: db, tokens: map[string]string{}}
	s.ms.Store(start)
	c := db.Pool.Config().ConnConfig
	env := map[string]string{
		"DATABASE_URL": fmt.Sprintf("postgres://%s:%s@%s/%s", c.User, c.Password, net.JoinHostPort(c.Host, fmt.Sprint(c.Port)), c.Database),
		"JWT_SECRET":   "test-jwt-secret-not-for-production", "ALLOWED_ORIGINS": origin, "GO_ROUTES": "admin",
		"EMAIL_PROVIDER_PRIMARY": "resend", "RESEND_API_KEY": "test-key", "RESEND_FROM_EMAIL": "reports@example.test",
		"DATABASE_POOL_MAX": fmt.Sprint(db.Pool.Config().MaxConns),
	}
	maps.Copy(env, extra)
	a, err := app.New(t.Context(), app.Options{
		Env: config.FromMap(env), Log: slog.New(slog.NewTextHandler(&s.logs, nil)), Now: func() time.Time { return time.UnixMilli(s.ms.Load()) },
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
	for _, id := range []string{"root", "u1", "u2"} {
		session, err := a.Deps.Auth.CreateSession(t.Context(), httptest.NewRequest("POST", "/", nil), id, 0)
		if err != nil {
			t.Fatal(err)
		}
		s.tokens[id] = session.Token
		if _, err := a.Deps.Ledger.EnsurePersonal(t.Context(), id); err != nil { // 正式環境在登入後的第一個請求建立
			t.Fatal(err)
		}
	}
	return s
}

func (s *site) service() *statsreport.Service { return statsreport.From(s.Deps) }

func (s *site) request(user, method, path, body string) *http.Request {
	r := httptest.NewRequest(method, path, strings.NewReader(body))
	r.Header.Set("Cookie", "authToken="+s.tokens[user])
	r.Header.Set("Origin", origin)
	return r
}

func (s *site) do(user, method, path, body string) *httptest.ResponseRecorder {
	w := httptest.NewRecorder()
	s.Handler.ServeHTTP(w, s.request(user, method, path, body))
	return w
}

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

// schedule 直接新增一個已啟用的排程，每天 9:00。
func schedule(t *testing.T, db *store.Store, id, user, freq string) {
	t.Helper()
	testdb.Exec(t, db, `INSERT INTO report_schedules (id, user_id, freq, hour, minute, weekday, day_of_month, notify_email, notify_line, enabled, last_run, last_summary, created_at, updated_at, ledger_id)
		VALUES ($1, $2, $3, 9, 0, 3, 23, 1, 0, 1, 0, '', 1, 1, '')`, id, user, freq)
}

// row 讀取排程的一個欄位，轉成文字。
func row(t *testing.T, db *store.Store, id, column string) string {
	t.Helper()
	return testdb.One[string](t, db, "SELECT "+column+"::text FROM report_schedules WHERE id = $1", id)
}

// gated 同時送出 Workers 個請求，等每一個都已完成或卡在鎖上，才放行 table 的寫入。
// 每個請求都已經讀完、還沒寫入，所以不上鎖的對照組一定會出錯。
func gated(t *testing.T, db *store.Store, table string, work func(i int)) {
	t.Helper()
	gate, err := db.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = gate.Rollback(context.WithoutCancel(t.Context())) }()
	if _, err := gate.Exec(t.Context(), "LOCK TABLE "+table+" IN SHARE MODE"); err != nil {
		t.Fatal(err)
	}
	var done atomic.Int64
	finished := make(chan struct{})
	go func() {
		defer close(finished)
		testdb.Together(testdb.Workers, func(i int) {
			defer done.Add(1)
			work(i)
		})
	}()
	ready := false
	for range 2000 {
		waiting := testdb.One[int](t, db, "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'")
		if ready = int(done.Load())+waiting >= testdb.Workers; ready {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	if err := gate.Commit(t.Context()); err != nil {
		t.Fatal(err)
	}
	<-finished
	if !ready {
		t.Error("不是每個請求都走到寫入前")
	}
}
