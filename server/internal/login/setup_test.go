package login

import (
	"bytes"
	"context"
	"fmt"
	"maps"
	"net/http"
	"regexp"
	"strings"
	"testing"
	"testing/synctest"
	"time"

	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const (
	setupChallengePath = "/api/setup/passkey/challenge"
	setupRegisterPath  = "/api/setup/passkey/register"
	setupTokenValue    = "operator-chosen-token-0123456789abcdef"
	msgInitialised     = "系統已完成初始化"
)

func TestSetupInputMatchesNode(t *testing.T) {
	for i, c := range golden.Load[struct {
		Email       any    `json:"email"`
		DisplayName any    `json:"displayName"`
		Token       string `json:"token"`
		Hash        string `json:"hash"`
		Error       string `json:"error"`
		Out         *struct {
			Email       string `json:"email"`
			DisplayName string `json:"displayName"`
		} `json:"out"`
	}](t, "setup-input") {
		got, problem := checkSetupIdentity(c.Email, c.DisplayName)
		if problem != c.Error || hashSetupToken(c.Token) != c.Hash || c.Out != nil && (got.email != c.Out.Email || got.displayName != c.Out.DisplayName) {
			t.Fatalf("第 %d 組得到 %+v %q，應為 %+v", i, got, problem, c)
		}
	}
}

func TestSetupThrottle(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		l := newSetupLimits()
		for i := range 9 {
			if got := l.allow("1.1.1.1"); got != (i < 8) {
				t.Errorf("同一個來源第 %d 次得到 %v", i+1, got)
			}
		}
		for i := range 32 { // 全站已用 9 次
			if got := l.allow(fmt.Sprint("ip", i)); got != (i < 31) {
				t.Errorf("換來源的第 %d 次得到 %v", i+1, got)
			}
		}
		time.Sleep(throttleWindow + time.Millisecond)
		if !l.allow("1.1.1.1") {
			t.Error("超過 15 分鐘應恢復")
		}
	})
}

func (f *fixture) ensure(t *testing.T) *SetupToken {
	t.Helper()
	token, err := f.EnsureSetupBootstrapToken(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	return token
}

func TestEnsureSetupToken(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	f := setup(t, db, nil)
	first := f.ensure(t)
	var out bytes.Buffer
	if err := first.Print(&out); err != nil {
		t.Fatal(err)
	}
	shape := regexp.MustCompile(`^\[setup\] 尚未初始化：請開啟 /setup 並輸入下列一次性初始化憑證（僅顯示一次，請妥善保存）\n\[setup\] token: (ap-setup-[A-Za-z0-9_-]{32})\n\[setup\] 到期時間: 2026-12-24T20:07:18\.123Z\n$`)
	m := shape.FindStringSubmatch(out.String())
	if m == nil {
		t.Fatalf("得到 %q", out.String())
	}
	if text := fmt.Sprintf("%v %+v %s", first, first, first); strings.Contains(text, m[1]) {
		t.Error("一般輸出不能帶出憑證")
	}
	valid := func(token string) bool {
		t.Helper()
		hash, err := f.verifySetupToken(t.Context(), token)
		if err != nil {
			t.Fatal(err)
		}
		return hash != ""
	}
	if !valid(" "+m[1]+" ") || valid(m[1]+"x") || valid("") || valid(strings.Repeat("x", 257)) {
		t.Error("憑證檢查錯誤")
	}
	if count(t, db, "system_bootstrap WHERE token_hash LIKE '%ap-setup%'") != 0 {
		t.Error("資料庫不能存明文")
	}
	f.advance(24*time.Hour - time.Millisecond)
	if !valid(m[1]) {
		t.Error("到期前應有效")
	}
	f.advance(time.Millisecond)
	if valid(m[1]) {
		t.Error("到期後應無效")
	}
	second := f.ensure(t)
	if second.token == first.token || !valid(second.token) || valid(m[1]) {
		t.Error("重新啟動要換新憑證")
	}

	f = setup(t, db, map[string]string{"SETUP_BOOTSTRAP_TOKEN": " " + setupTokenValue + " ", "SETUP_BOOTSTRAP_TTL_MINUTES": "1.5"})
	given := f.ensure(t)
	out.Reset()
	if err := given.Print(&out); err != nil || strings.Contains(out.String(), setupTokenValue) || !strings.Contains(out.String(), "SETUP_BOOTSTRAP_TOKEN") {
		t.Errorf("自訂的憑證不能印出：%q %v", out.String(), err)
	}
	if given.ExpiresAt != f.d.NowMS()+90_000 || !valid(setupTokenValue) || valid(second.token) {
		t.Errorf("到期時間 %d", given.ExpiresAt)
	}
	if _, err := setup(t, db, map[string]string{"SETUP_BOOTSTRAP_TOKEN": "too-short"}).EnsureSetupBootstrapToken(t.Context()); err == nil || strings.Contains(err.Error(), "too-short") {
		t.Errorf("太短的憑證應拒絕且不顯示內容，得到 %v", err)
	}
	testdb.User(t, db, "u1")
	if token := f.ensure(t); token != nil || valid(setupTokenValue) {
		t.Error("已有使用者時要關閉入口")
	}
	testdb.Exec(t, db, "DELETE FROM users")
	if f.ensure(t) != nil {
		t.Error("刪光使用者後也不能重開")
	}
}

func setupBody(extra fields) fields {
	body := fields{"token": setupTokenValue, "email": " First@Example.test ", "displayName": " 管理員 "}
	maps.Copy(body, extra)
	return body
}

func openSetup(t *testing.T, db *store.Store) *fixture {
	t.Helper()
	f := setup(t, db, map[string]string{"SETUP_BOOTSTRAP_TOKEN": setupTokenValue})
	f.ensure(t)
	return f
}

func TestSetupFlow(t *testing.T) {
	t.Parallel()
	f := openSetup(t, nil)
	want(t, "狀態", f.do(t, "GET", "/api/setup/status", "", nil), 200, `{"required":true,"tokenActive":true}`)
	out := decode(t, f.do(t, "POST", setupChallengePath, "", setupBody(nil)))
	user := out["user"].(fields)
	if user["name"] != "first@example.test" || user["displayName"] != "管理員" || len(user["id"].(string)) != 32 {
		t.Errorf("得到 %v", out)
	}
	d := newDevice(t)
	body := setupBody(fields{"challengeKey": out["key"], "registration": d.registration(out["challenge"].(string), site)})
	w := f.do(t, "POST", setupRegisterPath, "", body)
	admin := decode(t, w)["user"].(fields)
	if admin["id"] != user["id"] || admin["isAdmin"] != true || admin["isSuperAdmin"] != true || admin["email"] != "first@example.test" || w.Header().Get("Cache-Control") != "no-store" {
		t.Errorf("得到 %s", w.Body)
	}
	if got := f.do(t, "GET", "/api/passkeys", strings.Split(w.Header().Get("Set-Cookie"), ";")[0], nil); got.Code != 200 {
		t.Errorf("完成後應已登入，得到 %d", got.Code)
	}
	if got := testdb.One[string](t, f.db, `SELECT concat_ws('/', left(password_hash, 9), has_password, is_active, token_version, timezone, theme_mode, role, admin_role, google_id, passkey_credentials, updated_at) FROM users`); got != "disabled:/0/1/0/Asia/Taipei/system/user/super//[]/0" {
		t.Errorf("使用者 %s", got)
	}
	if count(t, f.db, "categories") == 0 || count(t, f.db, "accounts") != 1 || count(t, f.db, "passkey_credentials WHERE user_id = $1", user["id"]) != 1 {
		t.Error("應建立預設資料與 Passkey")
	}
	want(t, "完成後的狀態", f.do(t, "GET", "/api/setup/status", "", nil), 200, `{"required":false,"tokenActive":false}`)
	testdb.Exec(t, f.db, "DELETE FROM users")
	wantError(t, "刪光使用者後領取挑戰碼", f.do(t, "POST", setupChallengePath, "", setupBody(nil)), 404, msgInitialised)
	wantError(t, "刪光使用者後註冊", f.do(t, "POST", setupRegisterPath, "", body), 404, msgInitialised)
	if got := actions(t, f.db); got != `setup_complete:success:{}` {
		t.Errorf("稽核 %s", got)
	}
}

func TestSetupRejections(t *testing.T) {
	t.Parallel()
	f := openSetup(t, nil)
	ip := 0
	try := func(name, path string, body fields, status int, message, reason string) {
		t.Helper()
		ip++
		r := newRequest(t.Context(), "POST", path, "", body)
		r.Header.Set("X-Forwarded-For", fmt.Sprintf("198.51.100.%d", ip))
		w := f.serve(r)
		wantError(t, name, w, status, message)
		if w.Header().Get("Cache-Control") != "no-store" {
			t.Errorf("%s：不應留在快取", name)
		}
		if got := count(t, f.db, "data_operation_audit_log WHERE metadata = $1", `{"reason":"`+reason+`"}`); (reason != "") != (got == 1) {
			t.Errorf("%s：稽核 %d 筆", name, got)
		}
		testdb.Exec(t, f.db, "DELETE FROM data_operation_audit_log")
	}
	try("沒有憑證", setupChallengePath, fields{}, 401, msgBadSetupToken, "invalid_token")
	try("信箱錯誤", setupChallengePath, setupBody(fields{"email": "nope"}), 400, "請輸入有效的電子郵件", "")
	try("沒有名稱", setupChallengePath, setupBody(fields{"displayName": " "}), 400, "請輸入顯示名稱", "")
	try("缺少資料", setupRegisterPath, fields{}, 400, msgNoRegistration, "")
	hash := hashSetupToken(setupTokenValue)
	register := func(p purpose, binding, origin string, extra fields) fields {
		key, value := f.challenges.issue(p, "new-user", binding)
		body := setupBody(fields{"challengeKey": key, "registration": newDevice(t).registration(value, origin)})
		maps.Copy(body, extra)
		return body
	}
	try("註冊時憑證錯誤", setupRegisterPath, register(forSetup, hash, site, fields{"token": "x"}), 401, msgBadSetupToken, "invalid_token")
	try("登入用的挑戰碼", setupRegisterPath, register(forLogin, hash, site, nil), 400, msgBadChallenge, "invalid_challenge")
	try("換憑證前的挑戰碼", setupRegisterPath, register(forSetup, "old", site, nil), 400, msgBadChallenge, "invalid_challenge")
	try("註冊時信箱錯誤", setupRegisterPath, register(forSetup, hash, site, fields{"email": ""}), 400, "請輸入有效的電子郵件", "")
	try("別的網站", setupRegisterPath, register(forSetup, hash, otherSite, nil), 400, msgRegisterBad, "passkey_verification_failed")
	d := newDevice(t).enroll(t, f.db, "ghost")
	key, value := f.challenges.issue(forSetup, "new-user", hash)
	try("重複的 Passkey", setupRegisterPath, setupBody(fields{"challengeKey": key, "registration": d.registration(value, site)}), 400, msgDuplicate, "duplicate_credential")

	testdb.Exec(t, f.db, `CREATE FUNCTION test_refuse() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RAISE EXCEPTION ''refused''; END'`)
	testdb.Exec(t, f.db, "CREATE TRIGGER test_refuse AFTER INSERT ON login_sessions FOR EACH ROW EXECUTE FUNCTION test_refuse()")
	try("寫入失敗", setupRegisterPath, register(forSetup, hash, site, nil), 500, "初始化失敗，請重試", "internal_error")
	testdb.Exec(t, f.db, "DROP TRIGGER test_refuse ON login_sessions")
	if count(t, f.db, "users") != 0 || count(t, f.db, "categories") != 0 || count(t, f.db, "passkey_credentials") != 1 {
		t.Error("失敗時不能留下使用者、分類或 Passkey")
	}
	want(t, "失敗後憑證仍可再試", f.do(t, "GET", "/api/setup/status", "", nil), 200, `{"required":true,"tokenActive":true}`)

	r := newRequest(t.Context(), "POST", setupChallengePath, "", setupBody(nil))
	r.Header.Set("Origin", otherSite)
	wantError(t, "別的網站領取", f.serve(r), 403, msgUntrusted)
	for range 8 {
		f.do(t, "POST", setupChallengePath, "", fields{})
	}
	wantError(t, "猜太多次", f.do(t, "POST", setupChallengePath, "", setupBody(nil)), 429, msgTooMany)
	f.advance(24 * time.Hour)
	want(t, "憑證到期", f.do(t, "GET", "/api/setup/status", "", nil), 200, `{"required":true,"tokenActive":false}`)

	gone, cancel := context.WithCancel(t.Context())
	cancel()
	want(t, "查不到資料庫", f.serve(newRequest(gone, "GET", "/api/setup/status", "", nil)), 200, `{"required":false,"tokenActive":false}`)
}

// 沒有使用者不代表可以初始化：沒有啟動時建立的憑證就一律拒絕。
func TestNoUsersIsNotEnough(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	want(t, "狀態", f.do(t, "GET", "/api/setup/status", "", nil), 200, `{"required":true,"tokenActive":false}`)
	for _, token := range []any{nil, "", "guess", setupTokenValue} {
		wantError(t, "沒有憑證", f.do(t, "POST", setupChallengePath, "", setupBody(fields{"token": token})), 401, msgBadSetupToken)
	}
}

// CON-08：20 個人各拿有效的挑戰碼同時完成初始化，只建立一位管理員。
// 對照組先看使用者數再建立，沒有搶憑證那一步。
func TestOnlyOneFirstAdmin(t *testing.T) {
	testdb.LockCases(t, []string{"system_bootstrap", "users"}, func(t *testing.T, s *store.Store, locked bool) {
		f := openSetup(t, s)
		handler := f.http
		if !locked {
			handler = http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				var users int
				if err := s.Pool.QueryRow(r.Context(), "SELECT count(*) FROM users").Scan(&users); err != nil || users > 0 {
					w.WriteHeader(409)
					return
				}
				_, err := s.Pool.Exec(r.Context(), "INSERT INTO users (id, email, password_hash, display_name) VALUES ($1, $1, 'x', 'a')", r.Header.Get("X-Forwarded-For"))
				if err != nil {
					w.WriteHeader(500)
				}
			})
		}
		got := testdb.Statuses(testdb.Contend(t, s, handler, func(i int) *http.Request {
			key, value := f.challenges.issue(forSetup, fmt.Sprint("admin", i), hashSetupToken(setupTokenValue))
			r := newRequest(t.Context(), "POST", setupRegisterPath, "", setupBody(fields{"challengeKey": key, "registration": newDevice(t).registration(value, site)}))
			r.Header.Set("X-Forwarded-For", fmt.Sprintf("198.51.100.%d", i))
			return r
		}))
		users := count(t, s, "users")
		t.Logf("上鎖=%v：%v，建立 %d 位", locked, got, users)
		if locked && (got[200] != 1 || users != 1 || got[500] != 0 || count(t, s, "passkey_credentials") != 1 || count(t, s, "accounts") != 1 || count(t, s, "login_sessions") != 1) {
			t.Errorf("應只建立一位管理員，得到 %v", got)
		}
		if !locked && users < 2 {
			t.Error("對照組沒有重現重複建立")
		}
	})
}
