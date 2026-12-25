// Package userdata 處理一個人的完整資料：資料包匯出與還原，以及刪除帳號與共用帳本。
// 對應 lib/userDataBundle.ts 與 lib/userDeletion.ts。
package userdata

import (
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

type handlers struct{ d *core.Deps }

// RegisterAccount 登記 account 群組裡刪除帳號的端點。
func RegisterAccount(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d}
	rt.API("account", "POST /api/account/delete", d.Access.User(h.deleteAccount))
	rt.API("account", "DELETE /api/account/settings/delete", d.Access.User(h.deleteAccount))
}

// RegisterLedgers 登記 ledgers 群組裡刪除共用帳本的端點，其他的在 ledger 套件。
func RegisterLedgers(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d}
	rt.API("ledgers", "DELETE /api/ledgers/{ledgerId}", d.Access.User(h.deleteLedger))
}

// RegisterAdmin 登記 admin 群組裡資料包的端點。每位使用者都能備份自己的資料，不限管理員。
func RegisterAdmin(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d}
	rt.API("admin", "GET /api/account/data-bundle", d.Access.User(h.exportBundle))
	rt.API("admin", "POST /api/account/data-bundle", d.Access.User(h.restoreBundle))
}
