package oauthlogin

import (
	"crypto/sha256"
	"encoding/hex"
	"testing"
	"time"

	"github.com/golang-jwt/jwt/v5"

	"github.com/es94111/AssetPilot/server/internal/appleauth"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 只有登入服務確認過、而且和帳號相同的信箱才算證明。
func TestSignInConfirmsEmail(t *testing.T) {
	f := setup(t, nil, nil)
	ready(t, f.db)
	confirmed := func(user string) bool {
		t.Helper()
		return testdb.One[bool](t, f.db, "SELECT email_verified_at > 0 FROM users WHERE id = $1", user)
	}
	f.provider.profiles["new"] = person("g-new", "new@example.test", true)
	f.googleSignIn(t, "new")
	if !testdb.One[bool](t, f.db, "SELECT email_verified_at = $1 FROM users WHERE email = 'new@example.test'", begin.UnixMilli()) {
		t.Error("用 Google 建立的帳號一開始就證明過")
	}
	for _, id := range []string{"same", "other", "unverified", "link", "linkother"} {
		testdb.User(t, f.db, id)
	}
	testdb.Exec(t, f.db, "UPDATE users SET email = 'Same@Example.test' WHERE id = 'same'")
	testdb.Exec(t, f.db, "UPDATE users SET google_id = 'g-' || id WHERE id IN ('other', 'unverified')")
	f.provider.profiles["same"] = person("g-same", "same@example.test", true)
	f.provider.profiles["other"] = person("g-other", "someone-else@example.test", true)
	f.provider.profiles["unverified"] = person("g-unverified", "unverified@example.test", false)
	for _, code := range []string{"same", "other", "unverified"} {
		f.googleSignIn(t, code)
	}
	f.provider.profiles["link"] = person("g-link", "link@example.test", true)
	f.provider.profiles["linkother"] = person("g-linkother", "elsewhere@example.test", true)
	for _, id := range []string{"link", "linkother"} {
		cookie := f.session(t, id)
		if w := f.do(t, "POST", linkPath, cookie, f.linkBody(t, cookie, id)); w.Code != 200 {
			t.Fatalf("綁定 %s：%d %s", id, w.Code, w.Body)
		}
	}
	for user, want := range map[string]bool{"other": false, "unverified": false, "link": true, "linkother": false} {
		if confirmed(user) != want {
			t.Errorf("%s 的信箱證明過=%v，應為 %v", user, !want, want)
		}
	}
}

// Apple 和 Google 一樣，不接受轉小寫後會變成別人信箱的字元。U+212A（克耳文符號）轉小寫會變成 k。
func TestAppleLookalikeEmail(t *testing.T) {
	a := setupApple(t)
	for email, want := range map[string]int{"mi\u212ae@example.test": 409, "ok@example.test": 200} {
		if w := a.do(t, "POST", "/api/auth/apple", "", nativeAppleBody(t, a, "sub-"+email, email, testNativeID)); w.Code != want {
			t.Errorf("%q 得到 %d %s", email, w.Code, w.Body)
		}
	}
	if got := testdb.One[string](t, a.db, "SELECT string_agg(email || ' ' || (email_verified_at > 0), ',') FROM users"); got != "ok@example.test true" {
		t.Errorf("建立的帳號 %s", got)
	}
}

// 已經綁定 Apple 的帳號再登入：信箱沒有驗證、轉小寫後才相同、或根本是另一個，都不能算證明。
func TestAppleSignInConfirmsOnlyVerified(t *testing.T) {
	a := setupApple(t)
	testdb.User(t, a.db, "mike")
	testdb.Exec(t, a.db, "UPDATE users SET email = 'mike@example.test', apple_id = 'sub-mike' WHERE id = 'mike'")
	for _, c := range []struct {
		email, verified string
		want            bool
	}{{"mike@example.test", "false", false}, {"mi\u212ae@example.test", "true", false}, {"other@example.test", "true", false}, {"mike@example.test", "true", true}} {
		body, state := nativeAppleBody(t, a, "sub-mike", c.email, testNativeID), decode(t, a.do(t, "GET", "/api/auth/apple/state", "", ""))
		sum := sha256.Sum256([]byte(state["nonce"].(string)))
		token := jwt.NewWithClaims(jwt.SigningMethodRS256, jwt.MapClaims{
			"iss": appleauth.Issuer, "aud": testNativeID, "sub": "sub-mike", "exp": begin.Add(time.Hour).Unix(), "iat": begin.Unix(),
			"email": c.email, "email_verified": c.verified, "nonce": hex.EncodeToString(sum[:]),
		})
		token.Header["kid"] = "stub"
		raw, err := token.SignedString(a.rsaKey)
		if err != nil {
			t.Fatal(err)
		}
		a.assertion = raw
		body["identityToken"], body["state"], body["bindingToken"] = raw, state["state"], state["bindingToken"]
		w := a.do(t, "POST", "/api/auth/apple", "", body)
		if got := testdb.One[bool](t, a.db, "SELECT email_verified_at > 0 FROM users WHERE id = 'mike'"); got != c.want {
			t.Errorf("%q（已驗證=%s）登入 %d，證明過=%v，應為 %v", c.email, c.verified, w.Code, got, c.want)
		}
	}
}
