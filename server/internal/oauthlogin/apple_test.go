package oauthlogin

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func TestAppleState(t *testing.T) {
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	const path = "/api/auth/apple/state"
	w := f.do(t, "GET", path, "", nil)
	body := decode(t, w)
	binding, _ := body["bindingToken"].(string)
	nonce, _ := body["nonce"].(string)
	if len(body) != 3 || len(nonce) != 32 || !strings.HasPrefix(w.Header().Get("Set-Cookie"), "apple_oauth_txn="+binding+"; Path=/; ") || w.Header().Get("Cache-Control") != "no-store" {
		t.Errorf("得到 %v %v", body, w.Header())
	}
	if entry, ok := f.apple.take(body["state"]); !ok || entry.linkFor != "" || entry.nonce != nonce {
		t.Errorf("登入流程 %v %v", entry, ok)
	}
	wantError(t, "綁定要先登入", f.do(t, "GET", path+"?flow=link", "", nil), 401, "未登入")
	body = decode(t, f.do(t, "GET", path+"?flow=link", f.session(t, "u1"), nil))
	if entry, ok := f.apple.take(body["state"]); !ok || entry.linkFor != "u1" {
		t.Errorf("綁定流程 %v %v", entry, ok)
	}
}

func TestVerifyApple(t *testing.T) {
	f := setup(t, nil, nil)
	now := begin.Unix()
	rs256 := fields{"alg": "RS256", "kid": "k1"}
	sign := func(change fields) string { return token(rs256, f.claims("nonce", change)) }
	for name, good := range map[string]string{
		"預設": sign(nil), "aud 是陣列": sign(fields{"aud": []string{clientID, "x"}}), "沒有 iat": sign(fields{"iat": nil}),
		"剛好十分鐘": sign(fields{"iat": now - 600}), "時鐘快一分鐘": sign(fields{"iat": now + 60}),
	} {
		if c, err := f.verifyApple(t.Context(), good, "nonce"); err != nil || c.sub != "apple-1" || c.email != "person@example.test" {
			t.Errorf("%s：%+v %v", name, c, err)
		}
	}

	parts := strings.Split(sign(nil), ".")
	hs := unsigned(fields{"alg": "HS256", "kid": "k1"}, f.claims("nonce", nil))
	mac := hmac.New(sha256.New, signer().N.Bytes())
	mac.Write([]byte(hs))
	for _, c := range []struct {
		name  string
		token any
		want  string
	}{
		{"不是文字", 1.0, "Apple 身分令牌格式錯誤"},
		{"只有兩段", "a.b", "Apple 身分令牌格式錯誤"},
		{"不是 JSON", "a.b.c", "Apple 身分令牌內容無法解析"},
		{"alg none", unsigned(fields{"alg": "none", "kid": "k1"}, f.claims("nonce", nil)) + ".", "不支援的 Apple 簽章演算法：none"},
		{"公開金鑰當 HMAC 金鑰", hs + "." + b64(mac.Sum(nil)), "不支援的 Apple 簽章演算法：HS256"},
		{"沒有 alg", token(fields{"ALG": "RS256", "kid": "k1"}, fields{}), "不支援的 Apple 簽章演算法：unknown"},
		{"沒有 kid", token(fields{"alg": "RS256"}, fields{}), "Apple 身分令牌缺少 kid"},
		{"不認得的 kid", token(fields{"alg": "RS256", "kid": "zz"}, fields{}), "找不到對應的 Apple 簽署金鑰"},
		{"竄改內容", parts[0] + "." + strings.Split(sign(fields{"sub": "attacker"}), ".")[1] + "." + parts[2], "Apple 身分令牌簽章無效"},
		{"沒有簽章", parts[0] + "." + parts[1] + ".", "Apple 身分令牌簽章無效"},
		{"別人簽發", sign(fields{"iss": "https://evil.example"}), "Apple 身分令牌簽發者無效"},
		{"給別的 App", sign(fields{"aud": "com.other"}), "Apple 身分令牌受眾與本 App 不符"},
		{"aud 第一個不是本 App", sign(fields{"aud": []string{"x", clientID}}), "Apple 身分令牌受眾與本 App 不符"},
		{"空的 aud", sign(fields{"aud": []string{}}), "Apple 身分令牌受眾與本 App 不符"},
		{"剛好到期", sign(fields{"exp": now}), "Apple 身分令牌已過期"},
		{"沒有 exp", sign(fields{"exp": nil}), "Apple 身分令牌已過期"},
		{"exp 是文字", sign(fields{"exp": "9999999999"}), "Apple 身分令牌已過期"},
		{"簽發太久", sign(fields{"iat": now - 601}), "Apple 身分令牌已過期"},
		{"未來簽發", sign(fields{"iat": now + 61}), "Apple 身分令牌簽發時間無效"},
		{"nonce 不符", sign(fields{"nonce": "other"}), "Apple 身分令牌 nonce 不符"},
		{"沒有 nonce", sign(fields{"nonce": nil}), "Apple 身分令牌 nonce 不符"},
		{"沒有 sub", sign(fields{"sub": nil}), "Apple 身分令牌缺少使用者識別碼"},
	} {
		if got, err := f.verifyApple(t.Context(), c.token, "nonce"); err == nil || err.Error() != c.want {
			t.Errorf("%s：%+v %v，應為 %s", c.name, got, err, c.want)
		}
	}
	if _, err := setup(t, f.db, map[string]string{"APPLE_CLIENT_ID": ""}).verifyApple(t.Context(), "", "n"); err == nil || !strings.Contains(err.Error(), "APPLE_CLIENT_ID") {
		t.Errorf("沒有設定時應拒絕：%v", err)
	}
}

func TestAppleEmail(t *testing.T) {
	for _, c := range []struct {
		claims fields
		want   string
	}{
		{fields{"email": "U@example.com", "email_verified": true}, "u@example.com"},
		{fields{"email": "u@example.com", "emailVerified": "true"}, "u@example.com"},
		{fields{"email": "u@example.com", "emailVerified": false}, ""},
		{fields{"email": "u@example.com", "email_verified": "false", "emailVerified": true}, ""},
		{fields{"email": "u@example.com"}, ""}, {fields{}, ""},
	} {
		if got := appleEmail(c.claims); got != c.want {
			t.Errorf("%v 得到 %q", c.claims, got)
		}
	}
}

func TestJWKSRefetch(t *testing.T) {
	now, calls := begin, 0
	keys, failure := []jwk{{KID: "old"}}, error(nil)
	c := &jwks{now: func() time.Time { return now }, fetch: func(context.Context) ([]jwk, error) { calls++; return keys, failure }}
	find := func(kid string, want bool, wantCalls int) {
		t.Helper()
		if _, ok, err := c.find(t.Context(), kid); err != nil || ok != want || calls != wantCalls {
			t.Errorf("%s：找到=%v 連線 %d 次 %v，應為 %v、%d 次", kid, ok, calls, err, want, wantCalls)
		}
	}
	find("old", true, 1)
	find("old", true, 1)
	for range 50 {
		find("fake", false, 1) // 剛抓過，不再連線
	}
	keys = append(keys, jwk{KID: "new"})
	now = now.Add(jwksRefetch)
	find("new", true, 2) // Apple 換了金鑰，不必等一小時
	for range 50 {
		find("fake", false, 2)
	}
	now = now.Add(jwksRefetch)
	failure = errFetch
	if _, _, err := c.find(t.Context(), "fake"); !errors.Is(err, errFetch) || calls != 3 {
		t.Errorf("%v，連線 %d 次", err, calls)
	}
	find("fake", false, 3) // 重抓失敗也算一次
	find("old", true, 3)   // 已有的金鑰不受影響
	failure = nil
	now = now.Add(jwksTTL)
	find("old", true, 4) // 到期

	// 同時需要重抓時共用一次連線。
	now = now.Add(jwksTTL)
	release := make(chan struct{})
	c.fetch = func(context.Context) ([]jwk, error) { calls++; <-release; return keys, nil }
	var done sync.WaitGroup
	for range 20 {
		done.Go(func() {
			if _, ok, err := c.find(context.Background(), "old"); !ok || err != nil {
				t.Errorf("%v %v", ok, err)
			}
		})
	}
	time.Sleep(20 * time.Millisecond)
	close(release)
	done.Wait()
	if calls != 5 {
		t.Errorf("應只連線一次，現在共 %d 次", calls)
	}
}

func (f *fixture) appleSignIn(t *testing.T, change fields, claims fields) *httptest.ResponseRecorder {
	t.Helper()
	body := f.appleBody("", claims)
	for k, v := range change {
		body[k] = v
	}
	return f.do(t, "POST", "/api/auth/apple", "", body)
}

func TestAppleLogin(t *testing.T) {
	f := setup(t, nil, nil)
	ready(t, f.db)
	for _, c := range []struct {
		name           string
		change, claims fields
		status         int
		message        string
		failure        string
	}{
		{"沒有令牌", fields{"identityToken": ""}, nil, 400, "invalid_identity_token", ""},
		{"沒有 state", fields{"state": nil}, nil, 400, "state_mismatch", ""},
		{"binding 不符", fields{"bindingToken": "x"}, nil, 400, "state_mismatch", "apple  binding_mismatch"},
		{"沒有真人驗證", fields{"turnstileToken": ""}, nil, 403, "請先完成真人驗證", "apple  turnstile_failed"},
		{"別次登入的 nonce", nil, fields{"nonce": "other"}, 401, "Apple 身分令牌 nonce 不符", "apple  invalid_identity_token"},
		{"隱藏信箱", nil, fields{"email": nil}, 403, "電子郵件格式不正確", ""},
		{"信箱沒有驗證", nil, fields{"email_verified": false}, 403, "電子郵件格式不正確", ""},
	} {
		wantError(t, c.name, f.appleSignIn(t, c.change, c.claims), c.status, c.message)
		if got := lastFailure(t, f.db); got != c.failure {
			t.Errorf("%s：失敗紀錄 %q，應為 %q", c.name, got, c.failure)
		}
	}
	if n := count(t, f.db, "users"); n != 0 {
		t.Fatalf("被拒絕的登入不能建立帳號：%d", n)
	}

	user, _ := decode(t, f.appleSignIn(t, nil, nil))["user"].(fields)
	if user["email"] != "person@example.test" || user["displayName"] != "person" || user["appleLinked"] != true || user["isSuperAdmin"] != true {
		t.Errorf("第一次登入 %v", user)
	}
	// 之後以 sub 辨識，信箱換了也是同一個人。還沒自己取名時用 Apple 提供的姓名。
	user, _ = decode(t, f.appleSignIn(t, fields{"fullName": " 林小華 "}, fields{"email": "new@example.test"}))["user"].(fields)
	if user["email"] != "person@example.test" || user["displayName"] != "林小華" || count(t, f.db, "users") != 1 {
		t.Errorf("第二次登入 %v", user)
	}
	user, _ = decode(t, f.appleSignIn(t, fields{"fullName": "別的名字"}, nil))["user"].(fields)
	if user["displayName"] != "林小華" {
		t.Errorf("不能蓋掉自己取的名字 %v", user)
	}

	// 信箱已有帳號時不合併。
	w := f.appleSignIn(t, nil, fields{"sub": "apple-2"})
	want := `{"error":"此 Email 已存在其他登入方式的帳號。請改用原登入方式，或在 App 內以原帳號身分綁定 Apple 登入。","code":"email_already_registered"}`
	if w.Code != 409 || w.Body.String() != want {
		t.Errorf("得到 %d %s", w.Code, w.Body)
	}
	if got := lastFailure(t, f.db); got != "apple person@example.test email_already_registered" {
		t.Errorf("失敗紀錄 %q", got)
	}
	testdb.Exec(t, f.db, "UPDATE users SET is_active = NULL")
	wantError(t, "停用的帳號", f.appleSignIn(t, nil, nil), 403, "帳號已停用，請聯繫管理員")

	f.keys.fetchedAt = time.Time{}
	f.provider.answer(func(r *http.Request) (int, string, bool) { return 503, "", r.URL.Host == "appleid.apple.com" })
	wantError(t, "Apple 沒有回應", f.appleSignIn(t, nil, nil), 401, "無法取得 Apple 公開金鑰：Apple JWKS fetch failed: 503")
}

func TestLinkApple(t *testing.T) {
	const path = "/api/account/link-apple"
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	testdb.User(t, f.db, "u2")
	u1, u2 := f.session(t, "u1"), f.session(t, "u2")
	wantError(t, "沒有登入", f.do(t, "POST", path, "", nil), 401, "未登入")
	wantError(t, "沒有令牌", f.do(t, "POST", path, u1, fields{"state": "x"}), 400, "缺少 Apple 身分憑證")
	wrong := f.appleBody("u1", nil)
	wrong["bindingToken"] = "wrong"
	for name, body := range map[string]fields{
		"state 不存在": {"identityToken": "x", "state": strings.Repeat("n", 32)}, "binding 不符": wrong,
		"別人的 state": f.appleBody("u2", nil), "登入流程的 state": f.appleBody("", nil),
	} {
		wantError(t, name, f.do(t, "POST", path, u1, body), 400, "state_mismatch")
	}
	wantError(t, "nonce 不符", f.do(t, "POST", path, u1, f.appleBody("u1", fields{"nonce": "x"})), 401, "Apple 身分令牌 nonce 不符")
	w := f.do(t, "POST", path, u1, f.appleBody("u1", nil))
	if w.Code != 200 || w.Body.String() != `{"success":true,"appleEmail":"person@example.test","appleId":"apple-1"}` {
		t.Errorf("得到 %d %s", w.Code, w.Body)
	}
	wantError(t, "已被綁定", f.do(t, "POST", path, u2, f.appleBody("u2", nil)), 400, "此 Apple 帳號已被其他使用者綁定")
	if got := testdb.One[string](t, f.db, "SELECT string_agg(apple_id, ',' ORDER BY id) FROM users"); got != "apple-1," {
		t.Errorf("綁定結果 %q", got)
	}
}

// Apple 換新公開金鑰後，不必等快取到期就能登入。
func TestAppleKeyRotation(t *testing.T) {
	f := setup(t, nil, nil)
	ready(t, f.db)
	decode(t, f.appleSignIn(t, nil, nil))
	f.provider.kids = []string{"k1", "k2"}
	f.now.Add(jwksRefetch.Milliseconds())
	key, entry := f.apple.issue("")
	w := f.do(t, "POST", "/api/auth/apple", "", fields{
		"identityToken": token(fields{"alg": "RS256", "kid": "k2"}, f.claims(entry.nonce, nil)),
		"state":         key, "bindingToken": entry.binding, "turnstileToken": "human",
	})
	if w.Code != 200 {
		t.Errorf("得到 %d %s", w.Code, w.Body)
	}
	for range 5 { // 假的 kid 不能讓伺服器一直連外
		key, entry = f.apple.issue("")
		wantError(t, "假的 kid", f.do(t, "POST", "/api/auth/apple", "", fields{
			"identityToken": token(fields{"alg": "RS256", "kid": "fake"}, f.claims(entry.nonce, nil)),
			"state":         key, "bindingToken": entry.binding, "turnstileToken": "human",
		}), 401, "找不到對應的 Apple 簽署金鑰")
	}
	if n := f.provider.count("appleid.apple.com/auth/keys"); n != 2 {
		t.Errorf("應只取得兩次公開金鑰，實際 %d 次", n)
	}
}

// 成功、被拒絕、連線失敗與資料庫錯誤的紀錄，都不能出現權杖、授權碼、密鑰或信箱。
func TestLogsHaveNoSecrets(t *testing.T) {
	f := setup(t, nil, nil)
	ready(t, f.db)
	testdb.User(t, f.db, "u1")
	const code, credential = "code-very-secret", "credential-very-secret"
	f.provider.profiles[code] = person("g1", "private@example.test", true)
	f.provider.tokens[credential] = fields{"aud": "google-client", "sub": "g1"}
	cookie, tokens := f.session(t, "u1"), []string{}
	run := func() {
		google, apple, link := f.googleBody(code), f.appleBody("", fields{"email": "private@example.test"}), f.appleBody("u1", nil)
		for _, body := range []fields{google, apple, link} {
			for _, name := range []string{"identityToken", "bindingToken", "state"} {
				if v, ok := body[name].(string); ok {
					tokens = append(tokens, v)
				}
			}
		}
		f.do(t, "POST", "/api/auth/google", "", google)
		f.do(t, "POST", "/api/auth/apple", "", apple)
		f.do(t, "POST", "/api/account/link-apple", cookie, link)
		f.do(t, "POST", "/api/account/link-google", cookie, fields{"credential": credential})
	}
	run()
	f.provider.answer(func(*http.Request) (int, string, bool) { return 0, "", true })
	run()
	f.provider.answer(func(*http.Request) (int, string, bool) { return 200, "<html>" + code, true })
	run()
	f.provider.answer(nil)
	testdb.Exec(t, f.db, "ALTER TABLE users ADD CONSTRAINT broken CHECK (google_id = '' AND apple_id = '') NOT VALID")
	run()
	log := f.log.String()
	if !strings.Contains(log, "第三方登入服務連線失敗") || !strings.Contains(log, "broken") {
		t.Fatal("測試沒有走到會寫紀錄的地方：" + log)
	}
	for _, secret := range append(tokens, code, credential, "at-"+code, "private@example.test", "secret-not-real", "turnstile-not-real") {
		if strings.Contains(log, secret) {
			t.Errorf("紀錄出現不該有的內容：%.20s…", secret)
		}
	}
}
