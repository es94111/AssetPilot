// Package core 放所有領域套件共用的相依物件。
package core

import (
	"context"
	"log/slog"
	"net/http"
	"sync"
	"time"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tasks"
)

// Deps 由主程式或測試建立一次，傳給每個群組的 Register。
//
// 時間、環境變數和對外連線都從這裡取得，不直接用 time.Now、os.Getenv 或
// http.DefaultClient，測試與雙站比對才能換成固定的值。
type Deps struct {
	Env   config.Env
	Store *store.Store
	Log   *slog.Logger
	Now   func() time.Time
	HTTP  *http.Client
	Keys  keyring.Ring
	Tasks *tasks.Group

	// Access 包裝需要登入的處理函式。Auth、Ledger 和 Audit 給處理函式內部使用。
	Access *access.Guard
	Auth   *auth.Service
	Ledger *ledger.Service
	Audit  *audit.Writer
	// ClientIP 是整個程式共用的來源判斷，不要自己讀 X-Forwarded-For。
	ClientIP func(*http.Request) string

	// Pause 在整個資料庫要被換掉時呼叫，例如還原備份。之後需要登入的 API 都回 503，直到呼叫
	// resume 且重新檢查資料庫結構與金鑰環通過為止。只有還原的程式需要，測試可以留 nil。
	Pause func() (resume func(context.Context))

	shared sync.Map // 見 Shared
}

// NowMS 對應 Date.now()。
func (d *Deps) NowMS() int64 { return d.Now().UnixMilli() }
