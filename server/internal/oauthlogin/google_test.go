package oauthlogin

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func person(id, email string, verified any) fields {
	p := fields{"sub": id, "email": email, "name": "王小明", "picture": "https://img.example/p.png"}
	if verified != nil {
		p["email_verified"] = verified
	}
	return p
}

func TestGoogleState(t *testing.T) {
	f := setup(t, nil, nil)
	w := f.do(t, "GET", "/api/auth/google/state", "", nil)
	body := decode(t, w)
	binding, _ := body["bindingToken"].(string)
	key, _ := body["state"].(string)
	want := "google_oauth_txn=" + binding + "; Path=/; Expires=Wed, 23 Dec 2026 07:10:00 GMT; Max-Age=600; HttpOnly; Secure; SameSite=Lax"
	if len(body) != 2 || len(key) != 32 || len(binding) != 48 || w.Header().Get("Set-Cookie") != want || w.Header().Get("Cache-Control") != "no-store" {
		t.Errorf("得到 %v %v", body, w.Header())
	}
}

func TestStateSingleUse(t *testing.T) {
	now := begin
	s := newStates(func() time.Time { return now })
	key, entry := s.issue()
	if got, ok := s.take(key); !ok || got != entry {
		t.Errorf("第一次應成功：%v %v", got, ok)
	}
	if _, ok := s.take(key); ok {
		t.Error("同一個 state 不能用兩次")
	}
	key, _ = s.issue()
	now = now.Add(stateTTL)
	if _, ok := s.take(key); !ok {
		t.Error("剛好十分鐘仍有效")
	}
	key, _ = s.issue()
	now = now.Add(stateTTL + time.Millisecond)
	if _, ok := s.take(key); ok {
		t.Error("超過十分鐘應失效")
	}
	for _, bad := range []any{nil, 1.0, "", "short", strings.Repeat("x", 500), strings.Repeat("a", 64)} {
		if _, ok := s.take(bad); ok {
			t.Errorf("%v 不應通過", bad)
		}
	}
	for range maxStates + 5 {
		s.issue()
	}
	if n := s.login.Len(); n != maxStates {
		t.Errorf("state 應有數量上限，現在有 %d 筆", n)
	}
	if (state{}).boundTo("") {
		t.Error("空的 binding 不能通過")
	}
}

func TestAllowedRedirect(t *testing.T) {
	prod := config.FromMap(map[string]string{"NODE_ENV": "production", "APP_URL": site, "GOOGLE_OAUTH_REDIRECT_URIS": " https://other.example/cb , "})
	dev := config.FromMap(map[string]string{"NODE_ENV": "development", "PORT": "4000"})
	for _, c := range []struct {
		env  config.Env
		uri  string
		want bool
	}{
		{prod, site, true}, {prod, site + "/", true}, {prod, callback, true}, {prod, callback + "/", true},
		{prod, "https://other.example/cb/", true}, {prod, "", false}, {prod, "/", false}, {prod, site + "//", true},
		{prod, "http://localhost:3000", false}, {prod, site + ".evil.example", false}, {prod, callback + "/x", false},
		{dev, "http://localhost:4000/", true}, {dev, "http://localhost:3000", false},
	} {
		if got := allowedRedirect(c.env, c.uri); got != c.want {
			t.Errorf("%q 得到 %v", c.uri, got)
		}
	}
}

func TestGoogleRejects(t *testing.T) {
	f := setup(t, nil, map[string]string{"CLOUDFLARE_TURNSTILE_SITE_KEY": "site"})
	ready(t, f.db)
	f.provider.profiles["good"] = person("g1", "person@example.test", true)
	send := func(change fields, cookie string) *httptest.ResponseRecorder {
		body := f.googleBody("good")
		body["turnstileToken"] = "human"
		for k, v := range change {
			body[k] = v
		}
		return f.do(t, "POST", "/api/auth/google", cookie, body)
	}
	other, _ := f.google.issue()
	for _, c := range []struct {
		name    string
		change  fields
		cookie  string
		status  int
		message string
		failure string
	}{
		{"沒有授權碼", fields{"code": "", "redirect_uri": "bad"}, "", 400, "invalid_code", ""},
		{"轉址不在清單", fields{"redirect_uri": "https://evil.example"}, "", 400, "invalid_redirect_uri", "google  invalid_redirect_uri"},
		{"沒有真人驗證", fields{"turnstileToken": ""}, "", 403, "請先完成真人驗證", "google  turnstile_failed"},
		{"真人驗證失敗", fields{"turnstileToken": "bot"}, "", 403, "真人驗證失敗，請重新確認", "google  turnstile_failed"},
		{"沒有 state", fields{"state": nil}, "", 400, "state_mismatch", ""},
		{"state 不存在", fields{"state": strings.Repeat("n", 32)}, "", 400, "state_mismatch", ""},
		{"別人的 state", fields{"state": other}, "", 400, "state_mismatch", "google  binding_mismatch"},
		{"沒有 binding", fields{"bindingToken": nil}, "", 400, "state_mismatch", "google  binding_mismatch"},
		{"Cookie 是別人的", fields{"bindingToken": ""}, "google_oauth_txn=" + strings.Repeat("a", 48), 400, "state_mismatch", "google  binding_mismatch"},
		{"授權碼無效", fields{"code": "bad"}, "", 401, "Google 授權碼交換失敗：Bad Request", ""},
	} {
		wantError(t, c.name, send(c.change, c.cookie), c.status, c.message)
		if got := lastFailure(t, f.db); got != c.failure {
			t.Errorf("%s：失敗紀錄 %q，應為 %q", c.name, got, c.failure)
		}
	}
	if _, ok := f.google.take(other); ok {
		t.Error("binding 不符時 state 也要作廢")
	}
	if n := count(t, f.db, "users"); n != 0 {
		t.Errorf("被拒絕的登入不能建立帳號，現在有 %d 個", n)
	}

	// 瀏覽器把 binding 放在 Cookie，本文沒有。
	key, entry := f.google.issue()
	if w := send(fields{"state": key, "bindingToken": nil}, "google_oauth_txn="+entry.binding); w.Code != 200 {
		t.Errorf("Cookie 裡的 binding 應可使用：%d %s", w.Code, w.Body)
	}
	for name, message := range map[string]string{"GOOGLE_CLIENT_ID": "Google SSO 未設定", "GOOGLE_CLIENT_SECRET": "Google SSO 需設定 GOOGLE_CLIENT_SECRET"} {
		wantError(t, name, setup(t, f.db, map[string]string{name: ""}).googleSignIn(t, "good"), 400, message)
	}
}

func TestGoogleRegister(t *testing.T) {
	f := setup(t, nil, nil)
	f.provider.profiles["a"] = person("g1", " Person@Example.test ", true)
	f.provider.profiles["b"] = person("g2", "other@example.test", nil)
	testdb.Exec(t, f.db, "DELETE FROM system_bootstrap")
	wantError(t, "還沒完成首次設定", f.googleSignIn(t, "a"), 403, "系統初始化尚未完成，請先由管理員完成部署初始化後再註冊")
	if n := count(t, f.db, "users"); n != 0 {
		t.Fatalf("不應建立帳號：%d", n)
	}

	ready(t, f.db)
	w := f.googleSignIn(t, "a")
	body := decode(t, w)
	id := testdb.One[string](t, f.db, "SELECT id FROM users")
	wantUser := fields{"id": id, "email": "person@example.test", "displayName": "王小明", "isAdmin": true, "adminRole": "super", "isSuperAdmin": true,
		"themeMode": "system", "hasPassword": false, "googleLinked": true, "appleLinked": false, "avatarUrl": "https://img.example/p.png"}
	if got, want := fmt.Sprint(body["user"]), fmt.Sprint(wantUser); got != want {
		t.Errorf("使用者\n%s\n應為\n%s", got, want)
	}
	login, _ := body["currentLogin"].(fields)
	if len(body) != 2 || login["loginMethod"] != "google" || login["isAdminLogin"] != true {
		t.Errorf("登入紀錄 %v", login)
	}
	cookies := w.Header().Values("Set-Cookie")
	if len(cookies) != 2 || cookies[0] != "google_oauth_txn=; Path=/; Expires=Thu, 01 Jan 1970 00:00:00 GMT" ||
		!strings.HasPrefix(cookies[1], "authToken=") || !strings.HasSuffix(cookies[1], "; Max-Age=604800; HttpOnly; Secure; SameSite=Strict") {
		t.Errorf("Cookie %q", cookies)
	}
	row := testdb.One[string](t, f.db, `SELECT concat_ws('|', left(password_hash, 9), created_at, role, timezone, google_id, google_sub, line_id, apple_id,
		has_password, token_version, passkey_credentials, updated_at, is_active, admin_role) FROM users`)
	if row != "disabled:|2026-12-23|user|Asia/Taipei|g1||||0|0|[]|0|1|super" {
		t.Errorf("使用者資料列 %s", row)
	}
	if count(t, f.db, "login_sessions WHERE user_id = $1", id) != 1 || count(t, f.db, "accounts WHERE user_id = $1", id) != 1 ||
		count(t, f.db, "login_attempt_logs WHERE is_success = 1") != 1 || count(t, f.db, "login_audit_logs") != 1 {
		t.Error("工作階段、預設帳戶或登入紀錄不正確")
	}

	// 沒有驗證的信箱可能是別人的，不能拿來註冊。
	wantError(t, "信箱沒有驗證", f.googleSignIn(t, "b"), 403, "這個 Google 帳號的 Email 還沒有驗證，請先到 Google 完成驗證")
	// 第二個人不是管理員，也不能留下 super。
	f.provider.profiles["b"] = person("g2", "other@example.test", "true")
	decode(t, f.googleSignIn(t, "b"))
	if got := testdb.One[string](t, f.db, "SELECT is_admin || admin_role FROM users WHERE google_id = 'g2'"); got != "0" {
		t.Errorf("第二個人的權限 %q", got)
	}

	f.provider.profiles["c"] = person("g3", "third@example.test", true)
	testdb.Exec(t, f.db, "UPDATE system_settings SET public_registration = 0")
	wantError(t, "關閉註冊", f.googleSignIn(t, "c"), 403, "目前已關閉第三方服務註冊，請聯絡管理員開放第三方登入")
	testdb.Exec(t, f.db, "UPDATE system_settings SET allowed_registration_emails = 'x@example.test'")
	wantError(t, "不在允許清單", f.googleSignIn(t, "c"), 403, "此 Email 未被管理員允許註冊")
	if n := count(t, f.db, "users"); n != 2 {
		t.Errorf("被拒絕時不應建立帳號，現在有 %d 個", n)
	}
	decode(t, f.googleSignIn(t, "a")) // 既有帳號不受註冊設定影響
}

// App 重新確認身分時選到別的 Google 帳號：不建立帳號，也不登入別人。
func TestGoogleSameUser(t *testing.T) {
	f := setup(t, nil, nil)
	ready(t, f.db)
	f.provider.profiles["mine"] = person("g1", "person@example.test", true)
	f.provider.profiles["new"] = person("g2", "new@example.test", true)
	f.provider.profiles["friend"] = person("g3", "friend@example.test", true)
	decode(t, f.googleSignIn(t, "mine"))
	decode(t, f.googleSignIn(t, "friend"))
	id := testdb.One[string](t, f.db, "SELECT id FROM users WHERE google_id = 'g1'")
	again := func(code string) *httptest.ResponseRecorder {
		body := f.googleBody(code)
		body["sameUser"] = id
		return f.do(t, "POST", "/api/auth/google", "", body)
	}
	lastFailure(t, f.db)
	sessions := count(t, f.db, "login_sessions")
	for code, email := range map[string]string{"new": "new@example.test", "friend": "friend@example.test"} {
		w := again(code)
		if w.Code != 409 || w.Body.String() != `{"error":"這個 Google 帳號不是現在登入的帳號","code":"other_account"}` || w.Header().Get("Set-Cookie") != "" {
			t.Errorf("%s：得到 %d %s", code, w.Code, w.Body)
		}
		if got := lastFailure(t, f.db); got != "google "+email+" other_account" {
			t.Errorf("%s：失敗紀錄 %q", code, got)
		}
	}
	if users, now := count(t, f.db, "users"), count(t, f.db, "login_sessions"); users != 2 || now != sessions {
		t.Errorf("不應多出帳號或登入：%d 個帳號、%d 個登入（原本 %d）", users, now, sessions)
	}
	if user, _ := decode(t, again("mine"))["user"].(fields); user["id"] != id {
		t.Errorf("同一個人應該可以重新確認：%v", user)
	}
}

// 只有 Google 保證已驗證的信箱才能找到既有帳號。
func TestGoogleEmailMatch(t *testing.T) {
	for _, c := range []struct {
		name     string
		verified any
		allowed  bool
	}{
		{"布林 true", true, true}, {"文字 true", "true", true},
		{"布林 false", false, false}, {"文字 false", "false", false}, {"數字", 1, false}, {"沒有這個欄位", nil, false},
	} {
		t.Run(c.name, func(t *testing.T) {
			f := setup(t, nil, nil)
			ready(t, f.db)
			testdb.User(t, f.db, "owner")
			testdb.Exec(t, f.db, "UPDATE users SET has_password = 1")
			f.provider.profiles["code"] = person("g-new", "OWNER@example.test", c.verified)
			w := f.googleSignIn(t, "code")
			googleID := testdb.One[string](t, f.db, "SELECT google_id FROM users")
			if !c.allowed {
				wantError(t, "信箱沒有驗證", w, 403, msgUnverified)
				if got := lastFailure(t, f.db); got != "google owner@example.test email_unverified" {
					t.Errorf("失敗紀錄 %q", got)
				}
				if googleID != "" || count(t, f.db, "login_sessions") != 0 {
					t.Error("不能綁定或登入")
				}
				return
			}
			body := decode(t, w)
			user, _ := body["user"].(fields)
			if user["id"] != "owner" || user["googleLinked"] != true || googleID != "g-new" || count(t, f.db, "users") != 1 {
				t.Errorf("應登入既有帳號並綁定：%v", body)
			}
			if got := testdb.One[string](t, f.db, "SELECT has_password || display_name || avatar_url FROM users"); got != "0王小明https://img.example/p.png" {
				t.Errorf("既有帳號應更新：%s", got)
			}
		})
	}
}

func TestGoogleLinkedUser(t *testing.T) {
	f := setup(t, nil, nil)
	ready(t, f.db)
	testdb.User(t, f.db, "owner")
	testdb.Exec(t, f.db, "UPDATE users SET google_id = 'g1', display_name = '自己取的名字', avatar_url = 'old', token_version = 3")
	// 已綁定的人以 google_id 辨識，信箱有沒有驗證、有沒有換都不影響。
	f.provider.profiles["same"] = person("g1", "changed@example.test", false)
	user, _ := decode(t, f.googleSignIn(t, "same"))["user"].(fields)
	if user["id"] != "owner" || user["displayName"] != "自己取的名字" || user["email"] != "owner@example.test" || user["avatarUrl"] != "https://img.example/p.png" {
		t.Errorf("得到 %v", user)
	}
	testdb.Exec(t, f.db, "UPDATE users SET is_active = 0")
	testdb.Exec(t, f.db, "DELETE FROM login_sessions")
	wantError(t, "停用的帳號", f.googleSignIn(t, "same"), 403, "帳號已停用，請聯繫管理員")
	if got := lastFailure(t, f.db); got != "google owner@example.test account_disabled" || count(t, f.db, "login_sessions") != 0 {
		t.Errorf("失敗紀錄 %q", got)
	}
}

const mismatchReply = `{"error":"這個信箱的帳號已連結另一個 Google 帳號，請用原本的 Google 帳號或 Passkey 登入，再到「帳號設定」更換。","code":"google_account_mismatch"}`

// 信箱相同但不是原本連結的 Google 帳號時不能登入。用 Passkey 登入解除綁定之後，新的 Google 帳號就能連結。
func TestGoogleMismatch(t *testing.T) {
	f := setup(t, nil, nil)
	ready(t, f.db)
	testdb.User(t, f.db, "owner")
	testdb.Exec(t, f.db, "UPDATE users SET google_id = 'g1', display_name = '自己取的名字', avatar_url = 'old', has_password = 1")
	testdb.Exec(t, f.db, "INSERT INTO passkey_credentials (credential_id, user_id, public_key, algorithm, created_at) VALUES ('p', 'owner', 'k', 'ES256', '2026-12-24')")
	f.provider.profiles["another"] = person("g2", "Owner@example.test", true)
	w := f.googleSignIn(t, "another")
	if w.Code != 409 || w.Body.String() != mismatchReply || w.Header().Get("Set-Cookie") != "" {
		t.Errorf("得到 %d %s %v", w.Code, w.Body, w.Header())
	}
	if got := lastFailure(t, f.db); got != "google owner@example.test google_account_mismatch" {
		t.Errorf("失敗紀錄 %q", got)
	}
	if got := testdb.One[string](t, f.db, "SELECT concat_ws('|', google_id, display_name, avatar_url, has_password) FROM users"); got != "g1|自己取的名字|old|1" ||
		count(t, f.db, "login_sessions") != 0 || count(t, f.db, "login_audit_logs") != 0 {
		t.Errorf("被拒絕時不能改資料或登入：%s", got)
	}
	// 信箱沒有驗證時不透露帳號連結了什麼。
	f.provider.profiles["unverified"] = person("g2", "owner@example.test", false)
	wantError(t, "信箱沒有驗證", f.googleSignIn(t, "unverified"), 403, msgUnverified)

	if w := f.do(t, "DELETE", "/api/account/settings/google", f.session(t, "owner"), nil); w.Code != 200 {
		t.Fatalf("解除綁定得到 %d %s", w.Code, w.Body)
	}
	user, _ := decode(t, f.googleSignIn(t, "another"))["user"].(fields)
	if user["id"] != "owner" || testdb.One[string](t, f.db, "SELECT google_id FROM users") != "g2" {
		t.Errorf("更換後得到 %v", user)
	}
	f.provider.profiles["old"] = person("g1", "owner@example.test", true)
	if w := f.googleSignIn(t, "old"); w.Code != 409 {
		t.Errorf("換掉的 Google 帳號不能再登入：%d %s", w.Code, w.Body)
	}
}

func TestGoogleExchangeRequiresSuccessfulReplies(t *testing.T) {
	const tokens = `{"id_token":"id","access_token":"access"}`
	for _, c := range []struct {
		name, tokenBody string
		infoStatus      int
		wantProfile     bool
	}{
		{"兩步都成功", tokens, 200, true},
		{"沒有存取權杖", `{"id_token":"id"}`, 200, false},
		{"權杖型別不符", `{"id_token":true,"access_token":"access"}`, 200, false},
		{"拒絕提供資料", tokens, 403, false},
		{"服務發生錯誤", tokens, 500, false},
	} {
		p := &provider{}
		p.answer(func(r *http.Request) (int, string, bool) {
			if r.URL.String() == googleTokenURL {
				return 200, c.tokenBody, true
			}
			if r.URL.String() != googleUserinfoURL || c.tokenBody != tokens {
				t.Errorf("%s：不應索取個人資料", c.name)
			}
			return c.infoStatus, `{"sub":"g1","email":"u1@example.test","email_verified":true}`, true
		})
		s := &Service{d: &core.Deps{Env: config.FromMap(nil), HTTP: &http.Client{Transport: p}}}
		profile, err := s.exchange(t.Context(), "code", callback)
		if (err == nil) != c.wantProfile || (profile.id == "g1") != c.wantProfile {
			t.Errorf("%s：取得身分=%v，錯誤=%v", c.name, profile.id != "", err)
		}
	}
}

func TestGoogleUpstream(t *testing.T) {
	f := setup(t, nil, nil)
	ready(t, f.db)
	f.provider.profiles["a"] = person("g1", "", true)
	wantError(t, "沒有信箱", f.googleSignIn(t, "a"), 400, "無法取得 Google 帳號 Email")
	f.provider.profiles["a"] = person("", "a@example.test", true)
	wantError(t, "沒有 sub", f.googleSignIn(t, "a"), 400, "無法取得 Google 帳號 Email")

	// 第一種寫法失敗時，換成結尾斜線相反的寫法再試。
	f.provider.profiles["a"] = person("g1", "a@example.test", true)
	f.provider.forms = nil
	body := f.googleBody("a")
	body["redirect_uri"] = callback + "/"
	if w := f.do(t, "POST", "/api/auth/google", "", body); w.Code != 200 || len(f.provider.forms) != 2 {
		t.Errorf("得到 %d %s，送出 %d 次", w.Code, w.Body, len(f.provider.forms))
	}
	for _, c := range []struct {
		status        int
		body, message string
	}{{0, "", "fetch failed"}, {200, "<html>", "回應格式不正確"}} {
		f.provider.answer(func(*http.Request) (int, string, bool) { return c.status, c.body, true })
		wantError(t, c.message, f.googleSignIn(t, "a"), 500, "Google 登入失敗："+c.message)
	}
	if strings.Contains(f.log.String(), "google-secret-not-real") {
		t.Error("紀錄不能出現用戶端密鑰")
	}
}

func TestLinkGoogle(t *testing.T) {
	const path = "/api/account/link-google"
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	testdb.User(t, f.db, "u2")
	u1, u2 := f.session(t, "u1"), f.session(t, "u2")
	info := func(change fields) fields {
		out := fields{"aud": "google-client", "sub": "g1", "email": "Me@Example.test", "email_verified": "true", "picture": "p", "iss": "https://accounts.google.com", "exp": fmt.Sprint(begin.Unix() + 60)}
		for k, v := range change {
			out[k] = v
		}
		return out
	}
	f.provider.tokens = map[string]fields{
		"good +/&": info(nil), "aud": info(fields{"aud": "other"}), "iss": info(fields{"iss": "https://evil.example"}),
		"exp": info(fields{"exp": fmt.Sprint(begin.Unix())}), "sub": info(fields{"sub": ""}), "unverified": info(fields{"email_verified": nil}),
	}
	wantError(t, "沒有登入", f.do(t, "POST", path, "", nil), 401, "未登入")
	wantError(t, "沒有憑證", f.do(t, "POST", path, u1, fields{}), 400, "缺少 Google 憑證")
	for credential, message := range map[string]string{"unknown": "Google 憑證驗證失敗", "aud": "Google 憑證 audience 不符",
		"iss": "Google 憑證驗證失敗", "exp": "Google 憑證驗證失敗", "sub": "Google 憑證驗證失敗"} {
		wantError(t, credential, f.do(t, "POST", path, u1, fields{"credential": credential}), 401, message)
	}
	wantError(t, "信箱沒有驗證", f.do(t, "POST", path, u1, fields{"credential": "unverified"}), 403, msgUnverified)
	w := f.do(t, "POST", path, u1, fields{"credential": "good +/&"})
	if w.Code != 200 || w.Body.String() != `{"success":true,"googleEmail":"me@example.test","avatarUrl":"p"}` {
		t.Errorf("得到 %d %s", w.Code, w.Body)
	}
	if got := testdb.One[string](t, f.db, "SELECT google_id || avatar_url FROM users WHERE id = 'u1'"); got != "g1p" {
		t.Errorf("綁定結果 %s", got)
	}
	wantError(t, "已被綁定", f.do(t, "POST", path, u2, fields{"credential": "good +/&"}), 400, "此 Google 帳號已被其他使用者綁定")

	f.provider.answer(func(*http.Request) (int, string, bool) { return 0, "", true })
	wantError(t, "連線失敗", f.do(t, "POST", path, u1, fields{"credential": "secret-credential"}), 500, "綁定失敗：fetch failed")
	if strings.Contains(f.log.String(), "secret-credential") {
		t.Error("紀錄不能出現使用者的憑證")
	}
	wantError(t, "未設定", setup(t, f.db, map[string]string{"GOOGLE_CLIENT_ID": ""}).do(t, "POST", path, u1, fields{"credential": "x"}), 400, "Google SSO 未設定")
}

func TestUnlink(t *testing.T) {
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	cookie := f.session(t, "u1")
	const missing = "尚未綁定 Google 帳號"
	for _, c := range []struct{ method, path, success string }{
		{"POST", "/api/account/unlink-google", `{"success":true}`}, {"DELETE", "/api/account/settings/google", `{"ok":true}`},
	} {
		testdb.Exec(t, f.db, "UPDATE users SET google_id = '', apple_id = 'a'")
		testdb.Exec(t, f.db, "DELETE FROM passkey_credentials")
		wantError(t, c.path+" 沒有登入", f.do(t, c.method, c.path, "", nil), 401, "未登入")
		wantError(t, c.path+" 沒有綁定", f.do(t, c.method, c.path, cookie, nil), 400, missing)
		testdb.Exec(t, f.db, "UPDATE users SET google_id = 'g'")
		wantError(t, c.path+" 只剩 Apple", f.do(t, c.method, c.path, cookie, nil), 400, "至少保留一種有效的 Google 或 Passkey 登入方式")
		testdb.Exec(t, f.db, "INSERT INTO passkey_credentials (credential_id, user_id, public_key, algorithm, created_at) VALUES ('p', 'u1', 'k', 'ES256', '2026-12-24')")
		w := f.do(t, c.method, c.path, cookie, nil)
		if w.Code != 200 || w.Body.String() != c.success || testdb.One[string](t, f.db, "SELECT google_id FROM users") != "" {
			t.Errorf("%s：得到 %d %s", c.path, w.Code, w.Body)
		}
	}

	// Apple 不算登入方式，只剩它也可以解除。
	const path = "/api/account/unlink-apple"
	testdb.Exec(t, f.db, "DELETE FROM passkey_credentials")
	wantError(t, "Apple 沒有登入", f.do(t, "POST", path, "", nil), 401, "未登入")
	if w := f.do(t, "POST", path, cookie, nil); w.Code != 200 || w.Body.String() != `{"success":true}` || testdb.One[string](t, f.db, "SELECT apple_id FROM users") != "" {
		t.Errorf("解除 Apple 得到 %d %s", w.Code, w.Body)
	}
	wantError(t, "Apple 沒有綁定", f.do(t, "POST", path, cookie, nil), 400, "尚未綁定 Apple 帳號")
}

func TestIntegrityEnforced(t *testing.T) {
	key, err := json.Marshal(fields{"client_email": "svc@example.test", "private_key": "not-a-key"})
	if err != nil {
		t.Fatal(err)
	}
	env := map[string]string{"PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON": string(key)}
	for _, enforce := range []string{"false", "true"} {
		env["PLAY_INTEGRITY_ENFORCE"] = enforce
		f := setup(t, nil, env)
		ready(t, f.db)
		f.provider.profiles["a"] = person("g1", "a@example.test", true)
		body := f.googleBody("a")
		body["integrityToken"] = "token"
		w := f.do(t, "POST", "/api/auth/google", "", body)
		if enforce == "true" {
			wantError(t, "強制檢查", w, 403, "裝置完整性驗證未通過，請於 Google Play 安裝的官方 App 重試")
		} else if w.Code != 200 {
			t.Errorf("只記錄時不能擋下登入：%d %s", w.Code, w.Body)
		}
	}
}

// 成功、被拒絕、連線失敗與資料庫錯誤的紀錄，都不能出現權杖、授權碼、密鑰或信箱。
func TestLogsHaveNoSecrets(t *testing.T) {
	f := setup(t, nil, nil)
	ready(t, f.db)
	testdb.User(t, f.db, "u1")
	const code, credential = "code-very-secret", "credential-very-secret"
	f.provider.profiles[code] = person("g1", "private@example.test", true)
	f.provider.tokens[credential] = fields{"aud": "google-client", "sub": "g1", "email_verified": "true"}
	cookie, tokens := f.session(t, "u1"), []string{}
	run := func() {
		body := f.googleBody(code)
		tokens = append(tokens, body["bindingToken"].(string), body["state"].(string))
		f.do(t, "POST", "/api/auth/google", "", body)
		f.do(t, "POST", "/api/account/link-google", cookie, fields{"credential": credential})
	}
	run()
	f.provider.answer(func(*http.Request) (int, string, bool) { return 0, "", true })
	run()
	f.provider.answer(func(*http.Request) (int, string, bool) { return 200, "<html>" + code, true })
	run()
	f.provider.answer(nil)
	testdb.Exec(t, f.db, "UPDATE users SET google_id = ''") // 下一次登入會重新綁定，寫入時失敗
	testdb.Exec(t, f.db, "ALTER TABLE users ADD CONSTRAINT broken CHECK (google_id = '') NOT VALID")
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
