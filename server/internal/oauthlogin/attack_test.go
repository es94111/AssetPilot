package oauthlogin

import (
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 別的網站不能讓受害者的瀏覽器登入攻擊者的帳號。
//
// state 和 bindingToken 都可以由攻擊者自己取得，再放進表單，所以擋不住。表單送出是整頁切換，
// 瀏覽器會收下 SameSite=Strict 的登入 Cookie，受害者之後記的帳都會進攻擊者的帳號。
// 有 Origin 就必須在信任清單內，或和已允許的轉址相同來源。
func TestCrossSiteGoogleLogin(t *testing.T) {
	const second = "https://second.example"
	f := setup(t, nil, map[string]string{"GOOGLE_OAUTH_REDIRECT_URIS": second + "/app/google-callback,assetpilot://callback"})
	f.provider.answer(func(r *http.Request) (int, string, bool) { // 不管轉址是哪一個都接受
		return 200, `{"access_token":"at-evil","id_token":"id"}`, strings.HasSuffix(r.URL.Path, "/token")
	})
	ready(t, f.db)
	f.provider.profiles["evil"] = person("g-evil", "evil@example.test", true)
	entry := httpapi.Entry(httpapi.EntryOptions{Env: f.d.Env, Now: f.d.Now, Log: f.d.Log, ClientIP: f.d.ClientIP})(f.http)
	for _, c := range []struct {
		name, origin, redirect string
		ok                     bool
	}{
		{"沒有 Origin", "", callback, true}, {"本站", site, callback, true}, {"別的網站", "https://evil.example", callback, false}, {"沙箱頁面", "null", callback, false},
		// App 連到第二個網域時，Origin 和轉址都是那個網域。
		{"只設定在轉址清單的網域", second, second + "/app/google-callback", true}, {"第二個網域配上本站的轉址", second, callback, false},
		{"別的網站配上第二個網域的轉址", "https://evil.example", second + "/app/google-callback", false}, {"沙箱頁面配上自訂網址", "null", "assetpilot://callback", false},
	} {
		key, bound := f.google.issue()
		// <form enctype="text/plain"> 只有一個欄位，名稱是等號前面，值是等號後面。
		body := fmt.Sprintf(`{"code":"evil","redirect_uri":%q,"state":%q,"bindingToken":%q,"x":"`, c.redirect, key, bound.binding) + "=" + "\"}\r\n"
		r := httptest.NewRequestWithContext(t.Context(), "POST", "/api/auth/google", strings.NewReader(body))
		r.Header.Set("Content-Type", "text/plain")
		r.Header.Set("X-Forwarded-For", "203.0.113.5")
		if c.origin != "" {
			r.Header.Set("Origin", c.origin)
		}
		w := httptest.NewRecorder()
		entry.ServeHTTP(w, r)
		if got := strings.Contains(w.Header().Get("Set-Cookie")+strings.Join(w.Header().Values("Set-Cookie"), ""), "authToken=ey"); got != c.ok {
			t.Errorf("%s：%d，拿到登入 Cookie=%v，應為 %v", c.name, w.Code, got, c.ok)
		}
	}
}

// 看起來相同但不是同一個的信箱不能互通。U+212A（克耳文符號）轉小寫會變成 k。
//
// 信箱轉小寫後，如果有非 ASCII 字元變成 ASCII，就當成沒有驗證。
func TestLookalikeEmail(t *testing.T) {
	f := setup(t, nil, nil)
	ready(t, f.db)
	testdb.User(t, f.db, "mike")
	for i, email := range []string{"mi\u212ae@example.test", "ｍｉｋｅ@example.test", "m\u0131ke@example.test", "mike@example.te\u017ft", "MI\u212aE@example.test", "m\u0130ke@example.test"} {
		code := fmt.Sprint("look", i)
		f.provider.profiles[code] = person("g-"+code, email, true)
		w := f.googleSignIn(t, code)
		if owner := testdb.One[string](t, f.db, "SELECT COALESCE(string_agg(google_id, ','), '') FROM users WHERE id = 'mike' AND google_id <> ''"); owner != "" {
			t.Errorf("%q 登入了 mike@example.test 的帳號：%d", email, w.Code)
			testdb.Exec(t, f.db, "UPDATE users SET google_id = '' WHERE id = 'mike'")
		}
	}
}

// 用沒有驗證的信箱試探時，不能分辨這個信箱有沒有註冊。兩種情況的回應完全相同。已經連結的人不受影響，見 TestGoogleLinkedUser。
func TestUnverifiedEmailRevealsNothing(t *testing.T) {
	f := setup(t, nil, nil)
	ready(t, f.db)
	testdb.User(t, f.db, "u1")
	f.provider.profiles["known"] = person("g1", "u1@example.test", false)
	f.provider.profiles["unknown"] = person("g2", "nobody@example.test", false)
	known, unknown := f.googleSignIn(t, "known"), f.googleSignIn(t, "unknown")
	if known.Code != unknown.Code || known.Body.String() != unknown.Body.String() {
		t.Errorf("有註冊 %d %s\n沒註冊 %d %s", known.Code, known.Body, unknown.Code, unknown.Body)
	}
}
