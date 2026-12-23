package login

import (
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 復原、刪除帳號和兩種登入同時進行：不能互相等待，刪除後也不能留下沒有主人的登入或 Passkey。
func TestLoginsDuringRecoveryAndDeletion(t *testing.T) {
	for _, name := range []string{"被移除的 Passkey 登入", "攻擊者連結的 Google 登入"} {
		t.Run(name, func(t *testing.T) {
			s := testdb.NewSize(t, testdb.Workers+2)
			a := newLateAttempt(t, s, issuers[name])
			testdb.User(t, s, "other") // 系統不能變成沒有使用者，否則下一個登入的人會成為第一位管理員
			late := make([]*httptest.ResponseRecorder, testdb.Workers)
			testdb.Held(t, s, "login_sessions", func(i int) {
				switch i {
				case 0:
					late[i] = a.f.serve(a.complete)
				case 1:
					late[i] = httptest.NewRecorder()
					if err := DeleteUser(t.Context(), a.f.d, "u1"); err != nil {
						t.Errorf("刪除帳號：%v", err)
					}
				default:
					late[i] = a.f.serve(a.requests[i-2])
				}
			})
			got := testdb.Statuses(late)
			t.Logf("得到 %v", got)
			if left := count(t, s, "(SELECT user_id FROM login_sessions UNION ALL SELECT user_id FROM passkey_credentials UNION ALL SELECT id FROM users WHERE id <> 'other') x"); got[500] != 0 || left != 0 {
				t.Errorf("得到 %v，刪除後還有 %d 列", got, left)
			}
		})
	}
}

// 把兩種登入加進 TestRecoveryBeatsLateGrants：復原前送出的登入，不論誰先拿到鎖，復原後都不能留下有效的登入。
func init() {
	const live = "login_sessions WHERE revoked_at = 0"
	issuers["被移除的 Passkey 登入"] = issuer{loginPath, func(t *testing.T, f *fixture, _, _ string, _ int) *http.Request {
		return newRequest(t.Context(), "POST", loginPath, "", f.loginBody(t, newDevice(t).enroll(t, f.db, "u1")))
	}, 200, 401, live, 1}
	issuers["攻擊者連結的 Google 登入"] = issuer{"/api/auth/google", func(t *testing.T, f *fixture, _, _ string, _ int) *http.Request {
		testdb.Exec(t, f.db, "UPDATE users SET google_id = 'evil' WHERE id = 'u1'")
		testdb.Exec(t, f.db, "UPDATE system_settings SET public_registration = 0, allowed_registration_emails = ''")
		f.d.Env = f.d.Env.With(map[string]string{"GOOGLE_CLIENT_SECRET": "not-real"})
		f.d.HTTP = &http.Client{Transport: roundTrip(func(r *http.Request) (*http.Response, error) {
			reply := `{"id_token":"x","access_token":"y"}`
			if r.URL.Host == "www.googleapis.com" {
				reply = `{"sub":"evil","email":"evil@example.test","email_verified":true}`
			}
			return &http.Response{StatusCode: 200, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(reply))}, nil
		})}
		state := decode(t, f.do(t, "GET", "/api/auth/google/state", "", nil))
		return newRequest(t.Context(), "POST", "/api/auth/google", "", fields{
			"code": "c", "redirect_uri": site, "state": state["state"], "bindingToken": state["bindingToken"]})
	}, 200, 403, live, 1}
}

// 本人完成復原，偷到登入的人同時刪除帳號。先完成的一方生效，另一方被拒絕，
// 兩邊的上鎖順序也不能互相等待（newLateAttempt 讓互相等待一定會失敗）。
func TestRecoveryAndSelfDeletion(t *testing.T) {
	const path = "/api/account/delete"
	deletion := issuer{path: path, prepare: func(t *testing.T, _ *fixture, cookie, _ string, _ int) *http.Request {
		return newRequest(t.Context(), "POST", path, cookie, fields{"confirmEmail": "u1@example.test"})
	}}
	for _, recoveryFirst := range []bool{true, false} {
		t.Run(fmt.Sprintf("復原先=%v", recoveryFirst), func(t *testing.T) {
			s := testdb.NewSize(t, testdb.Workers+2)
			a := newLateAttempt(t, s, deletion)
			gate, err := s.Pool.Begin(t.Context())
			if err != nil {
				t.Fatal(err)
			}
			if _, err := gate.Exec(t.Context(), "SELECT FROM users FOR UPDATE"); err != nil {
				t.Fatal(err)
			}
			requests := []*http.Request{a.complete, a.requests[0]}
			if !recoveryFirst {
				slices.Reverse(requests)
			}
			results := make([]chan *httptest.ResponseRecorder, len(requests))
			for i, r := range requests {
				results[i] = make(chan *httptest.ResponseRecorder, 1)
				go func() { results[i] <- a.f.serve(r) }()
				wait(t, s, i+1)
			}
			if err := gate.Commit(t.Context()); err != nil {
				t.Fatal(err)
			}
			first, second := <-results[0], <-results[1]
			users := count(t, s, "users WHERE id = 'u1'")
			if first.Code != 200 || second.Code != 401 || users != map[bool]int{true: 1, false: 0}[recoveryFirst] {
				t.Errorf("先 %d %s\n後 %d %s\n剩下 %d 個帳號", first.Code, first.Body, second.Code, second.Body, users)
			}
			if left := count(t, s, "passkey_credentials WHERE user_id = 'u1'"); left != users {
				t.Errorf("剩下 %d 把 Passkey", left)
			}
		})
	}
}
