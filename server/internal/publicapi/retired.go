// Package publicapi 是公開的小端點與已退役的端點，對應計畫書附錄 A 階段 1。
package publicapi

import (
	"net/http"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

// coded 是帶有代碼的錯誤，欄位順序與 Node 相同。
type coded struct {
	Error string `json:"error"`
	Code  string `json:"code"`
}

// RegisterRetired 登記只回 410 的端點，群組名稱 retired。
func RegisterRetired(rt *httpapi.Router, d *core.Deps) {
	for _, pattern := range []string{
		"POST /api/account/link-line",
		"DELETE /api/account/settings/line",
		"GET /api/admin/line-expense-reminders",
		"POST /api/admin/line-expense-reminders",
		"PUT /api/admin/line-expense-reminders/{id}",
		"DELETE /api/admin/line-expense-reminders/{id}",
		"POST /api/admin/line-expense-reminders/{id}/run-now",
		"POST /api/auth/line",
		"GET /api/auth/line/authorize",
		"GET /api/auth/line/state",
		"POST /api/line/webhook",
	} {
		rt.API("retired", pattern, lineRetired)
	}
	if d == nil || !config.AppleLogin(d.Env).NativeEnabled() {
		for _, pattern := range []string{"POST /api/auth/apple", "GET /api/auth/apple/state", "POST /api/account/link-apple"} {
			rt.API("retired", pattern, appleRetired)
		}
	}
	for _, pattern := range []string{"POST /api/auth/login", "POST /api/auth/register"} {
		rt.API("retired", pattern, PasswordDisabled)
	}
}

// lineRetired 對應 lib/lineRetirement.ts。
func lineRetired(*http.Request) (*httpapi.Response, error) {
	return noStore(httpapi.JSON(http.StatusGone, coded{"LINE 整合已停止提供", "line_integration_retired"}))
}

func appleRetired(*http.Request) (*httpapi.Response, error) {
	return noStore(httpapi.JSON(http.StatusGone, coded{"Apple 登入已停止提供，請改用 Google 或 Passkey", "apple_login_retired"}))
}

// PasswordDisabled 對應 lib/authPolicy.ts，密碼登入、註冊與變更都已停用。
func PasswordDisabled(*http.Request) (*httpapi.Response, error) {
	return httpapi.JSON(http.StatusGone, coded{"目前僅支援透過 Google 或 Passkey 登入／註冊", "password_auth_disabled"})
}

func noStore(resp *httpapi.Response, err error) (*httpapi.Response, error) {
	if err == nil {
		resp.Header.Set("Cache-Control", "no-store")
	}
	return resp, err
}
