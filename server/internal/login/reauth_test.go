package login

import (
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 偷到一個舊的登入（不在五分鐘內）時，不能靠自己新增的 Passkey 通過「重新驗證身分」。
//
// 否則攻擊者可以換掉復原碼，再刪掉本人的 Passkey，本人就再也進不來。
func TestStolenSessionCannotReplaceRecoveryCodes(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	owner, stolen := newDevice(t).enroll(t, f.db, "u1"), f.session(t, "u1")
	codes := f.codes(t, stolen)
	f.advance(reauthWindow + time.Minute)
	if w := f.do(t, "POST", codesPath, stolen, fields{}); w.Code != 403 {
		t.Fatalf("前提不成立，舊的登入應該要重新驗證：%d %s", w.Code, w.Body)
	}

	evil := newDevice(t)
	key, value := f.challenge(t, accountChallengePath, stolen)
	added := f.do(t, "POST", registerPath, stolen, fields{"challengeKey": key, "registration": evil.registration(value, site)})
	key, value = f.challenge(t, accountChallengePath, stolen)
	replaced := f.do(t, "POST", codesPath, stolen, fields{"challengeKey": key, "authentication": evil.assertion(value, site)})
	removed := f.do(t, "DELETE", "/api/account/passkey/"+owner.id, stolen, nil)
	t.Logf("新增 Passkey %d，更換復原碼 %d，刪除本人的 Passkey %d", added.Code, replaced.Code, removed.Code)
	if want := `{"error":"為了安全，請重新登入，並在五分鐘內再操作一次","reauthRequired":true,"reauth":"passkey"}`; added.Code != 403 || added.Body.String() != want || replaced.Code == 200 {
		t.Errorf("新增 Passkey 得到 %d %s，更換復原碼 %d", added.Code, added.Body, replaced.Code)
	}
	if w := f.do(t, "POST", verifyPath, "", fields{"email": "u1@example.test", "code": codes[0]}); w.Code != 200 {
		t.Errorf("本人手上的復原碼已經不能用：%d %s", w.Code, w.Body)
	}
	if w := f.do(t, "POST", loginPath, "", f.loginBody(t, owner)); w.Code != 200 {
		t.Errorf("本人的 Passkey 也不能登入：%d %s", w.Code, w.Body)
	}
}

// addPasskey 用 cookie 的登入新增一把 Passkey，回傳要求的驗證方式與結果。
func (f *fixture) addPasskey(t *testing.T, cookie string) (reauth string, code int) {
	t.Helper()
	out := decode(t, f.do(t, "GET", accountChallengePath, cookie, nil))
	return out["reauth"].(string), f.do(t, "POST", registerPath, cookie, fields{
		"challengeKey": out["key"], "registration": newDevice(t).registration(out["challenge"].(string), site)}).Code
}

// 新增 Passkey 前要不要重新驗證，以及用什麼方式，依登入時間和現有的登入方式決定。
func TestReauthBeforeAddingPasskey(t *testing.T) {
	t.Parallel()
	google := map[string]string{"GOOGLE_CLIENT_SECRET": "not-real"}
	for _, c := range []struct {
		name            string
		env             map[string]string
		google, passkey bool
		reauth          string
		code            int
	}{
		{"完全沒有有效的登入方式，直接放行", google, false, false, "none", 200},
		{"只有 Google", google, true, false, "login", 403},
		{"連結了 Google 但網站沒有啟用，等於沒有", nil, true, false, "none", 200},
		{"有 Passkey", google, false, true, "passkey", 403},
		{"兩種都有時用 Passkey", google, true, true, "passkey", 403},
	} {
		t.Run(c.name, func(t *testing.T) {
			f := setup(t, nil, c.env)
			testdb.User(t, f.db, "u1")
			if c.google {
				testdb.Exec(t, f.db, "UPDATE users SET google_id = 'g'")
			}
			if c.passkey {
				newDevice(t).enroll(t, f.db, "u1")
			}
			cookie := f.session(t, "u1")
			f.advance(reauthWindow)
			if reauth, code := f.addPasskey(t, cookie); reauth != "none" || code != 200 {
				t.Errorf("五分鐘內登入過：得到 %s %d", reauth, code)
			}
			testdb.Exec(t, f.db, "DELETE FROM passkey_credentials WHERE device_name = 'Passkey' AND created_at <> '2026-01-01'")
			f.advance(time.Millisecond)
			if reauth, code := f.addPasskey(t, cookie); reauth != c.reauth || code != c.code {
				t.Errorf("得到 %s %d", reauth, code)
			}
		})
	}
}

// 用既有的 Passkey 驗證之後，同一次登入在五分鐘內可以新增登入方式。更換復原碼仍要自己驗證。
func TestReauthWithPasskey(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	owner := newDevice(t).enroll(t, f.db, "u1")
	cookie, other := f.session(t, "u1"), f.session(t, "u1")
	f.advance(reauthWindow + time.Millisecond)
	confirm := func(d *device) (int, string) {
		key, value := f.challenge(t, accountChallengePath, cookie)
		w := f.do(t, "POST", registerPath, cookie, fields{"challengeKey": key, "authentication": d.assertion(value, site)})
		return w.Code, w.Body.String()
	}
	if code, body := confirm(newDevice(t)); code != 403 || body != `{"error":"重新驗證失敗","reauthRequired":true,"reauth":"passkey"}` {
		t.Errorf("別的 Passkey：得到 %d %s", code, body)
	}
	if code, body := confirm(owner); code != 200 || body != `{"success":true,"reauthenticated":true}` {
		t.Fatalf("得到 %d %s", code, body)
	}
	if count(t, f.db, "passkey_credentials") != 1 {
		t.Error("只驗證身分時不能新增 Passkey")
	}
	if reauth, code := f.addPasskey(t, cookie); reauth != "none" || code != 200 {
		t.Errorf("驗證之後：得到 %s %d", reauth, code)
	}
	if w := f.do(t, "POST", codesPath, cookie, fields{}); w.Code != 403 {
		t.Errorf("更換復原碼：得到 %d %s", w.Code, w.Body)
	}
	if reauth, code := f.addPasskey(t, other); reauth != "passkey" || code != 403 {
		t.Errorf("同一個人的另一次登入：得到 %s %d", reauth, code)
	}

	// 已經確認過才發出的挑戰碼，建立 Passkey 時剛好超過五分鐘也能用完。
	key, value := f.challenge(t, accountChallengePath, cookie)
	f.advance(challengeTTL)
	if w := f.do(t, "POST", registerPath, cookie, fields{"challengeKey": key, "registration": newDevice(t).registration(value, site)}); w.Code != 200 {
		t.Errorf("得到 %d %s", w.Code, w.Body)
	}
	f.advance(time.Millisecond)
	if reauth, code := f.addPasskey(t, cookie); reauth != "passkey" || code != 403 {
		t.Errorf("超過五分鐘：得到 %s %d", reauth, code)
	}
}

// 更換復原碼每次都要確認身分。沒有任何登入方式的人登出就進不來，所以請他先新增 Passkey，不能請他重新登入。
func TestStepUpWithoutAnyMethod(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, map[string]string{"GOOGLE_CLIENT_SECRET": "not-real"})
	testdb.User(t, f.db, "u1")
	cookie := f.session(t, "u1")
	f.advance(reauthWindow + time.Millisecond)
	want(t, "沒有登入方式", f.do(t, "POST", codesPath, cookie, fields{}), 403, `{"error":"`+msgNoMethod+`","reauthRequired":false}`)
	testdb.Exec(t, f.db, "UPDATE users SET google_id = 'g'")
	want(t, "只有 Google", f.do(t, "POST", codesPath, cookie, fields{}), 403, `{"error":"`+msgReauth+`","reauthRequired":true}`)
	testdb.Exec(t, f.db, "UPDATE users SET google_id = ''")
	if reauth, code := f.addPasskey(t, cookie); reauth != "none" || code != 200 {
		t.Fatalf("新增 Passkey：得到 %s %d", reauth, code)
	}
	want(t, "新增 Passkey 之後", f.do(t, "POST", codesPath, cookie, fields{}), 403, `{"error":"`+msgReauth+`","reauthRequired":true}`)
}
