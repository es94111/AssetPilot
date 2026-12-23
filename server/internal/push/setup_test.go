package push

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"net/netip"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tasks"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// always 代替登入檢查，給直接呼叫內部函式的測試使用。
func always(context.Context, pgx.Tx) error { return nil }

// 測試專用的固定金鑰，由 config.NewVAPIDKeys 產生。
var testKeys = func() vapid {
	public, private, err := config.NewVAPIDKeys()
	if err != nil {
		panic(err)
	}
	return vapid{public, private}
}()

// service 是推播服務的替身，記下收到的請求，不會真的連線。
type service struct {
	mu     sync.Mutex
	sent   []message
	answer func(message) (int, error) // 沒有設定時回 201
}

type message struct {
	url, authorization string
	header             http.Header
	body               []byte
}

func (s *service) RoundTrip(r *http.Request) (*http.Response, error) {
	body, err := io.ReadAll(r.Body)
	if err != nil {
		return nil, err
	}
	m := message{r.URL.String(), r.Header.Get("Authorization"), r.Header, body}
	s.mu.Lock()
	s.sent = append(s.sent, m)
	answer := s.answer
	s.mu.Unlock()
	status := http.StatusCreated
	if answer != nil {
		if status, err = answer(m); err != nil {
			return nil, err
		}
	}
	return &http.Response{StatusCode: status, Header: http.Header{}, Body: io.NopCloser(strings.NewReader("ok")), Request: r}, nil
}

func (s *service) reply(status int, err error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.answer = func(message) (int, error) { return status, err }
}

func (s *service) count() int {
	s.mu.Lock()
	defer s.mu.Unlock()
	return len(s.sent)
}

var noon = time.Date(2026, 12, 22, 4, 0, 0, 0, time.UTC) // 台北 12 月 22 日中午

func deps(s *store.Store, env map[string]string) *core.Deps {
	values := map[string]string{
		publicKeyEnv: testKeys.public, privateKeyEnv: testKeys.private, "ASSETPILOT_GO_JOBS": config.JobPush, "ADMIN_EMAIL": "admin@example.test",
	}
	for name, value := range env {
		values[name] = value
	}
	log := slog.New(slog.DiscardHandler)
	return &core.Deps{
		Env: config.FromMap(values), Store: s, Log: log, Now: func() time.Time { return noon },
		Tasks: tasks.New(log), Access: &access.Guard{Auth: people{db: s}, Ledgers: people{}},
	}
}

// replica 建立一個獨立的執行個體，推播都送到替身 to。
func replica(s *store.Store, to http.RoundTripper, env map[string]string) *Service {
	return simulated(New(deps(s, env)), to)
}

func simulated(s *Service, to http.RoundTripper) *Service {
	s.resolve = func(context.Context, string, time.Duration) []netip.Addr {
		return []netip.Addr{netip.MustParseAddr("8.8.8.8")}
	}
	s.connect = func(netip.Addr) http.RoundTripper { return to }
	return s
}

func setup(t *testing.T) (*Service, *service, *store.Store) {
	t.Helper()
	s, to := testdb.New(t), &service{}
	testdb.User(t, s, "u1")
	return replica(s, to, nil), to, s
}

// people 是登入檢查的替身，Cookie 的值就是登入的人。登記推播會再確認一次登入，所以補上登入紀錄。
type people struct {
	access.Ledgers
	db *store.Store
}

func (p people) Authenticate(r *http.Request) (auth.Identity, error) {
	id := httpapi.CookieValue(r.Header, "authToken")
	if id == "" {
		return auth.Identity{}, httpapi.Reject(http.StatusUnauthorized, "請先登入")
	}
	_, err := p.db.Pool.Exec(r.Context(), `INSERT INTO login_sessions (id, user_id, token_hash, device_name, ip_address, login_at, revoked_at)
		SELECT 'session-' || id, id, '', '', '', 1, 0 FROM users WHERE id = $1 ON CONFLICT DO NOTHING`, id)
	return auth.Identity{OwnerID: id, ActorID: id, SessionID: "session-" + id}, err
}
func (people) CheckAdmin(*http.Request, auth.Identity, bool) error {
	return errors.New("推播沒有管理員端點")
}
func (people) IsDataPath(string) bool { return false }

const (
	validKey  = "BNcRdreALRFXTkOOUHK1EtK2wtaz5Ry4YfYCA_0QTpQtUbVlUls0VJXg7A8u-Ts1XbjhazAkj7I99e8QcYP7DkM" // web-push 說明文件的範例
	validAuth = "tBHItJI5svbpez7KI4CCXg"
	service1  = "https://fcm.googleapis.com/fcm/send/"
)

func device1(name string) subscription { return subscription{service1 + name, validKey, validAuth} }

func subscribe(t *testing.T, s *Service, user string, sub subscription) string {
	t.Helper()
	id, _, err := s.save(t.Context(), always, user, sub, "")
	if err != nil {
		t.Fatal(err)
	}
	return id
}

func send(t *testing.T, s *Service, user string, event Event) result {
	t.Helper()
	out, err := s.dispatch(t.Context(), testKeys, user, event)
	if err != nil {
		t.Fatal(err)
	}
	return out
}

func recorded(t *testing.T, s *store.Store, event Event) int {
	t.Helper()
	return testdb.One[int](t, s, "SELECT count(*) FROM web_push_send_log WHERE category = $1 AND event_key = $2", event.Category, event.Key)
}

// node 執行 testdata/push-node.mjs。關閉回傳的 stdin 之後程式才會結束。
func node(t *testing.T, s *store.Store, args ...string) (cmd *exec.Cmd, stderr *bytes.Buffer) {
	t.Helper()
	cmd = exec.CommandContext(t.Context(), "node", append([]string{"--experimental-transform-types", "--import", "./tests/setup/register.mjs",
		"server/testdata/push-node.mjs"}, args...)...)
	cmd.Dir = "../../.." // Node 從目前目錄尋找 lib/pgSyncWorker.cjs
	cmd.Env = []string{
		"PATH=" + os.Getenv("PATH"), "NODE_ENV=test", "TZ=UTC", "DATABASE_URL=" + s.Pool.Config().ConnString(), "ENV_PATH=" + filepath.Join(t.TempDir(), ".env"),
		"JWT_SECRET=synthetic-only", "API_TOKEN_ENCRYPTION_KEY=synthetic-only", publicKeyEnv + "=" + testKeys.public, privateKeyEnv + "=" + testKeys.private,
	}
	stderr = &bytes.Buffer{}
	cmd.Stderr = stderr
	return cmd, stderr
}

func nodeResult[T any](t *testing.T, s *store.Store, args ...string) (out T) {
	t.Helper()
	cmd, stderr := node(t, s, args...)
	b, err := cmd.Output()
	if err != nil {
		t.Fatalf("Node 執行失敗：%v\n%s", err, stderr)
	}
	lines := strings.Split(strings.TrimSpace(string(b)), "\n")
	if err := json.Unmarshal([]byte(lines[len(lines)-1]), &out); err != nil {
		t.Fatal(err)
	}
	return out
}

func b64(b []byte) string { return base64.StdEncoding.EncodeToString(b) }

func cancelled(t *testing.T) context.Context {
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	return ctx
}
