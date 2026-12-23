// Package routes 把各領域套件接上路由。
//
// 每個領域套件放在自己的檔案，用 init 呼叫 add 登記，平行開發時才不會改到同一個檔案。
// 同一個群組可以由好幾個套件分開登記，檔名用「群組_內容.go」：
//
//	// accounts_import.go
//	func init() { add("accounts", imports.RegisterAccounts) }
package routes

import (
	"maps"
	"slices"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

// Registrar 用 rt.API 登記操作。群組名稱見計畫書附錄 A。
type Registrar func(rt *httpapi.Router, d *core.Deps)

var groups = map[string][]Registrar{}

func add(name string, r Registrar) { groups[name] = append(groups[name], r) }

// pending 是還在 Next.js，但會被 Go 的 {id} 這類樣式接走的操作，搬到 Go 時再刪掉。
// 漏掉或忘記刪除時 TestNodeOperationsAreNotShadowed 會失敗。
var pending = []string{
	"GET /api/accounts/export",
	"GET /api/categories/export",
	"GET /api/transactions/export",
}

// Register 登記所有群組。GO_ROUTES 沒有開啟的群組仍會轉給 Next.js。
func Register(rt *httpapi.Router, d *core.Deps) {
	for _, name := range slices.Sorted(maps.Keys(groups)) {
		for _, register := range groups[name] {
			register(rt, d)
		}
	}
	for _, pattern := range pending {
		rt.Forward(pattern)
	}
}
