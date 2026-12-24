package login

import (
	"fmt"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 不知道復原碼的人，只靠信箱不能擋住本人復原。
//
// 正確行為：復原碼是 160 位元的亂數，猜不到，限制來源 IP 就夠。以信箱計次等於讓任何人都能鎖住別人的復原。
func TestStrangerCannotBlockRecovery(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	code := f.codes(t, f.session(t, "u1"))[0]
	from := func(ip, code string) int {
		r := newRequest(t.Context(), "POST", verifyPath, "", fields{"email": "u1@example.test", "code": code})
		r.Header.Set("X-Forwarded-For", ip)
		return f.serve(r).Code
	}
	for i := range 5 {
		if got := from(fmt.Sprint("198.51.100.", i), fmt.Sprintf("0000-0000-0000-0000-0000-0000-0000-%04d", i)); got != 401 {
			t.Fatalf("第 %d 次亂猜得到 %d", i+1, got)
		}
	}
	if got := from("203.0.113.77", code); got != 200 {
		t.Errorf("本人從別的 IP 輸入正確的復原碼，得到 %d", got)
	}
}

// 復原的交易已經提交，之後才連不上資料庫時，不能讓使用者以為復原失敗。
//
// 復原碼已經用掉、新的 Passkey 也能登入，所以照樣回成功，也送出登入 Cookie。回報失敗的話，
// 使用者重新開始又會得到「帳號或復原碼不正確」。
func TestCommittedRecoveryIsNotReportedAsFailure(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	code := f.codes(t, f.session(t, "u1"))[0]
	recovery, fresh := f.beginRecovery(t, "u1@example.test", code), newDevice(t)
	body := f.completeBody(t, recovery, fresh)
	testdb.Exec(t, f.db, "ALTER TABLE login_audit_logs RENAME TO gone")
	w := f.do(t, "POST", completePath, recovery, body)
	testdb.Exec(t, f.db, "ALTER TABLE gone RENAME TO login_audit_logs")
	if count(t, f.db, "account_recovery_codes WHERE used_at > 0") != 1 || count(t, f.db, "passkey_credentials") != 1 {
		t.Fatal("前提不成立，復原沒有提交")
	}
	again := f.do(t, "POST", verifyPath, "", fields{"email": "u1@example.test", "code": code})
	t.Logf("完成 %d %s，重新開始 %d %s", w.Code, w.Body, again.Code, again.Body)
	if login := f.do(t, "POST", loginPath, "", f.loginBody(t, fresh)); login.Code != 200 {
		t.Errorf("新的 Passkey 應該已經能登入：%d %s", login.Code, login.Body)
	}
	if out := decode(t, w); out["currentLogin"] != nil || !strings.Contains(strings.Join(w.Header().Values("Set-Cookie"), ""), "authToken=ey") {
		t.Errorf("復原已經生效，得到 %d %s %v", w.Code, w.Body, w.Header())
	}
}

// 開始復原之後帳號才被停用。和其他登入方式一樣回 403，不建立登入，也不動帳號的任何設定。
// 復原碼不算用掉，恢復帳號之後還能用。
func TestDisabledAccountCannotFinishRecovery(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	grant(t, f.db, "u1", f.d.NowMS())
	code := f.codes(t, f.session(t, "u1"))[0]
	recovery := f.beginRecovery(t, "u1@example.test", code)
	body, before := f.completeBody(t, recovery, newDevice(t)), grantsOf(t, f.db, "u1")
	testdb.Exec(t, f.db, "UPDATE users SET is_active = 0 WHERE id = 'u1'")
	w := f.do(t, "POST", completePath, recovery, body)
	wantError(t, "停用的帳號", w, 403, msgDisabled)
	if len(w.Header().Values("Set-Cookie")) > 0 || count(t, f.db, "login_attempt_logs WHERE failure_reason = 'account_disabled'") != 1 {
		t.Errorf("標頭 %v", w.Header())
	}
	if count(t, f.db, "passkey_credentials") != 0 || grantsOf(t, f.db, "u1") != before {
		t.Error("停用的帳號被改動")
	}
	testdb.Exec(t, f.db, "UPDATE users SET is_active = 1 WHERE id = 'u1'")
	recovery = f.beginRecovery(t, "u1@example.test", code)
	if w := f.do(t, "POST", completePath, recovery, f.completeBody(t, recovery, newDevice(t))); w.Code != 200 {
		t.Errorf("恢復之後應可用同一個復原碼：%d %s", w.Code, w.Body)
	}
}
