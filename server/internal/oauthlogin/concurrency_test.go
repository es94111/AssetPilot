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
	return crowdOn(t, locks, true)
}

// crowdOn 的 indexed 為 false 時使用舊結構，信箱沒有唯一索引。
func crowdOn(t *testing.T, locks, indexed bool) *fixture {
	t.Helper()
	const conns = testdb.Workers + 2 // 多的兩條給 send 自己用
	s := testdb.NewSize(t, conns)
	if !indexed { // 正式站的資料庫沒有信箱的唯一索引
		s = testdb.NewLegacy(t, conns)
	} else if testdb.Legacy() {
		testdb.Exec(t, s, "ALTER TABLE users ADD CONSTRAINT users_email_key UNIQUE (email)")
	}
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
// 正式站沒有這個索引，只靠註冊鎖也要只有一個帳號。
func TestSamePersonSignsInTogether(t *testing.T) {
	for _, c := range []struct{ locks, indexed bool }{{false, false}, {false, true}, {true, false}, {true, true}} {
		t.Run(fmt.Sprintf("上鎖=%v/唯一索引=%v", c.locks, c.indexed), func(t *testing.T) {
			f := crowdOn(t, c.locks, c.indexed)
			f.provider.profiles["a"] = person("g1", "a@example.test", true)
			got := testdb.Statuses(f.send(t, func(int) *http.Request {
				return newRequest(t.Context(), "POST", "/api/auth/google", "", f.googleBody("a"))
			}))
			users := count(t, f.db, "users")
			if got[200] != testdb.Workers {
				t.Fatalf("全部都要登入成功：%v", got)
			}
			if !c.indexed && !c.locks {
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

// 20 個不同的 Google 帳號用同一個信箱同時第一次登入，只能有一個連結成功。
//
// 諮詢鎖依 Google 帳號區分，擋不住這種情況。新帳號靠信箱的唯一索引，既有帳號靠 FOR UPDATE：
// 等到鎖的人會重新讀到別人剛寫入的 google_id。對照組拿掉註冊鎖與唯一索引，每個人都會登入成功。
func TestOneGooglePerEmail(t *testing.T) {
	for _, c := range []struct{ exists, locks, indexed bool }{
		{false, false, false}, {false, false, true}, {false, true, false}, {false, true, true}, {true, false, true}, {true, true, false}, {true, true, true},
	} {
		t.Run(fmt.Sprintf("已有帳號=%v/上鎖=%v/唯一索引=%v", c.exists, c.locks, c.indexed), func(t *testing.T) {
			f := crowdOn(t, c.locks, c.indexed)
			if c.exists {
				testdb.User(t, f.db, "a")
			}
			for i := range testdb.Workers {
				f.provider.profiles[fmt.Sprint(i)] = person(fmt.Sprintf("g%d", i), "a@example.test", true)
			}
			got := testdb.Statuses(f.send(t, func(i int) *http.Request {
				return newRequest(t.Context(), "POST", "/api/auth/google", "", f.googleBody(fmt.Sprint(i)))
			}))
			if !c.indexed && !c.locks {
				if got[200] < 2 {
					t.Errorf("對照組沒有重現多人登入：%v", got)
				}
				return
			}
			failures := count(t, f.db, "login_attempt_logs WHERE failure_reason = 'google_account_mismatch'")
			if got[200] != 1 || got[409] != testdb.Workers-1 || failures != testdb.Workers-1 ||
				count(t, f.db, "users") != 1 || count(t, f.db, "login_sessions") != 1 {
				t.Errorf("得到 %v，失敗紀錄 %d、使用者 %d、工作階段 %d", got, failures, count(t, f.db, "users"), count(t, f.db, "login_sessions"))
			}
		})
	}
}

// 固定順序：另一個 Google 帳號已經寫入連結但還沒提交。這時一般查詢仍看到沒有連結，
// 登入要等到對方提交，再看到新的連結而拒絕。
func TestGoogleWaitsForLink(t *testing.T) {
	f := crowd(t, true)
	testdb.User(t, f.db, "a")
	f.provider.profiles["late"] = person("g2", "a@example.test", true)
	first, err := f.db.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = first.Rollback(context.WithoutCancel(t.Context())) }()
	if _, err := first.Exec(t.Context(), "UPDATE users SET google_id = 'g1' WHERE id = 'a'"); err != nil {
		t.Fatal(err)
	}
	if got := testdb.One[string](t, f.db, "SELECT google_id FROM users"); got != "" {
		t.Fatalf("不上鎖的查詢應看到舊資料：%q", got)
	}
	reply := make(chan *httptest.ResponseRecorder, 1)
	request := newRequest(t.Context(), "POST", "/api/auth/google", "", f.googleBody("late"))
	go func() {
		w := httptest.NewRecorder()
		f.http.ServeHTTP(w, request)
		reply <- w
	}()
	for range 1000 {
		if testdb.Waiting(t, f.db) > 0 {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	if testdb.Waiting(t, f.db) == 0 {
		t.Error("登入沒有等待對方提交")
	}
	if err := first.Commit(t.Context()); err != nil {
		t.Fatal(err)
	}
	if w := <-reply; w.Code != 409 || w.Body.String() != mismatchReply {
		t.Errorf("得到 %d %s", w.Code, w.Body)
	}
	if got := testdb.One[string](t, f.db, "SELECT google_id FROM users"); got != "g1" {
		t.Errorf("先連結的不能被換掉：%q", got)
	}
}

// 向 Google 查證憑證期間帳號剛好復原，舊登入不能再連結 Google，否則又多一種登入方式。
func TestLinkAfterRevoke(t *testing.T) {
	for _, revoked := range []bool{false, true} {
		t.Run(fmt.Sprintf("撤銷=%v", revoked), func(t *testing.T) {
			f := setup(t, nil, nil)
			testdb.User(t, f.db, "u1")
			cookie := f.session(t, "u1")
			f.provider.answer(func(*http.Request) (int, string, bool) {
				if revoked {
					testdb.Exec(t, f.db, "UPDATE login_sessions SET revoked_at = 1")
				}
				return 200, `{"aud":"google-client","sub":"g1","email_verified":"true"}`, true
			})
			w := f.do(t, "POST", "/api/account/link-google", cookie, fields{"credential": "a"})
			google := testdb.One[string](t, f.db, "SELECT google_id FROM users")
			if !revoked && (w.Code != 200 || google != "g1") {
				t.Errorf("平常應可連結：%d %s", w.Code, w.Body)
			}
			if revoked && (w.Code != 401 || google != "") {
				t.Errorf("得到 %d %s，google_id=%q", w.Code, w.Body, google)
			}
		})
	}
}

// google_id 沒有唯一索引，20 個人同時綁定同一個 Google 帳號只能成功一個。
func TestLinkOnce(t *testing.T) {
	lockCases(t, func(t *testing.T, f *fixture, locked bool) {
		f.provider.tokens["a"] = fields{"aud": "google-client", "sub": "g1", "email_verified": "true"}
		got := testdb.Statuses(f.send(t, func(i int) *http.Request {
			user := fmt.Sprintf("u%d", i)
			testdb.User(t, f.db, user)
			return newRequest(t.Context(), "POST", "/api/account/link-google", f.session(t, user), fields{"credential": "a"})
		}))
		linked := count(t, f.db, "users WHERE google_id <> ''")
		if locked && (linked != 1 || got[200] != 1 || got[400] != testdb.Workers-1) {
			t.Errorf("應只有一人綁定成功：%v，%d 人", got, linked)
		}
		if !locked && linked < 2 {
			t.Error("對照組沒有重現重複綁定")
		}
	})
}

// 同一份 state 同時送出 20 次，只有一個能繼續。
func TestStateTakenOnce(t *testing.T) {
	f := crowd(t, true)
	f.provider.profiles["a"] = person("g1", "a@example.test", true)
	body := f.googleBody("a")
	got := testdb.Statuses(f.send(t, func(int) *http.Request { return newRequest(t.Context(), "POST", "/api/auth/google", "", body) }))
	if got[200] != 1 || got[400] != testdb.Workers-1 {
		t.Errorf("得到 %v", got)
	}
}

// 同時解除 Google 和 Apple：Apple 不算登入方式，所以 Google 一定要留下。兩種有效方式的對照組在 login 套件。
func TestUnlinkTogether(t *testing.T) {
	f := crowd(t, true)
	testdb.User(t, f.db, "u1")
	testdb.Exec(t, f.db, "UPDATE users SET google_id = 'g', apple_id = 'a'")
	cookie := f.session(t, "u1")
	got := testdb.Statuses(f.send(t, func(i int) *http.Request {
		return newRequest(t.Context(), "POST", []string{"/api/account/unlink-google", "/api/account/unlink-apple"}[i%2], cookie, nil)
	}))
	left := testdb.One[string](t, f.db, "SELECT google_id || apple_id FROM users")
	if got[200] != 1 || got[400] != testdb.Workers-1 || left != "g" {
		t.Errorf("得到 %v，剩下 %q", got, left)
	}
}
