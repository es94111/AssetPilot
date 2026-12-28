package oauthlogin

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/rsa"
	"crypto/sha256"
	"crypto/x509"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"encoding/pem"
	"fmt"
	"math/big"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"
	"time"

	"github.com/golang-jwt/jwt/v5"

	"github.com/es94111/AssetPilot/server/internal/appleauth"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/login"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const testNativeID = "com.example.assetpilot"
const testAppleWebID = "com.example.assetpilot.web"
const testAppleCallback = site + "/api/auth/apple/callback"

type testApple struct {
	*fixture
	rsaKey       *rsa.PrivateKey
	assertion    string
	revoked      string
	revokeStatus int
	lastClientID string
	lastRedirect string
}

func setupApple(t *testing.T) *testApple {
	t.Helper()
	ec, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	key, err := x509.MarshalPKCS8PrivateKey(ec)
	if err != nil {
		t.Fatal(err)
	}
	rsaKey, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	f := setup(t, nil, map[string]string{
		"APPLE_CLIENT_ID": testNativeID, "APPLE_WEB_CLIENT_ID": testAppleWebID,
		"APPLE_WEB_REDIRECT_URI": testAppleCallback, "APPLE_KEY_ID": "stub-kid", "APPLE_TEAM_ID": "stub-team",
		"APPLE_PRIVATE_KEY":          string(pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: key})),
		"APPLE_GRANT_ENCRYPTION_KEY": strings.Repeat("ab", 32),
	})
	a := &testApple{fixture: f, rsaKey: rsaKey, revokeStatus: http.StatusOK}
	f.provider.answer(func(r *http.Request) (int, string, bool) {
		if r.URL.Host != "appleid.apple.com" {
			return 0, "", false
		}
		switch r.URL.Path {
		case "/auth/keys":
			encode := base64.RawURLEncoding.EncodeToString
			return 200, fmt.Sprintf(`{"keys":[{"kty":"RSA","alg":"RS256","kid":"stub","use":"sig","n":%q,"e":%q}]}`, encode(rsaKey.N.Bytes()), encode(big.NewInt(int64(rsaKey.E)).Bytes())), true
		case "/auth/token":
			if err := r.ParseForm(); err != nil {
				t.Error(err)
				return 400, "{}", true
			}
			a.lastClientID, a.lastRedirect = r.PostForm.Get("client_id"), r.PostForm.Get("redirect_uri")
			if r.PostForm.Get("code") != "authorization-code" || r.PostForm.Get("client_secret") == "" {
				return 400, "{}", true
			}
			return 200, fmt.Sprintf(`{"id_token":%q,"refresh_token":"stub-refresh"}`, a.assertion), true
		case "/auth/revoke":
			if err := r.ParseForm(); err != nil {
				t.Error(err)
				return 400, "{}", true
			}
			a.revoked = r.PostForm.Get("token")
			if r.PostForm.Get("token_type_hint") != "refresh_token" || r.PostForm.Get("client_id") != testNativeID {
				t.Error("撤銷必須使用簽發時的原生 App ID")
			}
			return a.revokeStatus, "{}", true
		}
		t.Errorf("unexpected Apple URL: %s", r.URL.Path)
		return 400, "{}", true
	})
	ready(t, f.db)
	return a
}

func (a *testApple) identity(t *testing.T, sub, email, nonce, audience string) string {
	t.Helper()
	now := a.d.Now()
	claims := jwt.MapClaims{"iss": appleauth.Issuer, "aud": audience, "sub": sub, "exp": now.Add(time.Hour).Unix(), "iat": now.Unix(), "email": email, "email_verified": "true", "nonce": nonce}
	if audience == testAppleWebID {
		codeHash := sha256.Sum256([]byte("authorization-code"))
		claims["c_hash"] = base64.RawURLEncoding.EncodeToString(codeHash[:len(codeHash)/2])
	}
	token := jwt.NewWithClaims(jwt.SigningMethodRS256, claims)
	token.Header["kid"] = "stub"
	raw, err := token.SignedString(a.rsaKey)
	if err != nil {
		t.Fatal(err)
	}
	a.assertion = raw
	return raw
}

func nativeAppleBody(t *testing.T, a *testApple, sub, email, audience string) fields {
	t.Helper()
	s := decode(t, a.do(t, "GET", "/api/auth/apple/state", "", ""))
	sum := sha256.Sum256([]byte(s["nonce"].(string)))
	return fields{"identityToken": a.identity(t, sub, email, hex.EncodeToString(sum[:]), audience),
		"state": s["state"], "bindingToken": s["bindingToken"], "turnstileToken": "human", "authorizationCode": "authorization-code"}
}

func loginCookie(t *testing.T, reply *httptest.ResponseRecorder) string {
	t.Helper()
	for _, cookie := range reply.Result().Cookies() {
		if cookie.Name == auth.CookieName {
			return cookie.Name + "=" + cookie.Value
		}
	}
	t.Fatalf("未取得登入 Cookie：%d %s", reply.Code, reply.Body)
	return ""
}

func TestAppleNativeRegistrationAndRevocation(t *testing.T) {
	a := setupApple(t)
	email := "apple-example@example.com"
	body := nativeAppleBody(t, a, "apple-sub", email, testNativeID)
	w := a.do(t, "POST", "/api/auth/apple", "", body)
	if w.Code != 200 {
		t.Fatalf("登入：%d %s", w.Code, w.Body)
	}
	user := decode(t, w)["user"].(map[string]any)
	id := user["id"].(string)
	cookie := loginCookie(t, w)
	if a.lastClientID != testNativeID || a.lastRedirect != "" || user["appleLinked"] != true {
		t.Fatalf("原生交換或登入狀態不符：%s %s %v", a.lastClientID, a.lastRedirect, user["appleLinked"])
	}
	payload := testdb.One[string](t, a.db, "SELECT refresh_secret FROM apple_grants WHERE user_id = $1", id)
	if payload == "" || strings.Contains(payload, "stub-refresh") {
		t.Fatal("授權不能以明文儲存")
	}
	if repeat := a.do(t, "POST", "/api/auth/apple", "", body); repeat.Code != 400 {
		t.Fatalf("一次性 state 重複使用：%d", repeat.Code)
	}
	conflict := nativeAppleBody(t, a, "another-sub", email, testNativeID)
	if reply := a.do(t, "POST", "/api/auth/apple", "", conflict); reply.Code != 409 {
		t.Fatalf("同信箱不可自動綁定：%d %s", reply.Code, reply.Body)
	}
	if reply := a.do(t, "POST", "/api/account/unlink-apple", cookie, fields{}); reply.Code != 400 {
		t.Fatalf("不可解除最後登入方式：%d %s", reply.Code, reply.Body)
	}

	testdb.Exec(t, a.db, "UPDATE users SET google_id='other-valid-method' WHERE id=$1", id)
	if reply := a.do(t, "POST", "/api/account/unlink-apple", cookie, fields{}); reply.Code != 200 {
		t.Fatalf("解除綁定：%d %s", reply.Code, reply.Body)
	}
	if n := count(t, a.db, "apple_grants WHERE user_id IS NULL"); n != 1 {
		t.Fatalf("待撤銷：%d", n)
	}
	a.revokeStatus = 500
	if err := appleauth.From(a.d).RetryRevocations(t.Context()); err == nil || count(t, a.db, "apple_grants") != 1 {
		t.Fatal("Apple 暫時失敗必須保留撤銷資料")
	}
	a.revokeStatus = 200
	a.now.Add((16 * time.Minute).Milliseconds())
	if err := appleauth.From(a.d).RetryRevocations(t.Context()); err != nil || count(t, a.db, "apple_grants") != 0 || a.revoked != "stub-refresh" {
		t.Fatalf("撤銷重試：%v", err)
	}
}

func TestAppleRevocationAndReauthorizationShareSubjectLease(t *testing.T) {
	a := setupApple(t)
	const subject, email = "lease-subject", "lease@example.com"
	reply := a.do(t, "POST", "/api/auth/apple", "", nativeAppleBody(t, a, subject, email, testNativeID))
	cookie := loginCookie(t, reply)
	id := decode(t, reply)["user"].(map[string]any)["id"].(string)
	testdb.Exec(t, a.db, "UPDATE users SET google_id='other-method' WHERE id=$1", id)
	if w := a.do(t, "POST", "/api/account/unlink-apple", cookie, fields{}); w.Code != 200 {
		t.Fatalf("解除綁定：%d %s", w.Code, w.Body)
	}

	provider := appleauth.From(a.d)
	release, err := provider.HoldSubject(t.Context(), subject)
	if err != nil {
		t.Fatal(err)
	}
	defer release()
	if err := provider.RetryRevocations(t.Context()); err != nil || a.revoked != "" {
		t.Fatalf("持有租約時不得撤銷：%v", err)
	}
	a.lastClientID = ""
	if w := a.do(t, "POST", "/api/auth/apple", "", nativeAppleBody(t, a, subject, email, testNativeID)); w.Code != 409 || a.lastClientID != "" {
		t.Fatalf("持有租約時不得交換授權碼：%d %s", w.Code, w.Body)
	}
	release()

	state := decode(t, a.do(t, "GET", "/api/auth/apple/state?flow=link", cookie, nil))
	hash := sha256.Sum256([]byte(state["nonce"].(string)))
	link := fields{
		"state": state["state"], "bindingToken": state["bindingToken"], "authorizationCode": "authorization-code",
		"identityToken": a.identity(t, subject, email, hex.EncodeToString(hash[:]), testNativeID),
	}
	if w := a.do(t, "POST", "/api/account/link-apple", cookie, link); w.Code != 200 {
		t.Fatalf("重新綁定：%d %s", w.Code, w.Body)
	}
	if n := count(t, a.db, "apple_grants WHERE user_id IS NULL"); n != 0 {
		t.Fatalf("重新授權後不應保留舊撤銷：%d", n)
	}
	if err := provider.RetryRevocations(t.Context()); err != nil || a.revoked != "" {
		t.Fatalf("重新授權後不得撤銷：%v", err)
	}
}

func TestAppleRelayEmailUsesRegistrationAllowlist(t *testing.T) {
	a := setupApple(t)
	const bootstrap = "bootstrap@example.test"
	if w := a.do(t, "POST", "/api/auth/apple", "", nativeAppleBody(t, a, "bootstrap", bootstrap, testNativeID)); w.Code != 200 {
		t.Fatalf("建立初始管理員：%d %s", w.Code, w.Body)
	}
	const allowed = "allowed@privaterelay.appleid.com"
	testdb.Exec(t, a.db, "UPDATE system_settings SET public_registration = 0, allowed_registration_emails = $1", allowed)
	const denied = "denied@privaterelay.appleid.com"
	if w := a.do(t, "POST", "/api/auth/apple", "", nativeAppleBody(t, a, "denied", denied, testNativeID)); w.Code != 403 {
		t.Fatalf("白名單以外的 Apple relay 不得註冊：%d %s", w.Code, w.Body)
	}
	if w := a.do(t, "POST", "/api/auth/apple", "", nativeAppleBody(t, a, "allowed", allowed, testNativeID)); w.Code != 200 {
		t.Fatalf("接受白名單的已驗證 Apple relay：%d %s", w.Code, w.Body)
	}
}

func TestAppleNativeRejectsDifferentAudience(t *testing.T) {
	a := setupApple(t)
	body := nativeAppleBody(t, a, "not-native", "native@example.com", testAppleWebID)
	if w := a.do(t, "POST", "/api/auth/apple", "", body); w.Code != 400 || a.lastClientID != "" {
		t.Fatalf("誤接受網頁身分憑證：%d %s", w.Code, w.Body)
	}
}

func TestAppleWebCallbackChecksBindingAndNonce(t *testing.T) {
	a := setupApple(t)
	start := func(oldCookie string) (url.Values, *http.Cookie) {
		t.Helper()
		w := a.do(t, "POST", "/api/auth/apple/start", oldCookie, fields{"returnTo": "/settings/account?open=security", "turnstileToken": "human", "renew": oldCookie != ""})
		u, err := url.Parse(decode(t, w)["url"].(string))
		if err != nil || u.Host != "appleid.apple.com" || u.Query().Get("response_mode") != "form_post" {
			t.Fatal("授權網址不符")
		}
		cookies := w.Result().Cookies()
		if len(cookies) != 1 || !cookies[0].Secure || !cookies[0].HttpOnly || cookies[0].SameSite != http.SameSiteNoneMode {
			t.Fatal("跨站回呼 Cookie 屬性不符")
		}
		return u.Query(), cookies[0]
	}
	callback := func(query url.Values, cookie *http.Cookie, code string) *httptest.ResponseRecorder {
		form := url.Values{"state": {query.Get("state")}, "code": {code}, "id_token": {a.assertion}}
		r := httptest.NewRequestWithContext(t.Context(), "POST", "/api/auth/apple/callback", strings.NewReader(form.Encode()))
		r.Header.Set("Content-Type", "application/x-www-form-urlencoded")
		if cookie != nil {
			r.AddCookie(cookie)
		}
		w := httptest.NewRecorder()
		a.http.ServeHTTP(w, r)
		return w
	}

	q, _ := start("")
	a.identity(t, "web-sub", "web@example.com", q.Get("nonce"), testAppleWebID)
	if w := callback(q, nil, "authorization-code"); w.Header().Get("Location") != "/login?appleError=failed" || a.lastClientID != "" {
		t.Fatal("缺交易 Cookie 不得進行授權交換")
	}

	q, cookie := start("")
	a.identity(t, "web-sub", "web@example.com", "wrong-nonce", testAppleWebID)
	if w := callback(q, cookie, "authorization-code"); w.Header().Get("Location") != "/login?appleError=failed&returnTo=%2Fsettings%2Faccount%3Fopen%3Dsecurity" {
		t.Fatalf("nonce 錯誤不能登入：%s", w.Header().Get("Location"))
	}

	q, cookie = start("")
	a.identity(t, "web-sub", "web@example.com", q.Get("nonce"), testAppleWebID)
	if w := callback(q, cookie, "substituted-authorization-code"); !strings.Contains(w.Header().Get("Location"), "appleError=failed") || a.lastClientID != "" {
		t.Fatal("不得交換與 Apple 簽名 c_hash 不符的授權碼")
	}

	q, cookie = start("")
	a.identity(t, "web-sub", "web@example.com", q.Get("nonce"), testAppleWebID)
	w := callback(q, cookie, "authorization-code")
	if w.Code != 303 || w.Header().Get("Location") != "/settings/account?open=security" || a.lastClientID != testAppleWebID || a.lastRedirect != testAppleCallback {
		t.Fatalf("網頁回呼：%d %s", w.Code, w.Header().Get("Location"))
	}
	old := loginCookie(t, w)
	if n := count(t, a.db, "apple_grants WHERE client_id = $1", testAppleWebID); n != 1 {
		t.Fatalf("網頁授權保存：%d", n)
	}
	a.now.Add((6 * time.Minute).Milliseconds())
	current, err := a.d.Auth.Authenticate(newRequest(t.Context(), "GET", "/api/auth/me", old, nil))
	if err != nil {
		t.Fatal(err)
	}
	if need, err := login.From(a.d).AddMethodReauth(t.Context(), current); err != nil || need != login.ReauthLogin {
		t.Fatalf("Apple-only 舊登入要重新登入：%s %v", need, err)
	}
	q, cookie = start(old)
	a.identity(t, "different-apple-sub", "another@example.com", q.Get("nonce"), testAppleWebID)
	w = callback(q, cookie, "authorization-code")
	if w.Header().Get("Location") != "/login?appleError=wrong_account&renew=1&returnTo=%2Fsettings%2Faccount%3Fopen%3Dsecurity" || len(w.Result().Cookies()) != 1 {
		t.Fatalf("續登入不得切換帳號：%s", w.Header().Get("Location"))
	}
	if n := count(t, a.db, "users WHERE email = 'another@example.com'"); n != 0 {
		t.Fatal("續登入不得建立新帳號")
	}
	q, cookie = start(old)
	a.identity(t, "web-sub", "web@example.com", q.Get("nonce"), testAppleWebID)
	w = callback(q, cookie, "authorization-code")
	if w.Header().Get("Location") != "/settings/account?open=security" {
		t.Fatalf("續登入回跳：%s", w.Header().Get("Location"))
	}
	fresh, err := a.d.Auth.Authenticate(newRequest(t.Context(), "GET", "/api/auth/me", loginCookie(t, w), nil))
	if err != nil || fresh.ActorID != current.ActorID || fresh.SessionID == current.SessionID {
		t.Fatalf("續登入僅為同一人建立新 session：%v", err)
	}
	if need, err := login.From(a.d).AddMethodReauth(t.Context(), fresh); err != nil || need != login.ReauthNone {
		t.Fatalf("續登入後可重新操作：%s %v", need, err)
	}
}

func TestAppleReturnToIsSameSite(t *testing.T) {
	for _, value := range []string{"https://example.com/path", "//example.com", "/%2fexample.com", "/\\example.com", "/a%0ab"} {
		if actual := appleReturnTo(value); actual != appleHome {
			t.Errorf("允許錯誤網址 %q → %q", value, actual)
		}
	}
	var reply struct {
		User auth.PublicUser `json:"user"`
	}
	if err := json.Unmarshal([]byte(`{"user":{"appleLinked":true}}`), &reply); err != nil || !reply.User.AppleLinked {
		t.Fatal("回應契約缺少 appleLinked")
	}
}
