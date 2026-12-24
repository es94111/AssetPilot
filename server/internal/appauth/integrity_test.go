package appauth

import (
	"bytes"
	"context"
	"crypto/rand"
	"crypto/rsa"
	"crypto/x509"
	"encoding/json"
	"encoding/pem"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"net/url"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/golang-jwt/jwt/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tasks"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const (
	accountEmail = "robot@fixture.example"
	goodVerdict  = `{"tokenPayloadExternal":{"requestDetails":{"requestPackageName":"com.package.name","nonce":"nonce-from-this-server"},
		"accountDetails":{"appLicensingVerdict":"LICENSED"},"appIntegrity":{"appRecognitionVerdict":"PLAY_RECOGNIZED"},
		"deviceIntegrity":{"deviceRecognitionVerdict":["MEETS_DEVICE_INTEGRITY"]}}}`
)

var testKey = sync.OnceValue(func() *rsa.PrivateKey {
	key, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		panic(err)
	}
	return key
})

// serviceAccountJSON 產生只存在於測試的服務帳號，換行寫成 .env 常見的 \n 兩個字元。
func serviceAccountJSON(t *testing.T) (raw, secret string) {
	t.Helper()
	der, err := x509.MarshalPKCS8PrivateKey(testKey())
	if err != nil {
		t.Fatal(err)
	}
	text := string(pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: der}))
	b, err := json.Marshal(map[string]string{"client_email": accountEmail, "private_key": strings.ReplaceAll(text, "\n", `\n`)})
	if err != nil {
		t.Fatal(err)
	}
	return string(b), strings.Split(text, "\n")[1]
}

// google 是本機的假伺服器，代替 oauth2 與 playintegrity 兩個網域。
type google struct {
	tokens, decodes atomic.Int64
	tokenReply      func(w http.ResponseWriter)
	decodeReply     func(w http.ResponseWriter)
	lastBearer      atomic.Value
}

type fixture struct {
	*Service
	google *google
	clock  *clock
	log    *bytes.Buffer
	db     *store.Store
}

func setup(t *testing.T, env map[string]string) *fixture {
	t.Helper()
	raw, _ := serviceAccountJSON(t)
	values := map[string]string{"PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON": raw, "PLAY_INTEGRITY_PACKAGE_NAME": "com.package.name"}
	for k, v := range env {
		values[k] = v
	}
	g := &google{
		tokenReply: func(w http.ResponseWriter) {
			_, _ = io.WriteString(w, `{"access_token":"fixture-access","expires_in":3600}`)
		},
		decodeReply: func(w http.ResponseWriter) { _, _ = io.WriteString(w, goodVerdict) },
	}
	f := &fixture{google: g, clock: newClock(), log: new(bytes.Buffer), db: testdb.New(t)}
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.Header.Get("X-Original-URL") {
		case tokenEndpoint:
			g.tokens.Add(1)
			checkAssertion(t, r, f.clock.Now())
			g.tokenReply(w)
		case "https://playintegrity.googleapis.com/v1/com.package.name:decodeIntegrityToken":
			g.decodes.Add(1)
			g.lastBearer.Store(r.Header.Get("Authorization"))
			if body, _ := io.ReadAll(r.Body); string(body) != `{"integrityToken":"app-token"}` {
				t.Errorf("解碼請求的內容是 %s", body)
			}
			g.decodeReply(w)
		default:
			t.Errorf("不應連到 %s", r.Header.Get("X-Original-URL"))
		}
	}))
	t.Cleanup(server.Close)
	target, err := url.Parse(server.URL)
	if err != nil {
		t.Fatal(err)
	}
	log := slog.New(slog.NewTextHandler(f.log, nil))
	d := &core.Deps{Env: config.FromMap(values), Store: f.db, Log: log, Now: f.clock.Now, HTTP: &http.Client{Transport: redirect{target}}}
	d.Auth = auth.New(auth.Options{
		Store: d.Store, Env: d.Env, Now: d.Now, Log: log, HTTP: d.HTTP, Tasks: tasks.New(log), ClientIP: httpapi.ClientIPFunc(d.Env),
	})
	f.Service = From(d)
	return f
}

// redirect 把所有連線導到本機的假伺服器，原本的網址放在標頭供核對。
type redirect struct{ to *url.URL }

func (r redirect) RoundTrip(req *http.Request) (*http.Response, error) {
	out := req.Clone(req.Context())
	out.Header.Set("X-Original-URL", req.URL.String())
	out.URL.Scheme, out.URL.Host = r.to.Scheme, r.to.Host
	return http.DefaultTransport.RoundTrip(out)
}

func checkAssertion(t *testing.T, r *http.Request, now time.Time) {
	claims := jwt.MapClaims{}
	_, err := jwt.NewParser(jwt.WithValidMethods([]string{"RS256"}), jwt.WithTimeFunc(func() time.Time { return now })).
		ParseWithClaims(r.FormValue("assertion"), claims, func(*jwt.Token) (any, error) { return &testKey().PublicKey, nil })
	if err != nil || r.FormValue("grant_type") != "urn:ietf:params:oauth:grant-type:jwt-bearer" ||
		claims["iss"] != accountEmail || claims["aud"] != tokenEndpoint || claims["scope"] != integrityScope ||
		claims["exp"].(float64)-claims["iat"].(float64) != 3600 {
		t.Errorf("取權杖的請求不正確：%v %v", err, claims)
	}
}

func (f *fixture) verify(t *testing.T, change func(*IntegrityCheck)) IntegrityResult {
	r := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/api/auth/google", nil)
	r.Header.Set("Cf-Ipcountry", "TW")
	c := IntegrityCheck{Token: "app-token", Context: "google", Request: r, Email: " Someone@Example.test "}
	if change != nil {
		change(&c)
	}
	return f.Verify(r.Context(), c)
}

func (f *fixture) attempts(t *testing.T) int {
	return testdb.One[int](t, f.db, "SELECT count(*) FROM login_attempt_logs")
}

func TestVerifyPasses(t *testing.T) {
	f := setup(t, nil)
	got := f.verify(t, func(c *IntegrityCheck) { c.ExpectedNonce = "nonce-from-this-server" })
	if !got.OK || !got.Configured || len(got.Reasons) != 0 || f.attempts(t) != 0 {
		t.Errorf("得到 %+v，失敗紀錄 %d 筆", got, f.attempts(t))
	}
	if bearer := f.google.lastBearer.Load(); bearer != "Bearer fixture-access" {
		t.Errorf("Authorization 是 %q", bearer)
	}
}

func TestVerifyRecordsFailure(t *testing.T) {
	f := setup(t, nil)
	wrong := func(c *IntegrityCheck) { c.ExpectedNonce = "someone-else" }
	if got := f.verify(t, wrong); got.OK || !slices.Equal(got.Reasons, []string{"nonce_mismatch"}) {
		t.Errorf("得到 %+v", got)
	}
	row := testdb.One[string](t, f.db, `SELECT concat_ws('|', user_id, email, login_method, is_success, failure_reason) FROM login_attempt_logs`)
	if row != "|someone@example.test|google|0|integrity_nonce_mismatch" {
		t.Errorf("失敗紀錄是 %s", row)
	}
	f.verify(t, func(c *IntegrityCheck) { wrong(c); c.Request = nil })
	if n := f.attempts(t); n != 1 {
		t.Errorf("沒有請求來源時不留紀錄，現在有 %d 筆", n)
	}
	testdb.Exec(t, f.db, "DROP TABLE login_attempt_logs")
	if got := f.verify(t, wrong); got.OK || !slices.Equal(got.Reasons, []string{"nonce_mismatch"}) {
		t.Errorf("紀錄寫不進去不應影響結果：%+v", got)
	}
}

// 使用者送出後立刻離線，仍要完成檢查，不能誤記成裝置不通過。
func TestVerifySurvivesDisconnect(t *testing.T) {
	f := setup(t, nil)
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	if got := f.Verify(ctx, IntegrityCheck{Token: "app-token", Context: "google"}); !got.OK {
		t.Errorf("得到 %+v", got)
	}
}

func TestAccessTokenCache(t *testing.T) {
	f := setup(t, nil)
	for _, step := range []struct {
		name  string
		after time.Duration
		want  int64
	}{
		{"第一次", 0, 1}, {"沿用", time.Minute, 1}, {"剩 61 秒", 57*time.Minute + 59*time.Second, 1}, {"剩 60 秒", time.Second, 2},
	} {
		f.clock.Add(step.after)
		if got := f.verify(t, nil); !got.OK {
			t.Errorf("%s：%+v", step.name, got)
		}
		if n := f.google.tokens.Load(); n != step.want {
			t.Errorf("%s：取了 %d 次權杖，應為 %d 次", step.name, n, step.want)
		}
	}
	testdb.Together(testdb.Workers, func(int) { f.Verify(t.Context(), IntegrityCheck{Token: "app-token", Context: "google"}) })
	if n := f.google.tokens.Load(); n != 2 {
		t.Errorf("同時檢查時應沿用快取，共取了 %d 次", n)
	}
}

// Google 出錯時一律不通過、不快取，也不讓服務帳號與權杖進入紀錄。
func TestGoogleFailures(t *testing.T) {
	_, secret := serviceAccountJSON(t)
	reply := func(status int, body string) func(http.ResponseWriter) {
		return func(w http.ResponseWriter) { w.WriteHeader(status); _, _ = io.WriteString(w, body) }
	}
	leak := `{"error":"invalid_grant","error_description":"` + accountEmail + ` ` + secret + `"}`
	for name, c := range map[string]struct {
		token, decode func(http.ResponseWriter)
		logged        string
	}{
		"權杖被拒":       {token: reply(400, leak), logged: "狀態碼 400 invalid_grant"},
		"權杖不是 JSON":  {token: reply(200, "<html>"), logged: "不是預期的 JSON"},
		"沒有權杖":       {token: reply(200, `{}`), logged: "沒有 access_token"},
		"解碼被拒":       {decode: reply(403, `{"error":{"code":403,"status":"PERMISSION_DENIED","message":"`+accountEmail+`"}}`), logged: "狀態碼 403 PERMISSION_DENIED"},
		"解碼不是 JSON":  {decode: reply(200, `oops`), logged: "不是預期的 JSON"},
		"解碼沒有內容":     {decode: reply(200, `{}`)},
		"解碼型別不對":     {decode: reply(200, `{"tokenPayloadExternal":[]}`), logged: "不是預期的 JSON"},
		"解碼內容是 null": {decode: reply(200, `{"tokenPayloadExternal":null}`)},
	} {
		t.Run(name, func(t *testing.T) {
			f := setup(t, nil)
			if c.token != nil {
				f.google.tokenReply = c.token
			}
			if c.decode != nil {
				f.google.decodeReply = c.decode
			}
			if got := f.verify(t, nil); got.OK || !got.Configured || !slices.Equal(got.Reasons, []string{"no_verdict"}) {
				t.Errorf("得到 %+v", got)
			}
			if c.token != nil {
				f.verify(t, nil)
				if n := f.google.tokens.Load(); n != 2 {
					t.Errorf("失敗的結果不應快取，取了 %d 次", n)
				}
			}
			log := f.log.String()
			if !strings.Contains(log, c.logged) {
				t.Errorf("紀錄沒有說明原因 %q：%s", c.logged, log)
			}
			for _, private := range []string{accountEmail, secret, "fixture-access", "app-token"} {
				if strings.Contains(log, private) {
					t.Errorf("紀錄含有不應出現的內容 %q：%s", private, log)
				}
			}
		})
	}
}

func TestConfiguration(t *testing.T) {
	raw, secret := serviceAccountJSON(t)
	for name, c := range map[string]struct {
		value string
		want  bool
	}{
		"正確": {raw, true}, "空白": {" \n", false}, "不是 JSON": {raw[:len(raw)-1], false},
		"null": {"null", false}, "缺少私鑰": {`{"client_email":"` + accountEmail + `"}`, false}, "型別不對": {`{"client_email":1,"private_key":2}`, false},
	} {
		f := setup(t, map[string]string{"PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON": c.value})
		if got := f.Configured(); got != c.want {
			t.Errorf("%s：Configured 是 %v", name, got)
		}
		if !c.want {
			got := f.verify(t, nil)
			if got.OK || got.Configured || !slices.Equal(got.Reasons, []string{"not_configured"}) || f.attempts(t) != 0 {
				t.Errorf("%s：得到 %+v", name, got)
			}
		}
		if log := f.log.String(); strings.Contains(log, accountEmail) || strings.Contains(log, secret) {
			t.Errorf("%s：紀錄含有服務帳號：%s", name, log)
		}
	}
	bad := setup(t, map[string]string{"PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON": `{"client_email":"` + accountEmail + `","private_key":"not-a-key"}`})
	if got := bad.verify(t, nil); got.OK || !got.Configured || bad.google.tokens.Load() != 0 || strings.Contains(bad.log.String(), "not-a-key") {
		t.Errorf("私鑰格式錯誤時得到 %+v，紀錄 %s", got, bad.log)
	}
	for value, want := range map[string]bool{"true": true, " TRUE\n": true, "1": false, "": false, "false": false} {
		s := From(&core.Deps{Env: config.FromMap(map[string]string{"PLAY_INTEGRITY_ENFORCE": value}), Now: newClock().Now})
		if s.Enforced() != want {
			t.Errorf("PLAY_INTEGRITY_ENFORCE=%q 應為 %v", value, want)
		}
	}
}
