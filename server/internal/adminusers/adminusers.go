// Package adminusers 處理後台的使用者管理、登入紀錄與操作稽核，
// 以及一般使用者查詢自己的登入與操作紀錄。
package adminusers

import (
	"net/http"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

// maxBody 是請求內容的上限。最大的是一次刪除 500 筆登入紀錄。
const maxBody = 1 << 20

type handlers struct{ d *core.Deps }

// Register 登記 admin 群組裡和使用者、登入紀錄與稽核有關的端點。
func Register(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d}
	rt.API("admin", "GET /api/admin/users", d.Access.Admin(h.listUsers))
	rt.API("admin", "POST /api/admin/users", d.Access.Admin(h.createUser))
	rt.API("admin", "PUT /api/admin/users/{id}", d.Access.Admin(h.updateUser))
	rt.API("admin", "DELETE /api/admin/users/{id}", d.Access.Admin(h.deleteUser))
	// Node 在這裡不檢查管理員，任何登入的人都得到 410。沒有登入的請求由入口擋下。
	rt.API("admin", "PUT /api/admin/users/{id}/password", func(*http.Request) (*httpapi.Response, error) { return passwordDisabled() })

	rt.API("admin", "GET /api/admin/login-audit", d.Access.Admin(h.listLogins))
	rt.API("admin", "DELETE /api/admin/login-audit/{logId}", d.Access.Admin(h.deleteLogin))
	rt.API("admin", "POST /api/admin/login-audit/batch-delete", d.Access.Admin(h.deleteLogins))
	rt.API("admin", "GET /api/user/login-audit", d.Access.User(h.ownLogins))

	rt.API("admin", "GET /api/admin/data-audit", d.Access.Admin(h.listAudit))
	rt.API("admin", "GET /api/admin/data-audit/export", d.Access.SuperAdmin(h.exportAudit))
	rt.API("admin", "POST /api/admin/data-audit/purge", d.Access.Admin(h.purgeAudit))
	rt.API("admin", "GET /api/admin/data-audit/retention", d.Access.Admin(h.retention))
	rt.API("admin", "PUT /api/admin/data-audit/retention", d.Access.Admin(h.setRetention))
	rt.API("admin", "GET /api/user/data-audit", d.Access.User(h.ownAudit))
}

func passwordDisabled() (*httpapi.Response, error) {
	return httpapi.JSON(http.StatusGone, struct {
		Error string `json:"error"`
		Code  string `json:"code"`
	}{"目前僅支援透過 Google、Apple 或 Passkey 登入／註冊", "password_auth_disabled"})
}

// text 對應 value || ""。
func text(v *string) string {
	if v == nil {
		return ""
	}
	return *v
}

// textOr 對應 value || fallback。
func textOr(v, fallback string) string {
	if v == "" {
		return fallback
	}
	return v
}

func truthy(v *int64) bool { return v != nil && *v != 0 }
