package push

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/rsa"
	"crypto/x509"
	"encoding/json"
	"encoding/pem"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/golang-jwt/jwt/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 測試用的金鑰，每次執行都重新產生。
var (
	googleKey = func() *rsa.PrivateKey {
		key, err := rsa.GenerateKey(rand.Reader, 2048)
		if err != nil {
			panic(err)
		}
		return key
	}()
	appleKey = func() *ecdsa.PrivateKey {
		key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
		if err != nil {
			panic(err)
		}
		return key
	}()
)

func pkcs8(key any) string {
	der, err := x509.MarshalPKCS8PrivateKey(key)
	if err != nil {
		panic(err)
	}
	return string(pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: der}))
}

func account(project string) string {
	b, _ := json.Marshal(map[string]string{"type": "service_account", "project_id": project, "client_email": "push@example.test", "private_key": pkcs8(googleKey)})
	return string(b)
}

const (
	fid1   = "cT8x_firebase-installation1"
	fid2   = "cT8x_firebase-installation2"
	apiKey = "test-api-key-not-a-real-one"
	appID  = "1:1234567890:android:0123456789abcdef"
)

var iphone = strings.Repeat("0a", 32)

func phoneEnv() map[string]string {
	return map[string]string{
		"FCM_SERVICE_ACCOUNT": account("asset-test"), "FCM_APP_ID": appID, "FCM_API_KEY": apiKey,
		"APNS_KEY": strings.ReplaceAll(pkcs8(appleKey), "\n", `\n`), "APNS_KEY_ID": "ABCDE12345", "APNS_TEAM_ID": "TEAM123456",
	}
}

// noReply 是 gateway.answer 用來表示連線中斷的狀態碼。
const noReply = -1

// gateway 是 Google 與 Apple 的替身。answer 決定某個請求的回應，nil 或回傳 0 代表收下。
type gateway struct {
	t      *testing.T
	mu     sync.Mutex
	calls  []call
	tokens int // 換過幾次 Google 的存取權杖
	answer func(call) (status int, body string)
	down   bool

	noLogin bool // 只有 Google 的登入服務連不上
}

type call struct {
	host, path string
	header     http.Header
	body       string
}

const googleLogin = "oauth2.googleapis.com"

func (g *gateway) RoundTrip(r *http.Request) (*http.Response, error) {
	b, err := io.ReadAll(r.Body)
	if err != nil {
		return nil, err
	}
	g.mu.Lock()
	defer g.mu.Unlock()
	if g.down || g.noLogin && r.URL.Host == googleLogin {
		return nil, fmt.Errorf("dial %s: connection refused", r.URL)
	}
	status, body := 200, "{}"
	c := call{r.URL.Host, r.URL.Path, r.Header, string(b)}
	if c.host == googleLogin {
		g.tokens++
		body = fmt.Sprintf(`{"access_token":"google-%d","expires_in":3600}`, g.tokens)
		g.verifyAssertion(c.body)
	} else {
		g.calls = append(g.calls, c)
		if g.answer != nil {
			if s, text := g.answer(c); s != 0 {
				status, body = s, text
			}
			if status == noReply {
				return nil, fmt.Errorf("read %s: connection reset", r.URL)
			}
		}
	}
	return &http.Response{StatusCode: status, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(body)), Request: r}, nil
}

func (g *gateway) verifyAssertion(form string) {
	v, _ := url.ParseQuery(form)
	claims := jwt.MapClaims{}
	_, err := jwt.ParseWithClaims(v.Get("assertion"), claims, func(*jwt.Token) (any, error) { return &googleKey.PublicKey, nil },
		jwt.WithValidMethods([]string{"RS256"}), jwt.WithTimeFunc(func() time.Time { return noon }))
	if err != nil || v.Get("grant_type") != "urn:ietf:params:oauth:grant-type:jwt-bearer" || claims["iss"] != "push@example.test" ||
		claims["scope"] != fcmScope || claims["aud"] != googleToken {
		g.t.Errorf("換權杖的內容不對：%v %v", err, claims)
	}
}

// take 取出並清空收到的請求。
func (g *gateway) take() []call {
	g.mu.Lock()
	defer g.mu.Unlock()
	out := g.calls
	g.calls = nil
	return out
}

func (g *gateway) reply(status int, body string) {
	g.answer = func(call) (int, string) { return status, body }
}

// phoneService 是設定好手機推播的服務。
func phoneService(t *testing.T, db *store.Store, env map[string]string) (*Service, *gateway) {
	t.Helper()
	g := &gateway{t: t}
	d := deps(db, env)
	d.HTTP = &http.Client{Transport: g}
	return simulated(New(d), &service{}), g
}

func signIn(t *testing.T, db *store.Store, user, session string) auth.Identity {
	t.Helper()
	testdb.Exec(t, db, `INSERT INTO login_sessions (id, user_id, token_hash, device_name, ip_address, login_at, revoked_at) VALUES ($1, $2, '', '', '', 1, 0) ON CONFLICT DO NOTHING`, session, user)
	return auth.Identity{ActorID: user, OwnerID: user, SessionID: session}
}

func enroll(t *testing.T, s *Service, id auth.Identity, platform, token string) {
	t.Helper()
	if err := s.register(t.Context(), id, platform, token); err != nil {
		t.Fatal(err)
	}
}

func enrolled(t *testing.T, db *store.Store) string {
	t.Helper()
	return testdb.One[string](t, db, "SELECT COALESCE(string_agg(user_id || ':' || session_id || ':' || platform || ':' || left(token, 27), ' ' ORDER BY token), '') FROM push_devices")
}
