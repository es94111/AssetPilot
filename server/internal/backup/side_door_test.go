package backup_test

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 拿到超過五分鐘的超級管理員登入，試著用各種路徑帶走資料庫、升級或刪除別人、換掉備份位置。
// 每一種寫法都不能成功，也不能改到資料。
func TestOldLoginHasNoSideDoor(t *testing.T) {
	t.Parallel()
	a, s := oldAdmin(t, map[string]string{"MEGA_S4_BUCKET": "ours", "MEGA_S4_ACCESS_KEY_ID": "id", "MEGA_S4_SECRET_ACCESS_KEY": "not-real"})
	testapp.User(t, s, "friend", "")
	facts := func() string {
		return testdb.One[string](t, s, "SELECT string_agg(id || is_admin || COALESCE(admin_role, ''), ',' ORDER BY id) FROM users")
	}
	before := facts()
	bodies := map[string]string{
		"POST /api/database/export":      `{"passphrase":"correct horse battery"}`,
		"PUT /api/admin/users/friend":    `{"isAdmin":true,"adminRole":"super"}`,
		"DELETE /api/admin/users/friend": ``,
		"PUT /api/database/mega-s4":      `{"bucket":"theirs"}`,
	}
	spell := []func(string) string{
		func(p string) string { return p }, func(p string) string { return p + "/" }, func(p string) string { return p + "?x=1" },
		func(p string) string { return strings.Replace(p, "/api/", "//api/", 1) }, func(p string) string { return strings.Replace(p, "/api/", "/api//", 1) },
		func(p string) string { return strings.Replace(p, "a", "%61", 1) }, func(p string) string { return strings.Replace(p, "/api/", "/api/x/../", 1) },
		func(p string) string { return strings.Replace(p, "/api/", "/api/./", 1) }, func(p string) string { return strings.Replace(p, "/api/", "/API/", 1) },
		func(p string) string { return p + "%2f" }, func(p string) string { return p + ";a=b" },
	}
	extra := [][]string{nil, {"X-Ledger-Id", "personal"}, {"X-HTTP-Method-Override", "GET"}, {"X-Middleware-Subrequest", "middleware"}, {"Authorization", "Bearer x"}, {"X-Forwarded-For", "127.0.0.1"}}
	for route, body := range bodies {
		method, path, _ := strings.Cut(route, " ")
		for _, write := range spell {
			for _, headers := range extra {
				for _, m := range []string{method, "GET", "HEAD", "PATCH", "POST", "PUT"} {
					w := send(a, a.Request("root", m, write(path), []byte(body), append([]string{"Content-Type", "application/json"}, headers...)...))
					opened := strings.HasPrefix(w.Header().Get("Content-Type"), "application/octet-stream")
					if opened || w.Code == 200 && m == method || facts() != before {
						t.Fatalf("%s %s %v：得到 %d %.200s，使用者 %s", m, write(path), headers, w.Code, w.Body, facts())
					}
				}
			}
		}
	}
}

// 同時送出 20 個也一樣，不會有任何一個趁著別的請求通過。
func TestOldLoginInParallel(t *testing.T) {
	t.Parallel()
	a, s := oldAdmin(t, nil)
	testapp.User(t, s, "friend", "")
	var wg sync.WaitGroup
	for i := range 20 {
		wg.Go(func() {
			var w *httptest.ResponseRecorder
			switch i % 3 {
			case 0:
				w = a.Do("root", "PUT", "/api/admin/users/friend", map[string]any{"isAdmin": true, "adminRole": "super"})
			case 1:
				w = a.Do("root", "DELETE", "/api/admin/users/friend", nil)
			default:
				w = a.Do("root", "POST", "/api/database/export", map[string]string{"passphrase": "correct horse battery"}, "Content-Type", "application/json")
			}
			if w.Code != 403 {
				t.Errorf("得到 %d %s", w.Code, w.Body)
			}
		})
	}
	wg.Wait()
	if got := testdb.One[string](t, s, "SELECT is_admin || COALESCE(admin_role, '') FROM users WHERE id = 'friend'"); strings.HasPrefix(got, "1") {
		t.Errorf("沒有確認就升級了：%s", got)
	}
}

// lookup 代替登入時查詢 IP 位置的服務。
type lookup struct{}

func (lookup) RoundTrip(r *http.Request) (*http.Response, error) {
	return &http.Response{StatusCode: 503, Header: http.Header{}, Body: http.NoBody, Request: r}, nil
}

// 用票券換成 App 的登入、再換一次，仍然是舊登入。個人資料包只有自己的資料。
func TestTicketKeepsOldLogin(t *testing.T) {
	t.Parallel()
	first, s := oldAdmin(t, nil)
	a := testapp.New(t, s, testapp.Options{HTTP: lookup{}})
	testapp.User(t, s, "friend", "")
	testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, currency, date, note) VALUES ('secret', 'friend', 'expense', 1, 'TWD', '2026-01-01', '別人的祕密')`)
	cookie := auth.CookieName + "=" + first.Token("root")
	for range 2 {
		r := a.Request("", "POST", "/api/app/auth-ticket?deviceNonce=n", nil, "Cookie", cookie)
		ticket := strings.Split(send(a, r).Body.String(), `"`)
		w := a.Do("", "POST", "/api/app/auth-ticket/exchange", map[string]string{"ticket": ticket[3], "deviceNonce": "n"}, "Content-Type", "application/json")
		if w.Code != 200 {
			t.Fatal(w.Code, w.Body)
		}
		for _, c := range w.Result().Cookies() {
			if c.Name == auth.CookieName {
				cookie = c.Name + "=" + c.Value
			}
		}
		for route, body := range map[string]any{"POST /api/database/export": map[string]string{"passphrase": "correct horse battery"}, "PUT /api/admin/users/friend": map[string]any{"isAdmin": true}, "DELETE /api/admin/users/friend": nil} {
			method, path, _ := strings.Cut(route, " ")
			if w := send(a, a.Request("", method, path, body, "Cookie", cookie, "Content-Type", "application/json")); w.Code != http.StatusForbidden {
				t.Errorf("%s：得到 %d %.200s", route, w.Code, w.Body)
			}
		}
	}
	for _, target := range []string{"/api/account/data-bundle", "/api/account/data-bundle?ledgerId=friend", "/api/account/data-bundle?userId=friend"} {
		if w := a.Do("root", "GET", target, nil); strings.Contains(w.Body.String(), "別人的祕密") || strings.Contains(w.Body.String(), "secret") {
			t.Errorf("%s 帶出別人的資料", target)
		}
	}
}
