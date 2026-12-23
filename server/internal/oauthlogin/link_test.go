package oauthlogin

import (
	"fmt"
	"net/http"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const (
	linkPath   = "/api/account/link-google"
	staleState = `{"error":"Google 授權已失效，請重新操作","code":"state_mismatch"}`
)

// linkBody 用 cookie 的登入取得綁定用的 state，組出一次綁定。
func (f *fixture) linkBody(t *testing.T, cookie, code string) fields {
	t.Helper()
	out := decode(t, f.do(t, "GET", "/api/auth/google/state?purpose=link", cookie, nil))
	return fields{"code": code, "redirect_uri": callback, "state": out["state"]}
}

func TestLinkGoogleByCode(t *testing.T) {
	f := setup(t, nil, nil)
	ready(t, f.db)
	testdb.User(t, f.db, "u1")
	testdb.User(t, f.db, "u2")
	u1, u2 := f.session(t, "u1"), f.session(t, "u2")
	f.provider.profiles["mine"] = person("g1", "Other@Example.test", true)
	f.provider.profiles["second"] = person("g2", "u1@example.test", true)
	f.provider.profiles["unverified"] = person("g3", "u1@example.test", false)
	linked := func() string {
		return testdb.One[string](t, f.db, "SELECT string_agg(id || ':' || google_id, ',' ORDER BY id) FROM users WHERE google_id <> ''  OR id = 'u1'")
	}

	wantError(t, "沒有登入不能取得綁定用的 state", f.do(t, "GET", "/api/auth/google/state?purpose=link", "", nil), 401, "未登入")
	for _, c := range []struct {
		name   string
		body   func() fields
		status int
		want   string
	}{
		{"沒有 state", func() fields { return fields{"code": "mine", "redirect_uri": callback} }, 400, staleState},
		{"登入用的 state", func() fields {
			key, _ := f.google.issue()
			return fields{"code": "mine", "redirect_uri": callback, "state": key}
		}, 400, staleState},
		{"別人的 state", func() fields { return f.linkBody(t, u2, "mine") }, 400, staleState},
		{"同一個人另一次登入的 state", func() fields { return f.linkBody(t, f.session(t, "u1"), "mine") }, 400, staleState},
		{"轉址不在清單", func() fields {
			body := f.linkBody(t, u1, "mine")
			body["redirect_uri"] = "https://evil.example"
			return body
		}, 400, `{"error":"這個網址不能用來綁定 Google，請聯絡管理員","code":"invalid_redirect_uri"}`},
		{"授權碼無效不能回 401，網頁會當成登出", func() fields { return f.linkBody(t, u1, "bad") }, 400, `{"error":"Google 授權碼交換失敗：Bad Request"}`},
		{"信箱沒有驗證", func() fields { return f.linkBody(t, u1, "unverified") }, 403, `{"error":"這個 Google 帳號的 Email 還沒有驗證，請先到 Google 完成驗證"}`},
	} {
		if w := f.do(t, "POST", linkPath, u1, c.body()); w.Code != c.status || w.Body.String() != c.want {
			t.Errorf("%s：得到 %d %s", c.name, w.Code, w.Body)
		}
		if got := linked(); got != "u1:" {
			t.Fatalf("%s：不能綁定，得到 %s", c.name, got)
		}
	}

	expired := f.linkBody(t, u1, "mine")
	f.now.Add((stateTTL + time.Millisecond).Milliseconds())
	if w := f.do(t, "POST", linkPath, u1, expired); w.Code != 400 || w.Body.String() != staleState {
		t.Errorf("過期的 state：得到 %d %s", w.Code, w.Body)
	}

	u1, u2 = f.session(t, "u1"), f.session(t, "u2") // 登入太久要重新驗證，見 TestReauthBeforeLinkingGoogle
	// 信箱可以和帳號不同。用過的 state 不能再用。
	body := f.linkBody(t, u1, "mine")
	if w := f.do(t, "POST", linkPath, u1, body); w.Code != 200 || w.Body.String() != `{"success":true,"googleEmail":"other@example.test","avatarUrl":"https://img.example/p.png"}` {
		t.Errorf("得到 %d %s", w.Code, w.Body)
	}
	if w := f.do(t, "POST", linkPath, u1, body); w.Code != 400 || w.Body.String() != staleState {
		t.Errorf("用過的 state：得到 %d %s", w.Code, w.Body)
	}
	wantError(t, "已被別人綁定", f.do(t, "POST", linkPath, u2, f.linkBody(t, u2, "mine")), 400, "此 Google 帳號已被其他使用者綁定")

	// 已綁定時要先解除，才能換成另一個。同一個再綁一次沒有影響。
	const already = `{"error":"已綁定另一個 Google 帳號，請先解除綁定","code":"google_already_linked"}`
	if w := f.do(t, "POST", linkPath, u1, f.linkBody(t, u1, "second")); w.Code != 409 || w.Body.String() != already || linked() != "u1:g1" {
		t.Errorf("得到 %d %s，%s", w.Code, w.Body, linked())
	}
	if w := f.do(t, "POST", linkPath, u1, f.linkBody(t, u1, "mine")); w.Code != 200 {
		t.Errorf("同一個 Google：得到 %d %s", w.Code, w.Body)
	}

	// 綁定用的 state 不能拿來登入。
	key := f.linkBody(t, u1, "mine")["state"]
	entry := f.do(t, "GET", "/api/auth/google/state", "", nil)
	wantError(t, "用綁定的 state 登入", f.do(t, "POST", "/api/auth/google", "", fields{
		"code": "mine", "redirect_uri": callback, "state": key, "bindingToken": decode(t, entry)["bindingToken"]}), 400, "state_mismatch")
	bound := decode(t, f.do(t, "GET", "/api/auth/google/state?purpose=link", u1, nil))
	wantError(t, "連 bindingToken 也拿到", f.do(t, "POST", "/api/auth/google", "", fields{
		"code": "mine", "redirect_uri": callback, "state": bound["state"], "bindingToken": bound["bindingToken"]}), 400, "state_mismatch")

	f.provider.answer(func(*http.Request) (int, string, bool) { return 0, "", true })
	wantError(t, "連線失敗", f.do(t, "POST", linkPath, u1, f.linkBody(t, u1, "mine")), 500, "綁定失敗：fetch failed")
	wantError(t, "沒有密鑰", setup(t, f.db, map[string]string{"GOOGLE_CLIENT_SECRET": ""}).do(t, "POST", linkPath, u1, fields{"code": "mine"}), 400, "Google SSO 需設定 GOOGLE_CLIENT_SECRET")
}

// 同一個人同時綁定 20 個不同的 Google 帳號，只有一個成功，先綁定的不會被蓋掉。
// 這裡靠寫入時的條件擋下，諮詢鎖依 Google 帳號區分，擋不住這種情況。
func TestLinkOnlyOneGoogle(t *testing.T) {
	f := crowd(t, true)
	testdb.User(t, f.db, "u1")
	cookie := f.session(t, "u1")
	for i := range testdb.Workers {
		f.provider.profiles[fmt.Sprint(i)] = person(fmt.Sprintf("g%d", i), "u1@example.test", true)
	}
	got := testdb.Statuses(f.send(t, func(i int) *http.Request {
		return newRequest(t.Context(), "POST", linkPath, cookie, f.linkBody(t, cookie, fmt.Sprint(i)))
	}))
	if got[200] != 1 || got[409] != testdb.Workers-1 {
		t.Errorf("得到 %v", got)
	}
}
