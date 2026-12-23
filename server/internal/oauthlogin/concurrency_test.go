package oauthlogin

import (
	"fmt"
	"net/http"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 同一個人同時登入 20 次，全部都要成功，而且只有一個帳號與一份預設資料。
// 不上鎖時由信箱的唯一索引擋下，輸的請求改成登入既有帳號，所以兩組結果相同。
func TestSamePersonSignsInTogether(t *testing.T) {
	for _, method := range []string{"google", "apple"} {
		t.Run(method, func(t *testing.T) {
			testdb.LockCases(t, []string{"users"}, func(t *testing.T, s *store.Store, locked bool) {
				f := setup(t, s, nil)
				ready(t, s)
				f.provider.profiles["a"] = person("g1", "a@example.test", true)
				got := testdb.Statuses(testdb.Contend(t, s, f.http, func(int) *http.Request {
					if method == "apple" {
						return newRequest(t.Context(), "POST", "/api/auth/apple", "", f.appleBody("", nil))
					}
					return newRequest(t.Context(), "POST", "/api/auth/google", "", f.googleBody("a"))
				}))
				t.Logf("上鎖=%v：%v", locked, got)
				if got[200] != testdb.Workers || count(t, s, "users") != 1 || count(t, s, "accounts") != 1 || count(t, s, "login_sessions") != testdb.Workers {
					t.Errorf("%v，使用者 %d、帳戶 %d、工作階段 %d", got, count(t, s, "users"), count(t, s, "accounts"), count(t, s, "login_sessions"))
				}
				if n := count(t, s, "(SELECT FROM categories GROUP BY type, parent_id, name HAVING count(*) > 1) x"); n != 0 {
					t.Errorf("有 %d 個重複的分類", n)
				}
			})
		})
	}
}

// 系統還沒有使用者時，同時註冊的人只能有一個成為管理員。
func TestOneFirstAdmin(t *testing.T) {
	testdb.LockCases(t, []string{"users"}, func(t *testing.T, s *store.Store, locked bool) {
		f := setup(t, s, nil)
		ready(t, s)
		for i := range testdb.Workers {
			f.provider.profiles[fmt.Sprint(i)] = person(fmt.Sprintf("g%d", i), fmt.Sprintf("p%d@example.test", i), true)
		}
		got := testdb.Statuses(testdb.Contend(t, s, f.http, func(i int) *http.Request {
			return newRequest(t.Context(), "POST", "/api/auth/google", "", f.googleBody(fmt.Sprint(i)))
		}))
		admins := count(t, s, "users WHERE is_admin = 1")
		t.Logf("上鎖=%v：%v，管理員 %d 人", locked, got, admins)
		if got[200] != testdb.Workers {
			t.Errorf("每個人都應註冊成功：%v", got)
		}
		if locked && admins != 1 {
			t.Errorf("管理員應只有一人，得到 %d", admins)
		}
		if !locked && admins < 2 {
			t.Error("對照組沒有重現多個管理員")
		}
	})
}

// google_id 與 apple_id 沒有唯一索引，20 個人同時綁定同一個第三方帳號只能成功一個。
func TestLinkOnce(t *testing.T) {
	for _, method := range []string{"google", "apple"} {
		t.Run(method, func(t *testing.T) {
			testdb.LockCases(t, []string{"users"}, func(t *testing.T, s *store.Store, locked bool) {
				f := setup(t, s, nil)
				f.provider.tokens["a"] = fields{"aud": "google-client", "sub": "g1"}
				got := testdb.Statuses(testdb.Contend(t, s, f.http, func(i int) *http.Request {
					user := fmt.Sprintf("u%d", i)
					testdb.User(t, s, user)
					body := fields{"credential": "a"}
					if method == "apple" {
						body = f.appleBody(user, nil)
					}
					return newRequest(t.Context(), "POST", "/api/account/link-"+method, f.session(t, user), body)
				}))
				linked := count(t, s, "users WHERE "+method+"_id <> ''")
				t.Logf("上鎖=%v：%v，綁定 %d 人", locked, got, linked)
				if locked && (linked != 1 || got[200] != 1 || got[400] != testdb.Workers-1) {
					t.Errorf("應只有一人綁定成功：%v，%d 人", got, linked)
				}
				if !locked && linked < 2 {
					t.Error("對照組沒有重現重複綁定")
				}
			})
		})
	}
}

// 同一個 state 同時送出 20 次，只有一個能繼續。
func TestStateTakenOnce(t *testing.T) {
	s := testdb.NewSize(t, testdb.Workers)
	f := setup(t, s, nil)
	ready(t, s)
	f.provider.profiles["a"] = person("g1", "a@example.test", true)
	testdb.Warm(t, s, testdb.Workers)
	body := f.googleBody("a")
	got := testdb.Statuses(testdb.Contend(t, s, f.http, func(int) *http.Request {
		return newRequest(t.Context(), "POST", "/api/auth/google", "", body)
	}))
	if got[200] != 1 || got[400] != testdb.Workers-1 {
		t.Errorf("得到 %v", got)
	}
}
