package login

import (
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// newLoginByTicket 用 cookie 的登入索取 App 票券，再自己兌換成另一個登入。
func (f *fixture) newLoginByTicket(t *testing.T, cookie string) string {
	t.Helper()
	ticket := decode(t, f.do(t, "POST", "/api/app/auth-ticket?deviceNonce=attacker", cookie, nil))["ticket"]
	w := f.do(t, "POST", "/api/app/auth-ticket/exchange", "", fields{"ticket": ticket, "deviceNonce": "attacker"})
	if w.Code != 200 {
		t.Fatalf("前提不成立，票券應該可以兌換：%d %s", w.Code, w.Body)
	}
	for _, c := range w.Result().Cookies() {
		if c.Name == auth.CookieName {
			return c.Name + "=" + c.Value
		}
	}
	t.Fatal("兌換後沒有登入 Cookie")
	return ""
}

// App 票券只是把同一次登入交給 App，不是重新驗證身分。舊登入兌換出來的登入，登入時間沿用原本的，
// 仍然要重新驗證才能新增 Passkey、更換復原碼。否則偷到舊登入的人可以把本人擋在外面。
func TestTicketDoesNotRefreshLogin(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	owner, stolen := newDevice(t).enroll(t, f.db, "u1"), f.session(t, "u1")
	ownerCode := f.codes(t, stolen)[0]
	f.advance(3 * 24 * time.Hour)
	if w := f.do(t, "POST", codesPath, stolen, fields{}); w.Code != 403 {
		t.Fatalf("前提不成立，舊的登入應該要重新驗證：%d %s", w.Code, w.Body)
	}

	fresh := f.newLoginByTicket(t, stolen)
	if w := f.do(t, "POST", codesPath, fresh, fields{}); w.Code != 403 {
		t.Errorf("沒有驗證身分就更換了復原碼：%d", w.Code)
	}
	evil := newDevice(t)
	key, value := f.challenge(t, accountChallengePath, fresh)
	if w := f.do(t, "POST", registerPath, fresh, fields{"challengeKey": key, "registration": evil.registration(value, site)}); w.Code != 403 {
		t.Errorf("沒有驗證身分就新增了攻擊者的 Passkey：%d", w.Code)
	}
	removed := f.do(t, "DELETE", "/api/account/passkey/"+owner.id, fresh, nil).Code
	mine := f.do(t, "POST", loginPath, "", f.loginBody(t, owner)).Code
	recovery := f.do(t, "POST", verifyPath, "", fields{"email": "u1@example.test", "code": ownerCode}).Code
	theirs := f.do(t, "POST", loginPath, "", f.loginBody(t, evil)).Code
	t.Logf("刪除本人的 Passkey %d。之後本人用 Passkey 登入 %d，用復原碼 %d；攻擊者用自己的 Passkey 登入 %d", removed, mine, recovery, theirs)
	if mine != 200 && recovery != 200 {
		t.Error("本人的 Passkey 和復原碼都不能用了，帳號被永久搶走")
	}
}

// 只有通過 Google、Passkey、復原碼或首次設定才算剛登入。使用中的登入、再兌換一次票券、
// 兩個登入互相接力，都不能讓登入時間變新。
func TestOnlySigningInRefreshesLoginTime(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	owner, old := newDevice(t).enroll(t, f.db, "u1"), f.session(t, "u1")
	started := f.d.NowMS()
	newest := func() int64 { return testdb.One[int64](t, f.db, "SELECT max(login_at) FROM login_sessions") }
	f.advance(24 * time.Hour)
	again := f.newLoginByTicket(t, f.newLoginByTicket(t, old))
	for _, cookie := range []string{old, again} {
		if w := f.do(t, "GET", "/api/account/passkeys", cookie, nil); w.Code != 200 {
			t.Fatalf("登入應仍有效：%d", w.Code)
		}
	}
	if got := newest(); got != started {
		t.Errorf("登入時間變成 %d，應維持 %d", got, started)
	}

	// 剛登入的人交接給 App，App 也算剛登入，和以前一樣方便。
	w := f.do(t, "POST", loginPath, "", f.loginBody(t, owner))
	fresh := auth.CookieName + "=" + w.Result().Cookies()[0].Value
	if w := f.do(t, "POST", codesPath, f.newLoginByTicket(t, fresh), fields{}); w.Code != 200 {
		t.Errorf("剛登入後交接給 App：%d %s", w.Code, w.Body)
	}
	if got := newest(); got != f.d.NowMS() {
		t.Errorf("用 Passkey 登入後的時間是 %d", got)
	}
}

// 登入時間在未來，代表伺服器的時鐘曾經不準，不能當成五分鐘內登入過。
// 時鐘快了一天再校正回來時，那段時間的登入和用 Passkey 確認過的紀錄都要重新驗證。
func TestFutureLoginIsNotRecent(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	newDevice(t).enroll(t, f.db, "u1")
	f.advance(24 * time.Hour) // 時鐘快了一天
	cookie := f.session(t, "u1")
	try := func(name string, want int) {
		t.Helper()
		if w := f.do(t, "POST", codesPath, cookie, fields{}); w.Code != want {
			t.Errorf("%s：得到 %d %s", name, w.Code, w.Body)
		}
	}
	f.advance(-time.Minute)
	try("誤差在一分鐘以內", 200)
	f.advance(-time.Millisecond)
	try("誤差超過一分鐘", 403)
	f.advance(-23 * time.Hour)
	try("校正回來之後", 403)
}

func TestFutureConfirmationIsNotRecent(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	owner, cookie := newDevice(t).enroll(t, f.db, "u1"), f.session(t, "u1")
	f.advance(24 * time.Hour)
	key, value := f.challenge(t, accountChallengePath, cookie)
	if w := f.do(t, "POST", registerPath, cookie, fields{"challengeKey": key, "authentication": owner.assertion(value, site)}); w.Code != 200 {
		t.Fatalf("前提不成立：%d %s", w.Code, w.Body)
	}
	if reauth, code := f.addPasskey(t, cookie); reauth != "none" || code != 200 {
		t.Errorf("剛確認過：得到 %s %d", reauth, code)
	}
	f.advance(-23 * time.Hour)
	if reauth, code := f.addPasskey(t, cookie); reauth != "passkey" || code != 403 {
		t.Errorf("時鐘校正回來之後：得到 %s %d", reauth, code)
	}
}
