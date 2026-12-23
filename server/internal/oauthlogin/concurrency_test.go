package oauthlogin

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// crowd 建立開滿連線的站台。locks 為 false 時諮詢鎖失去作用，用來做對照組。
func crowd(t *testing.T, locks bool) *fixture {
	t.Helper()
	const conns = testdb.Workers + 2 // 多的兩條給 send 自己用
	s := testdb.NewSize(t, conns)
	if !locks {
		testdb.DisableLocks(t, s)
	}
	testdb.Warm(t, s, conns)
	f := setup(t, s, nil)
	ready(t, s)
	return f
}

// send 同時送出 Workers 個請求，等每一個都已完成或卡在鎖上，才放行 users 的寫入。
// 這樣不管電腦多忙，每個請求都已經讀完、還沒寫入，對照組一定會出錯。
func (f *fixture) send(t *testing.T, request func(i int) *http.Request) []*httptest.ResponseRecorder {
	t.Helper()
	requests := make([]*http.Request, testdb.Workers)
	responses := make([]*httptest.ResponseRecorder, testdb.Workers)
	for i := range requests {
		requests[i], responses[i] = request(i), httptest.NewRecorder()
	}
	gate, err := f.db.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = gate.Rollback(context.WithoutCancel(t.Context())) }()
	// SHARE 擋下新增與修改，不擋 SELECT ... FOR UPDATE。
	if _, err := gate.Exec(t.Context(), "LOCK TABLE users IN SHARE MODE"); err != nil {
		t.Fatal(err)
	}
	var done atomic.Int64
	finished := make(chan struct{})
	go func() {
		defer close(finished)
		testdb.Together(testdb.Workers, func(i int) {
			defer done.Add(1)
			f.http.ServeHTTP(responses[i], requests[i])
		})
	}()
	settled := false
	for range 2000 {
		waiting := testdb.One[int](t, f.db, "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'")
		if settled = int(done.Load())+waiting >= testdb.Workers; settled {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	if err := gate.Commit(t.Context()); err != nil {
		t.Fatal(err)
	}
	<-finished
	if !settled {
		t.Error("不是每個請求都走到寫入前")
	}
	return responses
}

func lockCases(t *testing.T, run func(t *testing.T, f *fixture, locked bool)) {
	t.Helper()
	for _, locked := range []bool{false, true} {
		t.Run(fmt.Sprintf("上鎖=%v", locked), func(t *testing.T) { run(t, crowd(t, locked), locked) })
	}
}

func duplicates(t *testing.T, s *store.Store) int {
	t.Helper()
	return count(t, s, "(SELECT FROM categories GROUP BY type, parent_id, name HAVING count(*) > 1) x")
}

// 同一個人第一次登入就同時送出 20 次，全部都要成功，而且只有一個帳號與一份預設資料。
//
// 不上鎖的那一組模擬 Node 或後台同時建立同一個信箱：20 個請求都停在新增前，
// 信箱的唯一索引只讓一個通過，其餘要改成登入既有帳號。拿掉索引就會出現 20 個帳號。
func TestSamePersonSignsInTogether(t *testing.T) {
	for _, method := range []string{"google", "apple"} {
		for _, c := range []struct{ locks, indexed bool }{{false, false}, {false, true}, {true, true}} {
			t.Run(fmt.Sprintf("%s/上鎖=%v/唯一索引=%v", method, c.locks, c.indexed), func(t *testing.T) {
				f := crowd(t, c.locks)
				if !c.indexed {
					testdb.Exec(t, f.db, "ALTER TABLE users DROP CONSTRAINT users_email_key")
				}
				f.provider.profiles["a"] = person("g1", "a@example.test", true)
				got := testdb.Statuses(f.send(t, func(int) *http.Request {
					if method == "apple" {
						return newRequest(t.Context(), "POST", "/api/auth/apple", "", f.appleBody("", nil))
					}
					return newRequest(t.Context(), "POST", "/api/auth/google", "", f.googleBody("a"))
				}))
				users := count(t, f.db, "users")
				if got[200] != testdb.Workers {
					t.Fatalf("全部都要登入成功：%v", got)
				}
				if !c.indexed {
					if users < 2 {
						t.Error("對照組沒有重現重複的帳號")
					}
					return
				}
				if users != 1 || count(t, f.db, "accounts") != 1 || duplicates(t, f.db) != 0 || count(t, f.db, "login_sessions") != testdb.Workers {
					t.Errorf("使用者 %d、帳戶 %d、重複分類 %d、工作階段 %d", users, count(t, f.db, "accounts"), duplicates(t, f.db), count(t, f.db, "login_sessions"))
				}
			})
		}
	}
}

// 系統還沒有使用者時，同時註冊的人只能有一個成為管理員。
func TestOneFirstAdmin(t *testing.T) {
	lockCases(t, func(t *testing.T, f *fixture, locked bool) {
		for i := range testdb.Workers {
			f.provider.profiles[fmt.Sprint(i)] = person(fmt.Sprintf("g%d", i), fmt.Sprintf("p%d@example.test", i), true)
		}
		got := testdb.Statuses(f.send(t, func(i int) *http.Request {
			return newRequest(t.Context(), "POST", "/api/auth/google", "", f.googleBody(fmt.Sprint(i)))
		}))
		admins := count(t, f.db, "users WHERE is_admin = 1")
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
			lockCases(t, func(t *testing.T, f *fixture, locked bool) {
				f.provider.tokens["a"] = fields{"aud": "google-client", "sub": "g1"}
				got := testdb.Statuses(f.send(t, func(i int) *http.Request {
					user := fmt.Sprintf("u%d", i)
					testdb.User(t, f.db, user)
					body := fields{"credential": "a"}
					if method == "apple" {
						body = f.appleBody(user, nil)
					}
					return newRequest(t.Context(), "POST", "/api/account/link-"+method, f.session(t, user), body)
				}))
				linked := count(t, f.db, "users WHERE "+method+"_id <> ''")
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

// 同一份 state（Apple 還包含 nonce）同時送出 20 次，只有一個能繼續。
func TestStateTakenOnce(t *testing.T) {
	for _, c := range []struct {
		name, path string
		body       func(*fixture) fields
	}{
		{"Google 登入", "/api/auth/google", func(f *fixture) fields { return f.googleBody("a") }},
		{"Apple 登入", "/api/auth/apple", func(f *fixture) fields { return f.appleBody("", nil) }},
		{"Apple 綁定", "/api/account/link-apple", func(f *fixture) fields { return f.appleBody("u1", nil) }},
	} {
		t.Run(c.name, func(t *testing.T) {
			f := crowd(t, true)
			testdb.User(t, f.db, "u1")
			f.provider.profiles["a"] = person("g1", "a@example.test", true)
			cookie, body := f.session(t, "u1"), c.body(f)
			got := testdb.Statuses(f.send(t, func(int) *http.Request { return newRequest(t.Context(), "POST", c.path, cookie, body) }))
			if got[200] != 1 || got[400] != testdb.Workers-1 {
				t.Errorf("得到 %v", got)
			}
		})
	}
}

// 同時解除兩種登入方式，一定要留下一種。不上鎖的對照組在 login 套件的測試。
func TestUnlinkTogether(t *testing.T) {
	f := crowd(t, true)
	testdb.User(t, f.db, "u1")
	testdb.Exec(t, f.db, "UPDATE users SET google_id = 'g', apple_id = 'a'")
	cookie := f.session(t, "u1")
	got := testdb.Statuses(f.send(t, func(i int) *http.Request {
		return newRequest(t.Context(), "POST", []string{"/api/account/unlink-google", "/api/account/unlink-apple"}[i%2], cookie, nil)
	}))
	left := testdb.One[string](t, f.db, "SELECT google_id || apple_id FROM users")
	if got[200] != 1 || got[400] != testdb.Workers-1 || len(left) != 1 {
		t.Errorf("得到 %v，剩下 %q", got, left)
	}
}
