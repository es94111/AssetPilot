package login

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"net/http"
	"regexp"
	"slices"
	"strings"
	"testing"
	"testing/synctest"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const (
	verifyPath   = "/api/auth/recovery/verify"
	recoverPath  = "/api/auth/recovery/challenge"
	completePath = "/api/auth/recovery/complete"
)

func TestRecoveryCodeMatchesNode(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, map[string]string{"JWT_SECRET": "login-cases-secret-not-real"})
	for i, c := range golden.Load[struct {
		Input      any    `json:"input"`
		Normalized string `json:"normalized"`
		Hash       string `json:"hash"`
		Stored     string `json:"stored"`
		Version    int64  `json:"version"`
		Match      bool   `json:"match"`
	}](t, "recovery-code") {
		got := normalizeRecoveryCode(c.Input)
		if got != c.Normalized || hashRecoveryCode(got) != c.Hash || f.matchRecoveryCode(got, c.Stored, c.Version) != c.Match {
			t.Fatalf("第 %d 組 %q 得到 %q，應為 %+v", i, c.Input, got, c)
		}
	}
}

func TestGeneratedCodes(t *testing.T) {
	shape, seen := regexp.MustCompile(`^[0-9A-HJKMNP-TV-Z]{4}(-[0-9A-HJKMNP-TV-Z]{4}){7}$`), map[string]bool{}
	for range 1000 {
		code := generateRecoveryCode()
		messy := " " + strings.ReplaceAll(strings.ToLower(code), "-", " - ")
		if !shape.MatchString(code) || seen[code] || normalizeRecoveryCode(messy) != strings.ReplaceAll(code, "-", "") {
			t.Fatalf("得到 %q", code)
		}
		seen[code] = true
	}
}

// 換過 JWT_SECRET 後，舊版雜湊改用 RECOVERY_CODE_LEGACY_PEPPER。
func TestLegacyPepper(t *testing.T) {
	t.Parallel()
	const code = "01AB23CD45EF67GH89JKMNPQRSTVWXYZ"
	mac := hmac.New(sha256.New, []byte("old-secret"))
	mac.Write([]byte("recovery-code:" + code))
	hash, db := hex.EncodeToString(mac.Sum(nil)), testdb.New(t)
	for _, c := range []struct {
		env    map[string]string
		stored string
		want   bool
	}{
		{map[string]string{"JWT_SECRET": "old-secret"}, hash, true},
		{map[string]string{"JWT_SECRET": "new"}, hash, false},
		{map[string]string{"JWT_SECRET": "new", "RECOVERY_CODE_LEGACY_PEPPER": "old-secret"}, hash, true},
		{map[string]string{"JWT_SECRET": ""}, hash, false},
		{map[string]string{"JWT_SECRET": "old-secret"}, hash[:12], false},
	} {
		if got := setup(t, db, c.env).matchRecoveryCode(code, c.stored, 1); got != c.want {
			t.Errorf("%v 得到 %v", c.env, got)
		}
	}
}

func TestRecoveryThrottle(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		try := func(l recoveryLimits, n int, args func(i int) (ip, email, code string)) (allowed []bool) {
			for i := range n {
				allowed = append(allowed, l.allow(args(i)))
			}
			return allowed
		}
		repeat := func(ok int) []bool { return append(slices.Repeat([]bool{true}, ok), false) }
		id := func(kind string, i int) string { return fmt.Sprint(kind, i) }
		code := newRecoveryLimits()
		if got := try(code, 4, func(i int) (string, string, string) { return id("ip", i), id("mail", i), "SAME" }); !slices.Equal(got, repeat(3)) {
			t.Errorf("同一個復原碼 %v", got)
		}
		if got := try(newRecoveryLimits(), 6, func(i int) (string, string, string) { return id("ip", i), "same", id("code", i) }); !slices.Equal(got, repeat(5)) {
			t.Errorf("同一個帳號 %v", got)
		}
		if got := try(newRecoveryLimits(), 11, func(i int) (string, string, string) { return "same", id("mail", i), id("code", i) }); !slices.Equal(got, repeat(10)) {
			t.Errorf("同一個來源 %v", got)
		}
		time.Sleep(throttleWindow)
		if code.allow("x", "x", "SAME") {
			t.Error("剛好 15 分鐘仍應限制")
		}
		time.Sleep(time.Millisecond)
		if !code.allow("x", "x", "SAME") {
			t.Error("超過 15 分鐘應恢復")
		}
	})
}

func (f *fixture) codes(t *testing.T, cookie string) []string {
	t.Helper()
	var codes []string
	for _, v := range decode(t, f.do(t, "POST", codesPath, cookie, fields{}))["codes"].([]any) {
		codes = append(codes, v.(string))
	}
	return codes
}

func actions(t *testing.T, db *store.Store) string {
	t.Helper()
	return testdb.One[string](t, db, "SELECT COALESCE(string_agg(action || ':' || result || ':' || metadata, ' ' ORDER BY action, result), '') FROM data_operation_audit_log")
}

func TestRecoveryCodesAPI(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	cookie := f.session(t, "u1")
	w := f.do(t, "GET", codesPath, cookie, nil)
	want(t, "還沒有產生", w, 200, `{"generated":false,"remaining":0,"total":0,"createdAt":null}`)
	if w.Header().Get("Cache-Control") != "no-store" {
		t.Error("不應留在快取")
	}
	first := f.codes(t, cookie)
	f.advance(time.Second)
	second := f.codes(t, cookie)
	if len(first) != 10 || len(second) != 10 || slices.Contains(second, first[0]) {
		t.Errorf("得到 %d、%d 個", len(first), len(second))
	}
	want(t, "狀態", f.do(t, "GET", codesPath, cookie, nil), 200, fmt.Sprintf(`{"generated":true,"remaining":10,"total":10,"createdAt":%d}`, f.d.NowMS()))
	if got := actions(t, f.db); got != `recovery_codes_generate:success:{"recovery_code_count":10} recovery_codes_regenerate:success:{"recovery_code_count":10}` {
		t.Errorf("稽核 %s", got)
	}
	verify := fields{"email": " U1@Example.test ", "code": strings.ToLower(second[3])}
	wantError(t, "舊的一組已作廢", f.do(t, "POST", verifyPath, "", fields{"email": "u1@example.test", "code": first[0]}), 401, msgWrongCode)
	want(t, "新的一組", f.do(t, "POST", verifyPath, "", verify), 200, `{"success":true,"expiresInSeconds":600}`)
	f.codes(t, cookie)
	if count(t, f.db, "account_recovery_sessions WHERE revoked_at = 0") != 0 {
		t.Error("重新產生時，進行中的復原也要失效")
	}
}

// beginRecovery 通過復原碼，回傳復原 Cookie。
func (f *fixture) beginRecovery(t *testing.T, email, code string) string {
	t.Helper()
	w := f.do(t, "POST", verifyPath, "", fields{"email": email, "code": code})
	decode(t, w)
	cookie := w.Header().Get("Set-Cookie")
	if !strings.HasSuffix(cookie, "; Path=/api/auth/recovery; Expires=Wed, 23 Dec 2026 20:17:18 GMT; Max-Age=600; HttpOnly; Secure; SameSite=Strict") {
		t.Errorf("Cookie %s", cookie)
	}
	return strings.Split(cookie, ";")[0]
}

func (f *fixture) completeBody(t *testing.T, cookie string, d *device) fields {
	t.Helper()
	key, value := f.challenge(t, recoverPath, cookie)
	return fields{"challengeKey": key, "registration": d.registration(value, site)}
}

func TestRecoveryFlow(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	old, cookie := newDevice(t).enroll(t, f.db, "u1"), f.session(t, "u1")
	code := f.codes(t, cookie)[0]
	recovery := f.beginRecovery(t, "u1@example.test", code)
	if w := f.do(t, "GET", "/api/passkeys", strings.Replace(recovery, "recoveryToken", "authToken", 1), nil); w.Code != 401 {
		t.Errorf("復原憑證不能當成登入，得到 %d", w.Code)
	}
	w := f.do(t, "GET", recoverPath, recovery, nil)
	if user := decode(t, w)["user"].(fields); user["id"] != "u1" || user["name"] != "u1@example.test" || user["displayName"] != "u1@example.test" {
		t.Errorf("得到 %s", w.Body)
	}
	wantError(t, "沒有 Cookie", f.do(t, "GET", recoverPath, "", nil), 401, msgNoRecovery)
	wantError(t, "Cookie 錯誤", f.do(t, "GET", recoverPath, "recoveryToken=x", nil), 401, msgNoRecovery)
	wantError(t, "完成時沒有 Cookie", f.do(t, "POST", completePath, "", fields{}), 401, msgNoRecovery)
	wantError(t, "缺少資料", f.do(t, "POST", completePath, recovery, fields{}), 400, msgNoRegistration)

	fresh := newDevice(t)
	key, value := f.challenges.issue(forAccount, "u1", "")
	wantError(t, "帳號用的挑戰碼", f.do(t, "POST", completePath, recovery, fields{"challengeKey": key, "registration": fresh.registration(value, site)}), 400, msgBadChallenge)
	key, value = f.challenges.issue(forRecovery, "u1", "other-session")
	wantError(t, "別次復原的挑戰碼", f.do(t, "POST", completePath, recovery, fields{"challengeKey": key, "registration": fresh.registration(value, site)}), 400, msgBadChallenge)
	key, _ = f.challenge(t, recoverPath, recovery)
	wantError(t, "簽錯挑戰碼", f.do(t, "POST", completePath, recovery, fields{"challengeKey": key, "registration": fresh.registration("other", site)}), 400, msgRegisterBad)
	wantError(t, "已註冊的 Passkey", f.do(t, "POST", completePath, recovery, f.completeBody(t, recovery, old)), 400, msgDuplicate)
	r := newRequest(t.Context(), "POST", completePath, recovery, fields{})
	r.Header.Set("Origin", otherSite)
	wantError(t, "別的網站", f.serve(r), 403, msgUntrusted)
	if count(t, f.db, "account_recovery_codes WHERE used_at = 0 AND revoked_at = 0") != 10 || count(t, f.db, "passkey_credentials") != 1 {
		t.Fatal("失敗時復原碼要能再試，也不能留下 Passkey")
	}

	body := f.completeBody(t, recovery, fresh)
	body["removeOtherPasskeys"], body["deviceName"] = true, " 新手機 "
	w = f.do(t, "POST", completePath, recovery, body)
	if out := decode(t, w); out["removedPasskeys"] != 1.0 || out["revokedApiTokens"] != 0.0 || out["revokedAiConnections"] != 0.0 || out["user"].(fields)["id"] != "u1" || out["currentLogin"].(fields)["loginMethod"] != "passkey" {
		t.Errorf("得到 %s", w.Body)
	}
	cookies := w.Header().Values("Set-Cookie")
	if len(cookies) != 2 || !strings.HasPrefix(cookies[0], "authToken=ey") || cookies[1] != "recoveryToken=; Path=/api/auth/recovery; Max-Age=0" {
		t.Errorf("Cookie %q", cookies)
	}
	if got := testdb.One[string](t, f.db, "SELECT credential_id || device_name FROM passkey_credentials"); got != fresh.id+"新手機" {
		t.Errorf("剩下 %s", got)
	}
	if count(t, f.db, "account_recovery_codes WHERE used_at > 0") != 1 || count(t, f.db, "account_recovery_codes WHERE used_at = 0 AND revoked_at = 0") != 0 {
		t.Error("用過一個後，其餘復原碼要一併作廢")
	}
	if w := f.do(t, "GET", "/api/passkeys", cookie, nil); w.Code != 401 {
		t.Errorf("先前的登入應失效，得到 %d", w.Code)
	}
	if w := f.do(t, "GET", "/api/passkeys", strings.Split(cookies[0], ";")[0], nil); w.Code != 200 {
		t.Errorf("復原後的登入應有效，得到 %d", w.Code)
	}
	wantError(t, "同一次復原不能再用", f.do(t, "GET", recoverPath, recovery, nil), 401, msgNoRecovery)
	wantError(t, "復原碼不能再用", f.do(t, "POST", verifyPath, "", fields{"email": "u1@example.test", "code": code}), 401, msgWrongCode)
	if got := actions(t, f.db); got != `recovery_codes_generate:success:{"recovery_code_count":10} recovery_complete:failure:{} recovery_complete:success:{"disabled_webhook_count":0,"removed_passkey_count":1,"removed_push_subscription_count":0,"revoked_ai_connection_count":0,"revoked_api_token_count":0,"unlinked_google":false} recovery_session_start:success:{}` {
		t.Errorf("稽核 %s", got)
	}
}

func TestRecoveryVerifyRejections(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	testdb.User(t, f.db, "off")
	code, offCode := f.codes(t, f.session(t, "u1"))[0], f.codes(t, f.session(t, "off"))[0]
	testdb.Exec(t, f.db, "UPDATE users SET is_active = 0 WHERE id = 'off'")
	try := func(name string, body fields, status int, message string) {
		t.Helper()
		w := f.do(t, "POST", verifyPath, "", body)
		wantError(t, name, w, status, message)
		if w.Header().Get("Set-Cookie") != "" || w.Header().Get("Cache-Control") != "no-store" {
			t.Errorf("%s：標頭 %v", name, w.Header())
		}
	}
	try("空內容", fields{}, 401, msgWrongCode)
	try("太短", fields{"email": "u1@example.test", "code": "ABCD-EFGH-JKM"}, 401, msgWrongCode)
	try("沒有這個帳號", fields{"email": "x@example.test", "code": code}, 401, msgWrongCode)
	try("停用的帳號", fields{"email": "off@example.test", "code": offCode}, 401, msgWrongCode)
	wrong := fields{"email": "u1@example.test", "code": strings.Repeat("Z", 32)}
	for range 3 {
		try("錯誤的復原碼", wrong, 401, msgWrongCode)
	}
	try("猜太多次", wrong, 429, msgTooMany)
	try("帳號還有一次", fields{"email": "u1@example.test", "code": strings.Repeat("Y", 32)}, 401, msgWrongCode)
	try("正確的也要等", fields{"email": "U1@example.test", "code": code}, 429, msgTooMany)
	if count(t, f.db, "account_recovery_sessions") != 0 || strings.Contains(actions(t, f.db), "recovery_session") {
		t.Error("失敗時不應開始復原")
	}
}

func TestRecoverySessionExpires(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	codes := f.codes(t, f.session(t, "u1"))
	first := f.beginRecovery(t, "u1@example.test", codes[0])
	second := f.beginRecovery(t, "u1@example.test", codes[1])
	wantError(t, "重新開始後，前一次失效", f.do(t, "GET", recoverPath, first, nil), 401, msgNoRecovery)
	f.advance(recoveryTTL - time.Millisecond)
	if w := f.do(t, "GET", recoverPath, second, nil); w.Code != 200 {
		t.Errorf("到期前得到 %d", w.Code)
	}
	f.advance(time.Millisecond)
	wantError(t, "剛好到期", f.do(t, "GET", recoverPath, second, nil), 401, msgNoRecovery)
}

// CON-07：同一個復原碼同時完成 20 次，只有一次成功。對照組先查再寫，不看影響筆數。
func TestRecoveryCodeUsedOnce(t *testing.T) {
	testdb.LockCases(t, []string{"account_recovery_codes", "passkey_credentials"}, func(t *testing.T, s *store.Store, locked bool) {
		f := setup(t, s, nil)
		testdb.User(t, s, "u1")
		recovery := f.beginRecovery(t, "u1@example.test", f.codes(t, f.session(t, "u1"))[0])
		session := testdb.One[string](t, s, "SELECT id FROM account_recovery_sessions")
		handler := f.http
		if !locked {
			codeID := testdb.One[string](t, s, "SELECT code_id FROM account_recovery_sessions")
			handler = http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				usable, err := dbq.New(s.Pool).LoginRecoveryCodeUsable(r.Context(), dbq.LoginRecoveryCodeUsableParams{ID: codeID, UserID: "u1"})
				if err != nil || !usable {
					w.WriteHeader(409)
				} else if _, err := s.Pool.Exec(r.Context(), "UPDATE account_recovery_codes SET used_at = 1 WHERE id = $1", codeID); err != nil {
					w.WriteHeader(500)
				}
			})
		}
		got := testdb.Statuses(testdb.Contend(t, s, handler, func(int) *http.Request {
			key, value := f.challenges.issue(forRecovery, "u1", session)
			return newRequest(t.Context(), "POST", completePath, recovery, fields{"challengeKey": key, "registration": newDevice(t).registration(value, site)})
		}))
		t.Logf("上鎖=%v：%v", locked, got)
		if locked && (got[200] != 1 || got[200]+got[409]+got[401] != testdb.Workers || count(t, s, "passkey_credentials") != 1 || count(t, s, "login_sessions WHERE revoked_at = 0") != 1) {
			t.Errorf("應只成功一次，得到 %v", got)
		}
		if !locked && got[200] < 2 {
			t.Error("對照組沒有重現重複使用")
		}
	})
}

// 同時按 20 次產生，最後只能有一組有效。對照組不鎖 users。
func TestRecoveryCodesRegeneratedTogether(t *testing.T) {
	testdb.LockCases(t, []string{"account_recovery_codes"}, func(t *testing.T, s *store.Store, locked bool) {
		f := setup(t, s, nil)
		testdb.User(t, s, "u1")
		cookie := f.session(t, "u1")
		testdb.Race(t, s, func(int) {
			if locked {
				if w := f.serve(newRequest(t.Context(), "POST", codesPath, cookie, fields{})); w.Code != 200 || !strings.Contains(w.Body.String(), `"total":10`) {
					t.Errorf("得到 %d %s", w.Code, w.Body)
				}
				return
			}
			err := s.InTx(t.Context(), func(tx pgx.Tx) error {
				batch := dbq.LoginInsertRecoveryCodesParams{UserID: "u1", Now: 1}
				for range recoveryCodeCount {
					batch.Ids, batch.CodeHashes = append(batch.Ids, ids.New()), append(batch.CodeHashes, ids.New())
				}
				_, _, err := replaceCodes(t.Context(), tx, batch)
				return err
			})
			if err != nil {
				t.Error(err)
			}
		})
		active := count(t, s, "account_recovery_codes WHERE revoked_at = 0")
		t.Logf("上鎖=%v：有效 %d 個", locked, active)
		if locked && active != recoveryCodeCount {
			t.Errorf("有效的復原碼有 %d 個", active)
		}
		if !locked && active <= recoveryCodeCount {
			t.Error("對照組沒有重現多組同時有效")
		}
	})
}

// 同時驗證 20 次復原碼，只留下最後一次復原。對照組不鎖 users。
func TestOneRecoverySessionAtATime(t *testing.T) {
	testdb.LockCases(t, []string{"account_recovery_sessions"}, func(t *testing.T, s *store.Store, locked bool) {
		f := setup(t, s, nil)
		testdb.User(t, s, "u1")
		f.codes(t, f.session(t, "u1"))
		code := testdb.One[string](t, s, "SELECT id FROM account_recovery_codes LIMIT 1")
		start := f.startRecovery
		if !locked {
			start = func(ctx context.Context, userID, codeID, ip string) (string, error) {
				id := ids.New()
				return id, s.InTx(ctx, func(tx pgx.Tx) error {
					_, err := openRecovery(ctx, dbq.New(tx), dbq.LoginInsertRecoverySessionParams{ID: id, UserID: userID, CodeID: codeID, TokenHash: id, IpAddress: &ip, CreatedAt: 1, ExpiresAt: 2})
					return err
				})
			}
		}
		testdb.Race(t, s, func(int) {
			if token, err := start(t.Context(), "u1", code, "ip"); err != nil || token == "" {
				t.Errorf("得到 %q %v", token, err)
			}
		})
		active := count(t, s, "account_recovery_sessions WHERE revoked_at = 0")
		t.Logf("上鎖=%v：進行中 %d 次", locked, active)
		if locked != (active == 1) {
			t.Errorf("進行中的復原有 %d 次", active)
		}
	})
}
