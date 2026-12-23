// Package publicapi 是公開的小端點與已退役的端點，對應計畫書附錄 A 階段 1。
package publicapi

import (
	"net/http"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

// retired 是退役端點的回應，欄位順序與 Node 相同。
type retired struct {
	Error string `json:"error"`
	Code  string `json:"code"`
}

// RegisterRetired 登記只回 410 的端點，群組名稱 retired。
func RegisterRetired(rt *httpapi.Router, _ *core.Deps) {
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
	for _, pattern := range []string{"POST /api/auth/login", "POST /api/auth/register"} {
		rt.API("retired", pattern, passwordDisabled)
	}
}

// lineRetired 對應 lib/lineRetirement.ts。
func lineRetired(*http.Request) (*httpapi.Response, error) {
	return noStore(httpapi.JSON(http.StatusGone, retired{"LINE 整合已停止提供", "line_integration_retired"}))
}

// passwordDisabled 對應 lib/authPolicy.ts，密碼登入與註冊都已停用。
func passwordDisabled(*http.Request) (*httpapi.Response, error) {
	return httpapi.JSON(http.StatusGone, retired{"目前僅支援透過 Google、Apple 或 Passkey 登入／註冊", "password_auth_disabled"})
}

func noStore(resp *httpapi.Response, err error) (*httpapi.Response, error) {
	if err == nil {
		resp.Header.Set("Cache-Control", "no-store")
	}
	return resp, err
}
