package login

import (
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 8.1.0 審查：挑戰碼綁定工作階段之後，正常的操作方式都要能完成。
func TestReview810ChallengeNormalUse(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	owner := newDevice(t).enroll(t, f.db, "u1")
	cookie := f.session(t, "u1")
	register := func(key, value string) int {
		return f.do(t, "POST", registerPath, cookie, fields{"challengeKey": key, "registration": newDevice(t).registration(value, site)}).Code
	}

	// 兩個分頁共用 Cookie，各拿各的挑戰碼，後拿的先送出。
	firstKey, first := f.challenge(t, accountChallengePath, cookie)
	secondKey, second := f.challenge(t, accountChallengePath, cookie)
	if a, b := register(secondKey, second), register(firstKey, first); a != 200 || b != 200 {
		t.Errorf("兩個分頁：得到 %d %d", a, b)
	}

	// 挑戰碼發出後，工作階段的最近使用時間更新了，仍是同一次登入。
	f.advance(4 * time.Minute)
	key, value := f.challenge(t, accountChallengePath, cookie)
	before := testdb.One[int64](t, f.db, "SELECT last_seen_at FROM login_sessions")
	f.advance(challengeTTL - time.Second)
	if w := f.do(t, "GET", "/api/account/passkeys", cookie, nil); w.Code != 200 {
		t.Fatalf("得到 %d %s", w.Code, w.Body)
	}
	if after := testdb.One[int64](t, f.db, "SELECT last_seen_at FROM login_sessions"); after == before {
		t.Fatal("前提不成立：最近使用時間沒有更新")
	}
	if code := register(key, value); code != 200 {
		t.Errorf("工作階段更新後：得到 %d", code)
	}

	// 重新驗證用的挑戰碼也一樣。
	key, value = f.challenge(t, accountChallengePath, cookie)
	if w := f.do(t, "POST", codesPath, cookie, fields{"challengeKey": key, "authentication": owner.assertion(value, site)}); w.Code != 200 {
		t.Errorf("更換復原碼：得到 %d %s", w.Code, w.Body)
	}

	// 另一個分頁重新登入，Cookie 換成新的工作階段：這一次要重試，重試就會成功。
	key, value = f.challenge(t, accountChallengePath, cookie)
	cookie = f.session(t, "u1")
	if code := register(key, value); code != 400 {
		t.Errorf("換了登入：得到 %d", code)
	}
	key, value = f.challenge(t, accountChallengePath, cookie)
	if code := register(key, value); code != 200 {
		t.Errorf("換了登入後重試：得到 %d", code)
	}
}

// 偷到舊登入的人，不能用本人剛登入時取得的挑戰碼。三個敏感操作共用同一個檢查。
func TestReview810ChallengeAcrossSessions(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	owner, stolen := newDevice(t).enroll(t, f.db, "u1"), f.session(t, "u1")
	f.advance(reauthWindow + time.Minute)
	fresh := f.session(t, "u1")
	key, value := f.challenge(t, accountChallengePath, fresh)
	wantError(t, "新增 Passkey", f.do(t, "POST", registerPath, stolen, fields{"challengeKey": key, "registration": newDevice(t).registration(value, site)}), 400, "Challenge 不匹配")
	key, value = f.challenge(t, accountChallengePath, fresh)
	proof := fields{"challengeKey": key, "authentication": owner.assertion(value, site)}
	if w := f.do(t, "POST", codesPath, stolen, proof); w.Code != 400 {
		t.Errorf("更換復原碼：得到 %d %s", w.Code, w.Body)
	}
	if w := f.do(t, "POST", registerPath, stolen, proof); w.Code == 200 {
		t.Errorf("用過的證明又通過了：%s", w.Body)
	}
}
