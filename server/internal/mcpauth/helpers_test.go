package mcpauth

import (
	"bytes"
	"encoding/json"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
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
	"github.com/es94111/AssetPilot/server/internal/noderef"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const (
	appURL   = "https://asset.example"
	resource = appURL + "/api/mcp"
	callback = "https://client.example/callback"
	// RFC 7636 附錄 B 的範例
	verifier  = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
	challenge = "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"
)

// people 是登入檢查的替身：Cookie 的值就是身分。
//
// 發出憑證的端點會在寫入前再確認一次登入，所以第一次使用時補上登入紀錄。
type people struct {
	access.Ledgers
	db *store.Store
}

func (p people) Authenticate(r *http.Request) (auth.Identity, error) {
	id := httpapi.CookieValue(r.Header, "authToken")
	if id == "" {
		return auth.Identity{}, httpapi.Reject(401, "請先登入")
	}
	_, err := p.db.Pool.Exec(r.Context(), `INSERT INTO login_sessions (id, user_id, token_hash, device_name, ip_address, login_at, revoked_at)
		VALUES ('session-' || $1::text, $1, '', '', '', 1, 0) ON CONFLICT DO NOTHING`, id)
	return auth.Identity{OwnerID: id, ActorID: id, SessionID: "session-" + id}, err
}
func (people) CheckAdmin(*http.Request, auth.Identity, bool) error { return nil }
func (people) IsDataPath(string) bool                              { return false }

type site struct {
	*Service
	http.Handler
	db    *store.Store
	log   *bytes.Buffer
	clock atomic.Int64 // 毫秒，固定不動，用 forward 往前撥
}

// start 是測試的時間。和 Node 共用資料庫的測試要改用現在的時間，因為 Node 看的是系統時鐘。
var start = time.Date(2026, 12, 23, 6, 7, 18, 0, time.UTC)

func (s *site) forward(d time.Duration) { s.clock.Add(d.Milliseconds()) }

func newSite(t testing.TB, db *store.Store) *site {
	t.Helper()
	s := &site{db: db, log: &bytes.Buffer{}}
	s.clock.Store(start.UnixMilli())
	d := &core.Deps{
		Env: config.FromMap(map[string]string{"APP_URL": appURL, "NODE_ENV": "production"}), Store: db, Log: slog.New(slog.NewTextHandler(s.log, nil)),
		Now:    func() time.Time { return time.UnixMilli(s.clock.Load()) },
		Access: &access.Guard{Auth: people{db: db}, Ledgers: people{}},
	}
	d.Audit = audit.New(audit.Options{Store: db, Env: d.Env, Log: d.Log, Now: d.Now})
	s.Service = From(d)
	rt := httpapi.NewRouter("oauth,integrations", http.NotFoundHandler())
	rt.Log = d.Log
	RegisterOAuth(rt, d)
	RegisterUser(rt, d)
	s.Handler = rt
	return s
}

func newRequest(method, path, user string, body any) *http.Request {
	var reader io.Reader
	kind := ""
	switch b := body.(type) {
	case nil:
	case url.Values:
		reader, kind = strings.NewReader(b.Encode()), "application/x-www-form-urlencoded"
	case string:
		reader, kind = strings.NewReader(b), "application/json"
	default:
		raw, err := json.Marshal(b)
		if err != nil {
			panic(err)
		}
		reader, kind = bytes.NewReader(raw), "application/json"
	}
	r := httptest.NewRequest(method, path, reader)
	if kind != "" {
		r.Header.Set("Content-Type", kind)
	}
	if user != "" {
		r.Header.Set("Cookie", "authToken="+user)
	}
	return r
}

type object = map[string]any

func (s *site) send(t testing.TB, r *http.Request) (int, object, *httptest.ResponseRecorder) {
	t.Helper()
	w := httptest.NewRecorder()
	s.ServeHTTP(w, r)
	return w.Code, decode(t, w), w
}

func decode(t testing.TB, w *httptest.ResponseRecorder) object {
	t.Helper()
	var body object
	if strings.HasPrefix(w.Header().Get("Content-Type"), "application/json") {
		if err := json.Unmarshal(w.Body.Bytes(), &body); err != nil {
			t.Fatal(err)
		}
	}
	return body
}

// newClient 註冊一個不需要密鑰的 AI 工具，回傳 client_id。
func (s *site) newClient(t testing.TB, change object) object {
	t.Helper()
	metadata := object{"redirect_uris": []string{callback}, "client_name": "測試工具"}
	for k, v := range change {
		metadata[k] = v
	}
	code, body, w := s.send(t, newRequest("POST", "/api/oauth/register", "", metadata))
	if code != 201 {
		t.Fatalf("註冊失敗 %d %s", code, w.Body)
	}
	return body
}

func consent(clientID any) url.Values {
	return url.Values{
		"client_id": {clientID.(string)}, "response_type": {"code"}, "redirect_uri": {callback}, "code_challenge": {challenge},
		"code_challenge_method": {"S256"}, "scope": {"mcp:read"}, "resource": {resource}, "state": {"狀態 + 1"}, "decision": {"allow"},
	}
}

// returned 從授權結果的頁面取出要導回 AI 工具的網址。
func returned(t testing.TB, w *httptest.ResponseRecorder) *url.URL {
	t.Helper()
	_, rest, found := strings.Cut(w.Body.String(), `<a href="`)
	link, _, _ := strings.Cut(rest, `"`)
	u, err := url.Parse(strings.ReplaceAll(link, "&amp;", "&"))
	if !found || err != nil || w.Code != 200 {
		t.Fatalf("沒有返回網址：%d %s", w.Code, w.Body)
	}
	return u
}

// newCode 讓使用者按下允許，回傳授權碼。
func (s *site) newCode(t testing.TB, user string, clientID any) string {
	t.Helper()
	_, _, w := s.send(t, newRequest("POST", "/api/oauth/authorize", user, consent(clientID)))
	code := returned(t, w).Query().Get("code")
	if !isOpaque(code, codePrefix) {
		t.Fatalf("沒有授權碼：%s", w.Body)
	}
	return code
}

func codeGrantForm(clientID any, code string) url.Values {
	return url.Values{"grant_type": {"authorization_code"}, "client_id": {clientID.(string)}, "code": {code}, "code_verifier": {verifier},
		"redirect_uri": {callback}, "resource": {resource}}
}

func refreshForm(clientID, token any) url.Values {
	return url.Values{"grant_type": {"refresh_token"}, "client_id": {clientID.(string)}, "refresh_token": {token.(string)}, "resource": {resource}}
}

func (s *site) newTokens(t testing.TB, user string, clientID any) object {
	t.Helper()
	code, body, w := s.send(t, newRequest("POST", "/api/oauth/token", "", codeGrantForm(clientID, s.newCode(t, user, clientID))))
	if code != 200 {
		t.Fatalf("兌換失敗 %d %s", code, w.Body)
	}
	return body
}

// works 回答 OAuth 權杖是否還能使用。
func (s *site) works(t testing.TB, token any) *Credential {
	t.Helper()
	c, err := s.VerifyOAuthAccessToken(t.Context(), token.(string), resource)
	if err != nil {
		t.Fatal(err)
	}
	return c
}

// runNode 讓現行 Node 程式在同一個資料庫依序執行工作，回傳每一項的結果。
func runNode(t *testing.T, db *store.Store, steps ...object) []json.RawMessage {
	t.Helper()
	payload, err := json.Marshal(steps)
	if err != nil {
		t.Fatal(err)
	}
	dir := t.TempDir()
	result := filepath.Join(dir, "out.json")
	cmd := noderef.Command(t, t.Context(), "mcpauth-reference.mjs", result)
	cmd.Stdin = bytes.NewReader(payload)
	cmd.Env = []string{"PATH=" + os.Getenv("PATH"), "TZ=UTC", "NODE_ENV=production", "APP_URL=" + appURL, "ENV_PATH=" + filepath.Join(dir, ".env"),
		"DATABASE_URL=" + db.Pool.Config().ConnString(), "JWT_SECRET=synthetic-only", "API_TOKEN_ENCRYPTION_KEY=" + strings.Repeat("0", 64)}
	if output, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("Node 執行失敗：%v\n%s", err, output)
	}
	b, err := os.ReadFile(result)
	var out []json.RawMessage
	if err != nil || json.Unmarshal(b, &out) != nil || len(out) != len(steps) {
		t.Fatalf("Node 的結果讀不出來：%v", err)
	}
	return out
}

func read[T any](t *testing.T, raw json.RawMessage) T {
	t.Helper()
	var v T
	if err := json.Unmarshal(raw, &v); err != nil {
		t.Fatalf("%v：%s", err, raw)
	}
	return v
}

func newUsers(t testing.TB, db *store.Store, names ...string) {
	t.Helper()
	for _, name := range names {
		testdb.User(t, db, name)
	}
}
