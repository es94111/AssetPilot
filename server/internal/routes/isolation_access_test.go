package routes_test

import (
	"fmt"
	"net/http"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// isoPublic 是不必登入就能用的操作，值是理由。沒有列在這裡的，未登入一律要得到 401。
var isoPublic = map[string]string{
	"GET /api/config": "登入頁的設定", "GET /api/health": "健康檢查", "GET /api/sentry-config": "前端監控設定",
	"POST /api/i18n/locale": "切換語言", "POST /monitoring": "前端錯誤轉送",
	"POST /api/ledgers/invitations/preview": "登入前要知道用哪個信箱",
	"POST /api/auth/logout":                 "登出", "GET /api/auth/google/state": "登入", "POST /api/auth/google": "登入",
	"GET /api/auth/apple/state": "原生 Apple 登入", "POST /api/auth/apple": "原生 Apple 登入",
	"POST /api/auth/apple/start": "開始網頁 Apple 登入", "POST /api/auth/apple/callback": "Apple 授權回呼",
	"GET /api/auth/passkey/challenge": "登入", "POST /api/auth/passkey/login": "登入", "POST /api/app/auth-ticket/exchange": "登入",
	"GET /api/app/integrity/nonce":   "App 登入前的完整性檢查",
	"POST /api/auth/recovery/verify": "復原", "GET /api/auth/recovery/challenge": "復原", "POST /api/auth/recovery/complete": "復原",
	"GET /api/setup/status": "首次設定", "POST /api/setup/passkey/challenge": "首次設定", "POST /api/setup/passkey/register": "首次設定",
	"POST /api/oauth/register": "AI 工具", "POST /api/oauth/token": "AI 工具", "POST /api/oauth/revoke": "AI 工具",
	"OPTIONS /api/oauth/register": "預檢", "OPTIONS /api/oauth/token": "預檢", "OPTIONS /api/oauth/revoke": "預檢", "OPTIONS /api/mcp": "預檢",
}

// isoCookieOnly 只在入口看有沒有 Cookie，內容無效也會放行。都沒有個人資料，也已另外回報。
var isoCookieOnly = map[string]bool{
	"GET /api/external-apis": true, "GET /api/app/version": true,
}

func isoIsPublic(op string, status int) bool {
	return isoPublic[op] != "" || strings.Contains(op, " /.well-known/") || status == http.StatusGone // 已退役的操作
}

func isoTarget(op string) string {
	_, path, _ := strings.Cut(op, " ")
	return isoParam.ReplaceAllString(path, "x")
}

// 沒有登入、登入已撤銷、帳號停用、token_version 改變、登入過期之後，每一個操作都要立刻失效。
// API Token 撤銷、過期或帳號停用之後，/api/v1 也一樣。
func TestEveryOperationNeedsLogin(t *testing.T) {
	t.Parallel()
	for name, statements := range map[string][]string{
		"沒有登入":  nil,
		"登入已撤銷": {"UPDATE login_sessions SET revoked_at = 1", "UPDATE api_tokens SET revoked_at = 1"},
		"帳號停用":  {"UPDATE users SET is_active = 0"},
		"版本改變":  {"UPDATE users SET token_version = token_version + 1", "UPDATE api_tokens SET revoked_at = 1"},
		"登入過期":  {"UPDATE login_sessions SET expires_at = 1", "UPDATE api_tokens SET expires_at = 1"},
	} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			v := isoNew(t)
			v.Token("jia")
			token, user := isoToken(t, v.s, "jia", 0), "jia"
			for _, sql := range statements {
				testdb.Exec(t, v.s, sql)
			}
			if statements == nil {
				user, token = "", "ap_api_x"
			}
			checked := 0
			for i, op := range v.Router.Owned() {
				method, _, _ := strings.Cut(op, " ")
				headers, who := []string{"X-Forwarded-For", fmt.Sprintf("10.9.%d.%d", i>>8, i&255)}, user
				if strings.Contains(op, " /api/v1/") {
					headers, who = append(headers, "Authorization", "Bearer "+token), ""
				}
				if strings.HasSuffix(op, " /api/mcp") { // AI 工具不送 Origin，也不看登入 Cookie
					headers = append(headers, "Origin", "")
				}
				w := v.Do(who, method, isoTarget(op), []byte("{}"), headers...)
				if isoIsPublic(op, w.Code) || statements != nil && isoCookieOnly[op] {
					continue
				}
				checked++
				if w.Code != http.StatusUnauthorized {
					t.Errorf("%s 得到 %d %s", op, w.Code, w.Body)
				}
			}
			t.Logf("核對 %d 個操作", checked)
		})
	}
}

// 換一種網址寫法不能避開登入檢查。
func TestOddPaths(t *testing.T) {
	t.Parallel()
	v := isoNew(t)
	n := 0
	for _, op := range v.Router.Owned() {
		method, _, _ := strings.Cut(op, " ")
		path := isoTarget(op)
		for name, target := range map[string]string{
			"大寫": strings.ToUpper(path), "編碼一個字": strings.Replace(path, "/a", "/%61", 1), "編碼斜線": strings.Replace(path, "/api/", "/api%2F", 1),
			"雙斜線": strings.Replace(path, "/api/", "/api//", 1), "點": strings.Replace(path, "/api/", "/api/./", 1), "結尾斜線": path + "/",
			"借公開路徑": "/api/v1/.." + strings.TrimPrefix(path, "/api"), "借公開路徑（編碼）": "/api/v1/%2e%2e" + strings.TrimPrefix(path, "/api"),
			"借公開路徑（編碼斜線）": "/api/v1/..%2f" + strings.TrimPrefix(path, "/api/"), "分號": path + ";x", "HEAD": path,
		} {
			send := method
			if name == "HEAD" {
				if method != "GET" {
					continue
				}
				send = "HEAD"
			}
			n++
			w := v.Do("", send, target, []byte("{}"), "X-Forwarded-For", fmt.Sprintf("10.8.%d.%d", n>>8, n&255))
			if w.Code < 300 && !isoIsPublic(op, w.Code) {
				t.Errorf("%s（%s）%s 沒有登入卻得到 %d", op, name, target, w.Code)
			}
		}
	}
	t.Logf("送出 %d 個網址", n)
}

// 後台的每個操作：一般使用者 403；唯讀管理員不能寫入，也不能匯出稽核或看備份設定。
func TestAdminOnly(t *testing.T) {
	t.Parallel()
	v := isoNew(t)
	testapp.User(t, v.s, "reader", "readonly")
	superRead := map[string]bool{"GET /api/admin/data-audit/export": true, "GET /api/database/restic": true}
	n := 0
	for i, op := range v.Router.Owned() {
		if !strings.Contains(op, " /api/admin/") && !strings.Contains(op, " /api/database/") && op != "POST /api/system/update-app" {
			continue
		}
		method, _, _ := strings.Cut(op, " ")
		headers := []string{"X-Forwarded-For", fmt.Sprintf("10.7.%d.%d", i>>8, i&255)}
		plain := v.Do("jia", method, isoTarget(op), []byte("{}"), headers...)
		if plain.Code == http.StatusGone {
			continue
		}
		n++
		if plain.Code != http.StatusForbidden {
			t.Errorf("一般使用者 %s 得到 %d %s", op, plain.Code, plain.Body)
		}
		if method == "GET" && !superRead[op] {
			continue
		}
		if reader := v.Do("reader", method, isoTarget(op), []byte("{}"), headers...); reader.Code != http.StatusForbidden {
			t.Errorf("唯讀管理員 %s 得到 %d %s", op, reader.Code, reader.Body)
		}
	}
	t.Logf("核對 %d 個後台操作", n)
}
