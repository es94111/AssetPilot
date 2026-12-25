package login

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func TestPasskeyLogin(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	d := newDevice(t).enroll(t, f.db, "u1")
	body := f.loginBody(t, d)
	w := f.do(t, "POST", loginPath, "", body)
	out := decode(t, w)
	user, current := out["user"].(fields), out["currentLogin"].(fields)
	if user["id"] != "u1" || current["loginMethod"] != "passkey" || current["ipAddress"] != "203.0.113.9" || current["loginAt"] != float64(begin.UnixMilli()) {
		t.Errorf("得到 %s", w.Body)
	}
	if _, ok := out["removedPasskeys"]; ok {
		t.Error("一般登入不應有 removedPasskeys")
	}
	cookie := w.Header().Get("Set-Cookie")
	if !strings.HasPrefix(cookie, "authToken=") || !strings.HasSuffix(cookie, "; Path=/; Expires=Wed, 30 Dec 2026 20:07:18 GMT; Max-Age=604800; HttpOnly; Secure; SameSite=Strict") {
		t.Errorf("Cookie %s", cookie)
	}
	if got := f.do(t, "GET", "/api/passkeys", strings.Split(cookie, ";")[0], nil); got.Code != 200 {
		t.Errorf("拿到的 Cookie 應可使用，得到 %d", got.Code)
	}
	if n := testdb.One[int](t, f.db, "SELECT counter FROM passkey_credentials"); n != 1 {
		t.Errorf("計數器 %d", n)
	}
	if n := count(t, f.db, "categories WHERE user_id = 'u1'"); n == 0 {
		t.Error("登入時應補回預設分類")
	}
	if count(t, f.db, "login_sessions") != 1 || count(t, f.db, "login_audit_logs WHERE user_id = 'u1'") != 1 || count(t, f.db, "login_attempt_logs WHERE is_success = 1 AND user_id = 'u1'") != 1 {
		t.Error("應各有一筆工作階段、登入紀錄與登入嘗試")
	}
	wantError(t, "重送同一個挑戰碼", f.do(t, "POST", loginPath, "", body), 400, msgBadChallenge)
}

// AUTH-15：App 帶裝置 ID 時效期是 90 天。
func TestAppLoginLastsLonger(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	r := newRequest(t.Context(), "POST", loginPath, "", f.loginBody(t, newDevice(t).enroll(t, f.db, "u1")))
	r.Header.Set("X-Assetpilot-Device-Id", "device-123")
	if w := f.serve(r); w.Code != 200 || !strings.Contains(w.Header().Get("Set-Cookie"), "Max-Age=7776000") {
		t.Errorf("得到 %d %q", w.Code, w.Header())
	}
}

// 沒有 Origin 的不是瀏覽器，可以登入。
func TestPasskeyLoginWithoutOrigin(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	r := newRequest(t.Context(), "POST", loginPath, "", f.loginBody(t, newDevice(t).enroll(t, f.db, "u1")))
	r.Header.Del("Origin")
	if w := f.serve(r); w.Code != 200 || w.Header().Get("Set-Cookie") == "" {
		t.Errorf("得到 %d %s", w.Code, w.Body)
	}
}

func TestPasskeyLoginRejections(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	testdb.User(t, f.db, "off")
	testdb.Exec(t, f.db, "UPDATE users SET is_active = 0 WHERE id = 'off'")
	d := newDevice(t).enroll(t, f.db, "u1")
	attempt := func(name string, body any, status int, message, reason string) {
		t.Helper()
		before := count(t, f.db, "login_attempt_logs")
		w := f.do(t, "POST", loginPath, "", body)
		wantError(t, name, w, status, message)
		if w.Header().Get("Set-Cookie") != "" {
			t.Errorf("%s：不應簽發 Cookie", name)
		}
		added := count(t, f.db, "login_attempt_logs") - before
		if (reason == "") != (added == 0) || reason != "" && count(t, f.db, "login_attempt_logs WHERE failure_reason = $1 AND is_success = 0", reason) == 0 {
			t.Errorf("%s：新增 %d 筆紀錄，原因應為 %q", name, added, reason)
		}
	}
	for _, origin := range []string{otherSite, "null", site + ", " + site} {
		r := newRequest(t.Context(), "POST", loginPath, "", f.loginBody(t, d))
		r.Header.Set("Origin", origin)
		wantError(t, "來源 "+origin, f.serve(r), 403, "不被信任的請求來源")
	}
	attempt("空內容", fields{}, 400, "缺少認證資料", "")
	attempt("沒有挑戰碼", fields{"authentication": fields{}}, 400, "缺少認證資料", "")
	attempt("不存在的挑戰碼", fields{"authentication": fields{}, "challengeKey": "x"}, 400, msgBadChallenge, "")
	attempt("挑戰碼型別錯誤", fields{"authentication": fields{}, "challengeKey": 5}, 400, msgBadChallenge, "")
	attempt("不認得的裝置", f.loginBody(t, newDevice(t)), 401, msgNoCredential, "credential_not_found")
	attempt("沒有主人的 Passkey", f.loginBody(t, newDevice(t).enroll(t, f.db, "nobody")), 401, msgNoUser, "")
	attempt("停用的帳號", f.loginBody(t, newDevice(t).enroll(t, f.db, "off")), 403, msgDisabled, "account_disabled")

	key, _ := f.challenge(t, loginChallengePath, "")
	attempt("挑戰碼內容不同", fields{"challengeKey": key, "authentication": d.assertion("other", site)}, 401,
		"Passkey 驗證失敗：Unexpected ClientData challenge: other", "verification_failed")
	key, value := f.challenge(t, loginChallengePath, "")
	attempt("別的網站簽的", fields{"challengeKey": key, "authentication": d.assertion(value, otherSite)}, 401,
		"Passkey 驗證失敗：Unexpected ClientData origin: https://evil.example", "verification_failed")
	key, _ = f.challenge(t, loginChallengePath, "")
	attempt("沒有簽章資料", fields{"challengeKey": key, "authentication": fields{"id": d.id}}, 401,
		"Passkey 驗證失敗：Cannot read properties of undefined (reading 'authenticatorData')", "verification_failed")
	testdb.Exec(t, f.db, "UPDATE passkey_credentials SET counter = 50 WHERE credential_id = $1", d.id)
	key, value = f.challenge(t, loginChallengePath, "")
	attempt("計數器倒退", fields{"challengeKey": key, "authentication": d.assertionAt(value, site, 50)}, 401,
		"Passkey 驗證失敗：Unexpected authenticator counter: 50 (should be > 50)", "verification_failed")

	body := f.loginBody(t, d)
	f.advance(challengeTTL + time.Millisecond)
	attempt("過期的挑戰碼", body, 400, msgBadChallenge, "")
	if count(t, f.db, "login_sessions") != 0 || count(t, f.db, "login_audit_logs") != 0 {
		t.Error("失敗的登入不應留下工作階段或登入紀錄")
	}
}

// 正式環境兩個設定都沒有時，不能拿請求自帶的來源當成預期值。
func TestNoConfiguredOrigin(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, map[string]string{"ALLOWED_ORIGINS": ""})
	testdb.User(t, f.db, "u1")
	d := newDevice(t).enroll(t, f.db, "u1")
	wantError(t, "登入", f.do(t, "POST", loginPath, "", f.loginBody(t, d)), 403, "不被信任的請求來源")
	wantError(t, "復原", f.do(t, "POST", "/api/auth/recovery/verify", "", fields{}), 403, msgUntrusted)
	wantError(t, "首次設定", f.do(t, "POST", "/api/setup/passkey/challenge", "", fields{}), 403, msgUntrusted)
	cookie := f.session(t, "u1")
	key, value := f.challenge(t, accountChallengePath, cookie)
	r := newRequest(t.Context(), "POST", registerPath, cookie, fields{"challengeKey": key, "registration": newDevice(t).registration(value, site)})
	r.Header.Set("Authorization", "Bearer x") // 不做 CSRF 檢查的請求，仍沒有可信任的來源
	wantError(t, "註冊", f.serve(r), 500, msgNoOrigin)
}

func TestTurnstile(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, map[string]string{"CLOUDFLARE_TURNSTILE_SITE_KEY": "site", "CLOUDFLARE_TURNSTILE_SECRET_KEY": "secret"})
	testdb.User(t, f.db, "u1")
	d := newDevice(t).enroll(t, f.db, "u1")
	body := f.loginBody(t, d)
	wantError(t, "沒有驗證", f.do(t, "POST", loginPath, "", body), 403, "請先完成真人驗證")
	bad, good := `{"success":false}`, `{"success":true,"action":"login"}`
	f.turnstile.Store(&bad)
	body["turnstileToken"] = "t"
	wantError(t, "驗證失敗", f.do(t, "POST", loginPath, "", body), 403, "真人驗證失敗，請重新確認")
	if count(t, f.db, "login_attempt_logs WHERE failure_reason = 'turnstile_failed'") != 2 {
		t.Error("應留下兩筆失敗紀錄")
	}
	wantError(t, "復原也要驗證", f.do(t, "POST", "/api/auth/recovery/verify", "", fields{"email": "a@b.co", "code": strings.Repeat("A", 32), "turnstileToken": "t"}), 403, "真人驗證失敗，請重新確認")
	f.turnstile.Store(&good)
	delete(body, "turnstileToken")
	body["cf-turnstile-response"] = "t" // 被擋下時沒有用掉挑戰碼
	if w := f.do(t, "POST", loginPath, "", body); w.Code != 200 {
		t.Errorf("得到 %d %s", w.Code, w.Body)
	}
}

// 補預設分類失敗時仍能登入，也不能留下只補一半的資料。
func TestBackfillFailureKeepsLogin(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	testdb.Exec(t, f.db, `CREATE FUNCTION test_refuse() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RAISE EXCEPTION ''refused''; END'`)
	testdb.Exec(t, f.db, "CREATE TRIGGER test_refuse AFTER INSERT ON categories FOR EACH STATEMENT EXECUTE FUNCTION test_refuse()")
	if w := f.do(t, "POST", loginPath, "", f.loginBody(t, newDevice(t).enroll(t, f.db, "u1"))); w.Code != 200 {
		t.Fatalf("得到 %d %s", w.Code, w.Body)
	}
	if count(t, f.db, "categories") != 0 || count(t, f.db, "login_sessions") != 1 {
		t.Error("應登入成功且沒有分類")
	}
}

// 工作階段寫不進去時，計數器與預設分類也要一起還原。
func TestLoginIsOneTransaction(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	d := newDevice(t).enroll(t, f.db, "u1")
	testdb.Exec(t, f.db, `CREATE FUNCTION test_refuse() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RAISE EXCEPTION ''refused''; END'`)
	testdb.Exec(t, f.db, "CREATE TRIGGER test_refuse AFTER INSERT ON login_sessions FOR EACH ROW EXECUTE FUNCTION test_refuse()")
	if w := f.do(t, "POST", loginPath, "", f.loginBody(t, d)); w.Code != 500 || w.Header().Get("Set-Cookie") != "" {
		t.Errorf("得到 %d %s", w.Code, w.Body)
	}
	if count(t, f.db, "categories") != 0 || count(t, f.db, "login_audit_logs") != 0 || count(t, f.db, "login_attempt_logs") != 0 || count(t, f.db, "passkey_credentials WHERE counter = 0") != 1 {
		t.Error("失敗的登入留下了資料")
	}
}

// CON-06：同一個挑戰碼同時登入，只有一個成功。
func TestSameChallengeOnce(t *testing.T) {
	s := testdb.NewSize(t, testdb.Workers)
	f := setup(t, s, nil)
	testdb.User(t, s, "u1")
	body := f.loginBody(t, newDevice(t).enroll(t, s, "u1"))
	testdb.Warm(t, s, testdb.Workers)
	got := testdb.Statuses(testdb.Contend(t, s, f.http, func(int) *http.Request { return newRequest(t.Context(), "POST", loginPath, "", body) }))
	if got[200] != 1 || got[400] != testdb.Workers-1 || count(t, s, "login_sessions") != 1 {
		t.Errorf("得到 %v", got)
	}
}

// 複製出來的 Passkey 各拿一個有效的挑戰碼、簽同一個計數器，只能有一個成功。
// 對照組只用驗證時讀到的計數器，不在上鎖後重新檢查。
func TestClonedPasskeyConcurrently(t *testing.T) {
	testdb.LockCases(t, []string{"passkey_credentials"}, func(t *testing.T, s *store.Store, locked bool) {
		f := setup(t, s, nil)
		testdb.User(t, s, "u1")
		d := newDevice(t)
		d.count = 5
		d.enroll(t, s, "u1")
		handler := f.http
		if !locked {
			handler = http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				var stored int64
				if s.Pool.QueryRow(r.Context(), "SELECT counter FROM passkey_credentials").Scan(&stored) != nil || stored >= 6 {
					w.WriteHeader(401)
					return
				}
				if _, err := s.Pool.Exec(r.Context(), "UPDATE passkey_credentials SET counter = 6"); err != nil {
					w.WriteHeader(500)
				}
			})
		}
		got := testdb.Statuses(testdb.Contend(t, s, handler, func(int) *http.Request {
			key, value := f.challenges.issue(forLogin, "", "")
			return newRequest(t.Context(), "POST", loginPath, "", fields{"challengeKey": key, "authentication": d.assertionAt(value, site, 6)})
		}))
		t.Logf("上鎖=%v：%v", locked, got)
		if locked && (got[200] != 1 || got[401] != testdb.Workers-1 || count(t, s, "login_sessions") != 1) {
			t.Errorf("上鎖後應只有一個成功，得到 %v", got)
		}
		if !locked && got[200] < 2 {
			t.Error("對照組沒有重現重複登入")
		}
	})
}

// 有些裝置的計數器永遠是 0，同一個人從好幾個裝置同時登入都要成功，預設分類只補一份。
func TestManyLoginsTogether(t *testing.T) {
	s := testdb.NewSize(t, testdb.Workers)
	f := setup(t, s, nil)
	testdb.User(t, s, "u1")
	d := newDevice(t).enroll(t, s, "u1")
	testdb.Warm(t, s, testdb.Workers)
	got := testdb.Statuses(testdb.Contend(t, s, f.http, func(int) *http.Request {
		key, value := f.challenges.issue(forLogin, "", "")
		return newRequest(t.Context(), "POST", loginPath, "", fields{"challengeKey": key, "authentication": d.assertionAt(value, site, 0)})
	}))
	if got[200] != testdb.Workers || count(t, s, "login_sessions") != testdb.Workers {
		t.Errorf("得到 %v", got)
	}
	if n := count(t, s, "(SELECT 1 FROM categories GROUP BY type, parent_id, name HAVING count(*) > 1) x"); n != 0 {
		t.Errorf("有 %d 種重複的預設分類", n)
	}
}

// 登入、帳號、復原與首次設定的挑戰碼互相不能通用，拿錯用途時也會作廢。
func TestChallengesDoNotMix(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	for from := range purposes {
		for to := range purposes {
			key, value := f.challenges.issue(from, "u1", "b")
			got, ok := f.challenges.take(to, key)
			if ok != (from == to) || got.value != value {
				t.Errorf("用途 %d 的挑戰碼用在 %d：%v", from, to, ok)
			}
			if _, again := f.challenges.take(from, key); again {
				t.Errorf("用途 %d 的挑戰碼可以再用一次", from)
			}
		}
	}
	for range maxChallenges + 5 {
		f.challenges.issue(forLogin, "", "")
	}
	if n := f.challenges[forLogin].Len(); n != maxChallenges {
		t.Errorf("挑戰碼有 %d 筆，應有上限", n)
	}
}

func TestChallengeShape(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	w := httptest.NewRecorder()
	f.http.ServeHTTP(w, newRequest(t.Context(), "GET", loginChallengePath, "", nil))
	out := decode(t, w)
	if len(out) != 2 || len(out["key"].(string)) != 36 || len(out["challenge"].(string)) != 24 {
		t.Errorf("得到 %s", w.Body)
	}
}
