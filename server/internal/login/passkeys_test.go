package login

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 同一個人的另一次登入不能沿用發出挑戰碼時的身分確認。
func TestAccountChallengeBoundToSession(t *testing.T) {
	s := newService(&core.Deps{Env: config.FromMap(nil), Now: func() time.Time { return begin }})
	id := auth.Identity{ActorID: "u1", SessionID: "s1"}
	s.verified.Set(id.SessionID, begin.UnixMilli())
	resp, err := s.accountChallenge(newRequest(t.Context(), "GET", accountChallengePath, "", nil), id)
	if err != nil {
		t.Fatal(err)
	}
	var out challengeResponse
	if err := json.Unmarshal(resp.Body, &out); err != nil || out.Key == "" || out.Reauth != ReauthNone {
		t.Fatalf("挑戰碼回應錯誤：%s %v", resp.Body, err)
	}
	if issued, ok := s.challenges[forAccount].Get(out.Key); !ok || !issued.fresh || !issued.matchesSession(id) {
		t.Fatal("原本的登入應能沿用發出挑戰碼時的身分確認")
	}
	other := auth.Identity{ActorID: id.ActorID, SessionID: "s2"}
	r := newRequest(t.Context(), "POST", registerPath, "", fields{"challengeKey": out.Key, "registration": fields{}})
	_, err = s.registerPasskey(r, other)
	if rejection, ok := errors.AsType[*httpapi.RejectError](err); !ok || rejection.Response.Status != 400 || string(rejection.Response.Body) != `{"error":"Challenge 不匹配"}` {
		t.Errorf("應先拒絕其他工作階段的挑戰碼，得到 %v", err)
	}
	if _, ok := s.challenges.take(forAccount, out.Key); ok {
		t.Error("工作階段不符時也要作廢挑戰碼")
	}
}

func TestManagePasskeys(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	testdb.User(t, f.db, "u2")
	cookie, other := f.session(t, "u1"), f.session(t, "u2")
	want(t, "沒有 Passkey", f.do(t, "GET", "/api/account/passkeys", cookie, nil), 200, `{"passkeys":[]}`)
	wantError(t, "沒有登入", f.do(t, "GET", "/api/account/passkeys", "", nil), 401, "未登入")

	d := newDevice(t)
	register := func(cookie string, d *device, name any) (string, *http.Request) {
		key, value := f.challenge(t, accountChallengePath, cookie)
		return key, newRequest(t.Context(), "POST", registerPath, cookie, fields{"challengeKey": key, "registration": d.registration(value, site), "deviceName": name})
	}
	_, r := register(cookie, d, "  "+strings.Repeat("機", 70))
	want(t, "註冊", f.serve(r), 200, `{"success":true,"id":"`+d.id+`"}`)
	name := strings.Repeat("機", 60)
	list := `{"passkeys":[{"id":"` + d.id + `","deviceName":"` + name + `","createdAt":"2026-12-23"}]}`
	want(t, "清單", f.do(t, "GET", "/api/account/passkeys", cookie, nil), 200, list)
	want(t, "舊路徑的清單", f.do(t, "GET", "/api/passkeys", cookie, nil), 200, list)
	want(t, "看不到別人的", f.do(t, "GET", "/api/passkeys", other, nil), 200, `{"passkeys":[]}`)
	if got := testdb.One[string](t, f.db, "SELECT algorithm || transports || counter || user_id FROM passkey_credentials"); got != `ES256["internal"]0u1` {
		t.Errorf("存成 %s", got)
	}
	if w := f.do(t, "POST", loginPath, "", f.loginBody(t, d)); w.Code != 200 {
		t.Errorf("剛註冊的 Passkey 應可登入，得到 %d %s", w.Code, w.Body)
	}

	_, r = register(other, d, nil)
	wantError(t, "別人已註冊", f.serve(r), 400, msgDuplicate)
	wantError(t, "缺少資料", f.do(t, "POST", registerPath, cookie, fields{"challengeKey": "x"}), 400, msgNoRegistration)
	wantError(t, "挑戰碼無效", f.do(t, "POST", registerPath, cookie, fields{"challengeKey": "x", "registration": fields{}}), 400, msgBadChallenge)
	key, value := f.challenge(t, accountChallengePath, other)
	wantError(t, "別人的挑戰碼", f.do(t, "POST", registerPath, cookie, fields{"challengeKey": key, "registration": newDevice(t).registration(value, site)}), 400, "Challenge 不匹配")
	key, value = f.challenge(t, loginChallengePath, "")
	wantError(t, "登入用的挑戰碼", f.do(t, "POST", registerPath, cookie, fields{"challengeKey": key, "registration": newDevice(t).registration(value, site)}), 400, msgBadChallenge)
	key, value = f.challenge(t, accountChallengePath, cookie)
	wantError(t, "別的網站", f.do(t, "POST", registerPath, cookie, fields{"challengeKey": key, "registration": newDevice(t).registration(value, otherSite)}), 400,
		"Passkey 註冊驗證失敗：Unexpected RpIdHash: "+rpHash("asset.example.com")+" vs "+rpHash("evil.example"))

	path := "/api/account/passkey/" + d.id
	wantError(t, "名稱空白", f.do(t, "PUT", path, cookie, fields{"deviceName": " \u3000"}), 400, "請輸入名稱")
	wantError(t, "改別人的", f.do(t, "PUT", path, other, fields{"deviceName": "x"}), 404, msgNoPasskey)
	want(t, "改名", f.do(t, "PUT", path, cookie, fields{"deviceName": " 新手機 "}), 200, `{"success":true}`)
	if got := testdb.One[string](t, f.db, "SELECT device_name FROM passkey_credentials"); got != "新手機" {
		t.Errorf("名稱是 %q", got)
	}
	for _, path := range []string{path, "/api/passkeys/" + d.id} {
		wantError(t, "刪別人的", f.do(t, "DELETE", path, other, nil), 404, msgNoPasskey)
		wantError(t, "刪最後一把", f.do(t, "DELETE", path, cookie, nil), 400, LastLoginMethodError)
	}
	newDevice(t).enroll(t, f.db, "u1")
	want(t, "還有另一把時可以刪", f.do(t, "DELETE", path, cookie, nil), 200, `{"success":true}`)
	if count(t, f.db, "passkey_credentials") != 1 {
		t.Error("應剩一把")
	}
}

func TestRemoveLoginMethod(t *testing.T) {
	t.Parallel()
	on := map[string]string{"GOOGLE_CLIENT_ID": "g", "GOOGLE_CLIENT_SECRET": "s"}
	db := testdb.New(t)
	for _, c := range []struct {
		name          string
		env           map[string]string
		google, apple string
		passkeys      int
		remove        Method
		want          Removal
	}{
		{"只有 Google", on, "g", "", 0, Google, LastMethod},
		{"沒有綁定 Google", on, "", "a", 1, Google, Missing},
		{"沒有綁定 Apple", on, "g", "", 1, Apple, Missing},
		{"Apple 不能算數", on, "g", "a", 0, Google, LastMethod},
		{"設定了 Apple 也不能算數", map[string]string{"GOOGLE_CLIENT_ID": "g", "GOOGLE_CLIENT_SECRET": "s", "APPLE_CLIENT_ID": "a"}, "g", "a", 0, Google, LastMethod},
		{"解除 Apple", on, "g", "a", 0, Apple, Removed},
		{"只剩 Apple 也能解除", on, "", "a", 0, Apple, Removed},
		{"Apple 不能保住最後一把 Passkey", on, "", "a", 1, PasskeyMethod("p0"), LastMethod},
		{"Google 缺少密鑰不能算數", map[string]string{"GOOGLE_CLIENT_ID": "g"}, "g", "", 1, PasskeyMethod("p0"), LastMethod},
		{"有 Passkey", on, "g", "", 1, Google, Removed},
		{"最後一把 Passkey", on, "", "", 1, PasskeyMethod("p0"), LastMethod},
		{"Passkey 以外還有 Google", on, "g", "", 1, PasskeyMethod("p0"), Removed},
		{"Google 停用時的最後一把", nil, "g", "a", 1, PasskeyMethod("p0"), LastMethod},
		{"兩把 Passkey", nil, "", "", 2, PasskeyMethod("p0"), Removed},
		{"沒有這把 Passkey", on, "g", "", 1, PasskeyMethod("x"), Missing},
	} {
		f := setup(t, db, c.env)
		testdb.Exec(t, db, "DELETE FROM users")
		testdb.Exec(t, db, "DELETE FROM passkey_credentials")
		testdb.User(t, db, "u1")
		testdb.Exec(t, db, "UPDATE users SET google_id = $1, apple_id = $2", c.google, c.apple)
		for i := range c.passkeys {
			d := newDevice(t)
			d.id = "p" + string(rune('0'+i))
			d.enroll(t, db, "u1")
		}
		state := func() [3]int {
			return [3]int{count(t, db, "users WHERE google_id <> ''"), count(t, db, "users WHERE apple_id <> ''"), count(t, db, "passkey_credentials")}
		}
		expect := state()
		if c.want == Removed {
			expect[map[string]int{"google": 0, "apple": 1, "passkey": 2}[c.remove.provider]]--
		}
		got, err := f.RemoveAccountLoginMethod(t.Context(), "u1", c.remove)
		if err != nil || got != c.want || state() != expect {
			t.Errorf("%s：得到 %v %v，剩下 %v，應為 %v、%v", c.name, got, err, state(), c.want, expect)
		}
		if got, err := f.RemoveAccountLoginMethod(t.Context(), "nobody", c.remove); err != nil || got != Missing {
			t.Errorf("%s：不存在的使用者得到 %v %v", c.name, got, err)
		}
	}
}

// CON-13：同時移除 Google 和最後一把 Passkey，至少要留一種。對照組不鎖 users。
func TestKeepsOneLoginMethod(t *testing.T) {
	testdb.LockCases(t, []string{"users", "passkey_credentials"}, func(t *testing.T, s *store.Store, locked bool) {
		f := setup(t, s, map[string]string{"GOOGLE_CLIENT_ID": "g", "GOOGLE_CLIENT_SECRET": "s"})
		testdb.User(t, s, "u1")
		testdb.Exec(t, s, "UPDATE users SET google_id = 'g'")
		d := newDevice(t).enroll(t, s, "u1")
		remove := f.RemoveAccountLoginMethod
		if !locked {
			remove = func(ctx context.Context, userID string, m Method) (result Removal, err error) {
				err = s.InTx(ctx, func(tx pgx.Tx) error {
					user, err := dbq.New(tx).LoginUser(ctx, userID)
					if err != nil {
						return err
					}
					result, err = f.removeLocked(ctx, dbq.New(tx), user, m)
					return err
				})
				return result, err
			}
		}
		results := make([]Removal, testdb.Workers)
		testdb.Race(t, s, func(i int) {
			method := Google
			if i%2 == 0 {
				method = PasskeyMethod(d.id)
			}
			var err error
			if results[i], err = remove(t.Context(), "u1", method); err != nil {
				t.Error(err)
			}
		})
		left := count(t, s, "users WHERE google_id <> ''") + count(t, s, "passkey_credentials")
		t.Logf("上鎖=%v：剩下 %d 種", locked, left)
		if locked && left != 1 {
			t.Errorf("應剛好留一種，剩下 %d 種，結果 %v", left, results)
		}
		if !locked && left != 0 {
			t.Error("對照組沒有重現全部移除")
		}
	})
}

func TestSamePasskeyRegisteredOnce(t *testing.T) {
	s := testdb.NewSize(t, testdb.Workers)
	f := setup(t, s, nil)
	testdb.User(t, s, "u1")
	cookie, d := f.session(t, "u1"), newDevice(t)
	testdb.SlowWrites(t, s, "passkey_credentials")
	testdb.Warm(t, s, testdb.Workers)
	got := testdb.Statuses(testdb.Contend(t, s, f.http, func(int) *http.Request {
		key, value := f.challenge(t, accountChallengePath, cookie)
		return newRequest(t.Context(), "POST", registerPath, cookie, fields{"challengeKey": key, "registration": d.registration(value, site)})
	}))
	if got[200] != 1 || got[400] != testdb.Workers-1 || count(t, s, "passkey_credentials") != 1 {
		t.Errorf("得到 %v", got)
	}
}

func TestStepUpReauth(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	testdb.User(t, f.db, "u2")
	cookie := f.session(t, "u1")
	mine, theirs := newDevice(t).enroll(t, f.db, "u1"), newDevice(t).enroll(t, f.db, "u2")
	check := func(name string, body any, origin string, status int, message string) {
		t.Helper()
		r := newRequest(t.Context(), "POST", codesPath, cookie, body)
		if origin != "" {
			r.Header.Set("Origin", origin)
		}
		w := f.serve(r)
		if status == 200 {
			if w.Code != 200 {
				t.Errorf("%s：得到 %d %s", name, w.Code, w.Body)
			}
			return
		}
		want(t, name, w, status, `{"error":"`+message+`","reauthRequired":true}`)
		if w.Header().Get("Cache-Control") != "no-store" {
			t.Errorf("%s：不應留在快取", name)
		}
	}
	check("剛登入", fields{}, "", 200, "")
	f.advance(reauthWindow)
	check("剛好五分鐘", fields{}, "", 200, "")
	f.advance(time.Millisecond)
	const need, failed = msgReauth, "重新驗證失敗"
	check("沒有附上驗證", fields{}, "", 403, need)
	check("沒有挑戰碼", fields{"authentication": fields{}}, "", 403, need)
	check("挑戰碼型別錯誤", fields{"authentication": fields{"id": "x"}, "challengeKey": 1}, "", 403, need)
	check("不存在的挑戰碼", fields{"authentication": fields{"id": "x"}, "challengeKey": "x"}, "", 400, msgBadChallenge)
	id, err := f.d.Auth.Authenticate(newRequest(t.Context(), "GET", accountChallengePath, cookie, nil))
	if err != nil {
		t.Fatal(err)
	}
	sign := func(p purpose, user string, d *device) jsin.Body {
		key, value := f.challenges.issue(p, user, id.SessionID)
		return jsin.Body{"challengeKey": key, "authentication": d.assertion(value, site)}
	}
	key, value := f.challenge(t, accountChallengePath, f.session(t, "u1"))
	check("同一人的另一次登入", fields{"challengeKey": key, "authentication": mine.assertion(value, site)}, "", 400, msgBadChallenge)
	check("別人的挑戰碼", sign(forAccount, "u2", mine), "", 400, msgBadChallenge)
	check("復原用的挑戰碼", sign(forRecovery, "u1", mine), "", 400, msgBadChallenge)
	check("登入用的挑戰碼", sign(forLogin, "", mine), "", 400, msgBadChallenge)
	check("別人的 Passkey", sign(forAccount, "u1", theirs), "", 403, failed)
	check("沒有登記的 Passkey", sign(forAccount, "u1", newDevice(t)), "", 403, failed)
	bad := sign(forAccount, "u1", mine)
	bad["authentication"] = mine.assertion("other", site)
	check("簽錯挑戰碼", bad, "", 403, failed)
	good := sign(forAccount, "u1", mine)
	check("通過", good, "", 200, "")
	check("不能重送", good, "", 400, msgBadChallenge)
	if n := testdb.One[int64](t, f.db, "SELECT counter FROM passkey_credentials WHERE user_id = 'u1'"); n != int64(mine.count) {
		t.Errorf("計數器是 %d，應為 %d", n, mine.count)
	}
}
