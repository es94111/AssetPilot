package login

import (
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 入口檢查通過後等使用者鎖：先完成的新復原會撤銷舊工作階段，
// 舊請求不能在撤銷之後新增 Passkey。期限也必須以拿到鎖後的時間判斷。
func TestRecoverySessionEndsWhileWaitingForUser(t *testing.T) {
	for _, superseded := range []bool{true, false} {
		name := "expired"
		if superseded {
			name = "superseded"
		}
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			db := testdb.NewSize(t, 5)
			f := setup(t, db, nil)
			testdb.User(t, db, "u1")
			code := f.codes(t, f.session(t, "u1"))[0]
			old := f.beginRecovery(t, "u1@example.test", code)
			body := f.completeBody(t, old, newDevice(t))

			gate, err := db.Pool.Begin(t.Context())
			if err != nil {
				t.Fatal(err)
			}
			defer func() { _ = gate.Rollback(t.Context()) }()
			if _, err := gate.Exec(t.Context(), "SELECT FROM users WHERE id = 'u1' FOR UPDATE"); err != nil {
				t.Fatal(err)
			}

			// 新復原先排隊，舊請求的入口仍會看到尚未撤銷的工作階段。
			started := make(chan *httptest.ResponseRecorder, 1)
			waiting := 0
			if superseded {
				go func() {
					started <- f.do(t, "POST", verifyPath, "", fields{"email": "u1@example.test", "code": code})
				}()
				waiting++
				wait(t, db, waiting)
			}
			finished := make(chan *httptest.ResponseRecorder, 1)
			go func() { finished <- f.do(t, "POST", completePath, old, body) }()
			wait(t, db, waiting+1)
			if !superseded {
				f.advance(recoveryTTL)
			}
			if err := gate.Commit(t.Context()); err != nil {
				t.Fatal(err)
			}

			wantError(t, "已結束的復原工作階段", <-finished, 401, msgNoRecovery)
			if count(t, db, "passkey_credentials") != 0 || count(t, db, "account_recovery_codes WHERE used_at > 0") != 0 {
				t.Fatal("失效的請求新增了 Passkey 或用掉了復原碼")
			}
			var fresh *httptest.ResponseRecorder
			if superseded {
				fresh = <-started
			} else {
				fresh = f.do(t, "POST", verifyPath, "", fields{"email": "u1@example.test", "code": code})
			}
			decode(t, fresh)
			cookie := strings.Split(fresh.Header().Get("Set-Cookie"), ";")[0]
			if w := f.do(t, "POST", completePath, cookie, f.completeBody(t, cookie, newDevice(t))); w.Code != 200 {
				t.Errorf("新的復原應可完成：%d %s", w.Code, w.Body)
			}
		})
	}
}
