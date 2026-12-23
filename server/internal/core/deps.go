// Package core 放所有領域套件共用的相依物件。
package core

import (
	"log/slog"
	"net/http"
	"time"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tasks"
)

// Deps 由主程式或測試建立一次，傳給每個群組的 Register。
//
// 時間、環境變數和對外連線都從這裡取得，不直接用 time.Now、os.Getenv 或
// http.DefaultClient，測試與雙站比對才能換成固定的值。
type Deps struct {
	Env    config.Env
	Store  *store.Store
	Log    *slog.Logger
	Now    func() time.Time
	HTTP   *http.Client
	Keys   keyring.Ring
	Access *access.Guard
	Tasks  *tasks.Group
}

// NowMS 對應 Date.now()。
func (d *Deps) NowMS() int64 { return d.Now().UnixMilli() }
