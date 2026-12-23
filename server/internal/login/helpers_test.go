package login

import (
	"bytes"
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/x509"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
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
	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/appauth"
	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/mcpauth"
	"github.com/es94111/AssetPilot/server/internal/push"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tasks"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/webhooks"
)

const (
	site      = "https://asset.example.com"
	otherSite = "https://evil.example"
)

var begin = time.Date(2026, 12, 23, 20, 7, 18, 123e6, time.UTC)

// fixture 是一套真的登入、帳本與稽核，只有時間和對外連線是假的。
type fixture struct {
	*Service
	db   *store.Store
	now  *atomic.Int64
	http http.Handler
	// turnstile 是真人驗證服務的回答，沒有設定時不可對外連線。
	turnstile atomic.Pointer[string]
}

type roundTrip func(*http.Request) (*http.Response, error)

func (f roundTrip) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

func setup(t *testing.T, db *store.Store, extra map[string]string) *fixture {
	t.Helper()
	if db == nil {
		db = testdb.New(t)
	}
	env := map[string]string{"JWT_SECRET": "login-tests-only-secret-not-real", "NODE_ENV": "production", "ALLOWED_ORIGINS": site, "GOOGLE_CLIENT_ID": "google-client",
		"API_TOKEN_ENCRYPTION_KEY": strings.Repeat("ab", 32)}
	maps.Copy(env, extra)
	f := &fixture{db: db, now: new(atomic.Int64)}
	f.now.Store(begin.UnixMilli())
	now := func() time.Time { return time.UnixMilli(f.now.Load()) }
	e, log := config.FromMap(env), slog.New(slog.DiscardHandler)
	client := &http.Client{Transport: roundTrip(func(r *http.Request) (*http.Response, error) {
		if r.URL.Host == "oauth2.googleapis.com" { // 連結 Google 時的憑證查證
			return &http.Response{StatusCode: 200, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(`{"aud":"google-client","sub":"g1","email_verified":"true"}`))}, nil
		}
		answer := f.turnstile.Load()
		if answer == nil || r.URL.Host != "challenges.cloudflare.com" {
			t.Errorf("不應對外連線：%s", r.URL.Host)
			return nil, io.ErrUnexpectedEOF
		}
		return &http.Response{StatusCode: 200, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(*answer))}, nil
	})}
	background, clientIP, guard := tasks.New(log), httpapi.ClientIPFunc(e), &access.Guard{}
	login := auth.New(auth.Options{Store: db, Env: e, Keys: keyring.Static{}, Now: now, Log: log, HTTP: client, Tasks: background, ClientIP: clientIP})
	ledgers := ledger.New(ledger.Options{Store: db, Env: e, Now: now, Log: log, Tasks: background, Hooks: &guard.Hooks})
	guard.Auth, guard.Ledgers = login, ledgers
	d := &core.Deps{
		Env: e, Store: db, Log: log, Now: now, HTTP: client, Keys: keyring.Static{}, Tasks: background, Access: guard, Auth: login, Ledger: ledgers,
		Audit: audit.New(audit.Options{Store: db, Env: e, Now: now, Log: log}), ClientIP: clientIP,
	}
	f.Service = From(d)
	rt := httpapi.NewRouter("login,account,oauth,integrations,push,v1", http.NotFoundHandler())
	rt.Log = log
	RegisterLogin(rt, d)
	RegisterAccount(rt, d)
	appauth.Register(rt, d)
	apitoken.RegisterSettings(rt, d)
	mcpauth.RegisterOAuth(rt, d)
	mcpauth.RegisterUser(rt, d)
	webhooks.Register(rt, d)
	webhooks.RegisterV1(rt, d)
	push.Register(rt, d)
	RegisterGoogle(rt, d)
	f.http = rt
	return f
}

func (f *fixture) advance(d time.Duration) { f.now.Add(d.Milliseconds()) }

func (f *fixture) session(t *testing.T, user string) string {
	t.Helper()
	s, err := f.d.Auth.CreateSession(t.Context(), httptest.NewRequest("POST", "/", nil), user, 0)
	if err != nil {
		t.Fatal(err)
	}
	return auth.CookieName + "=" + s.Token
}

type fields = map[string]any

func newRequest(ctx context.Context, method, path, cookie string, body any) *http.Request {
	b, err := json.Marshal(body)
	if err != nil {
		panic(err)
	}
	r := httptest.NewRequestWithContext(ctx, method, path, bytes.NewReader(b))
	r.Header.Set("Content-Type", "application/json")
	r.Header.Set("Origin", site)
	r.Header.Set("X-Forwarded-For", "203.0.113.9")
	r.Header.Set("Cf-Ipcountry", "TW")
	if cookie != "" {
		r.Header.Set("Cookie", cookie)
	}
	return r
}

func (f *fixture) serve(r *http.Request) *httptest.ResponseRecorder {
	w := httptest.NewRecorder()
	f.http.ServeHTTP(w, r)
	return w
}

func (f *fixture) do(t *testing.T, method, path, cookie string, body any) *httptest.ResponseRecorder {
	t.Helper()
	return f.serve(newRequest(t.Context(), method, path, cookie, body))
}

func want(t *testing.T, name string, w *httptest.ResponseRecorder, status int, body string) {
	t.Helper()
	if w.Code != status || w.Body.String() != body {
		t.Errorf("%s：得到 %d %s，應為 %d %s", name, w.Code, w.Body, status, body)
	}
}

func wantError(t *testing.T, name string, w *httptest.ResponseRecorder, status int, message string) {
	t.Helper()
	want(t, name, w, status, `{"error":"`+message+`"}`)
}

func decode(t *testing.T, w *httptest.ResponseRecorder) fields {
	t.Helper()
	out := fields{}
	if err := json.Unmarshal(w.Body.Bytes(), &out); err != nil || w.Code != 200 {
		t.Fatalf("得到 %d %s", w.Code, w.Body)
	}
	return out
}

// device 是軟體做的 Passkey，每次簽章計數器加一。
type device struct {
	id    string
	key   *ecdsa.PrivateKey
	spki  string
	count uint32
}

var b64 = base64.RawURLEncoding.EncodeToString

func newDevice(t *testing.T) *device {
	t.Helper()
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	der, err := x509.MarshalPKIXPublicKey(&key.PublicKey)
	if err != nil {
		t.Fatal(err)
	}
	id := make([]byte, 32)
	_, _ = rand.Read(id)
	return &device{id: b64(id), key: key, spki: b64(der)}
}

func ceremony(kind, challenge, origin string, flags byte, count uint32) (client, data []byte) {
	client, _ = json.Marshal(fields{"type": kind, "challenge": challenge, "origin": origin, "crossOrigin": false})
	rp := sha256.Sum256([]byte("asset.example.com"))
	return client, binary.BigEndian.AppendUint32(append(rp[:], flags), count)
}

func (d *device) registration(challenge, origin string) fields {
	client, data := ceremony("webauthn.create", challenge, origin, 0x45, 0)
	id, _ := base64.RawURLEncoding.DecodeString(d.id)
	data = append(append(data, make([]byte, 16)...), 0, 32)
	return fields{"id": d.id, "response": fields{
		"clientDataJSON": b64(client), "authenticatorData": b64(append(data, id...)), "publicKey": d.spki, "publicKeyAlgorithm": -7, "transports": []string{"internal"},
	}}
}

func (d *device) assertion(challenge, origin string) fields {
	d.count++
	return d.assertionAt(challenge, origin, d.count)
}

func (d *device) assertionAt(challenge, origin string, count uint32) fields {
	client, data := ceremony("webauthn.get", challenge, origin, 5, count)
	hash := sha256.Sum256(client)
	digest := sha256.Sum256(append(bytes.Clone(data), hash[:]...))
	signature, err := ecdsa.SignASN1(rand.Reader, d.key, digest[:])
	if err != nil {
		panic(err)
	}
	return fields{"id": d.id, "response": fields{"clientDataJSON": b64(client), "authenticatorData": b64(data), "signature": b64(signature)}}
}

// enroll 直接把裝置登記到使用者名下。
func (d *device) enroll(t *testing.T, db *store.Store, user string) *device {
	t.Helper()
	testdb.Exec(t, db, `INSERT INTO passkey_credentials (credential_id, user_id, public_key, algorithm, transports, counter, device_name, created_at)
		VALUES ($1, $2, $3, 'ES256', '[]', $4, 'Passkey', '2026-01-01')`, d.id, user, d.spki, int64(d.count))
	return d
}

func (f *fixture) challenge(t *testing.T, path, cookie string) (key, value string) {
	t.Helper()
	out := decode(t, f.do(t, "GET", path, cookie, nil))
	return out["key"].(string), out["challenge"].(string)
}

const (
	loginChallengePath   = "/api/auth/passkey/challenge"
	loginPath            = "/api/auth/passkey/login"
	accountChallengePath = "/api/account/passkey/challenge"
	registerPath         = "/api/account/passkey/register"
	codesPath            = "/api/account/recovery-codes"
)

func (f *fixture) loginBody(t *testing.T, d *device) fields {
	t.Helper()
	key, value := f.challenge(t, loginChallengePath, "")
	return fields{"challengeKey": key, "authentication": d.assertion(value, site)}
}

func count(t *testing.T, db *store.Store, query string, args ...any) int {
	t.Helper()
	return testdb.One[int](t, db, "SELECT count(*) FROM "+query, args...)
}

// rpHash 是錯誤文字裡的網站識別碼雜湊。
func rpHash(host string) string {
	sum := sha256.Sum256([]byte(host))
	return base64.URLEncoding.EncodeToString(sum[:])
}
