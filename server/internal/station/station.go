// Package station 讓 Go 站能加入雙站比對：固定時鐘、回報新識別碼，並把對外連線
// 接到右邊那個 Node 程序裡的模擬服務。對應 server/testdata/parity/offline.mjs。
//
// 正式程式不可匯入這個套件。只有加上 parity 標籤的檔案會用到它，
// cmd/assetpilot 的測試會確認正式執行檔沒有連結進來。
package station

import (
	"errors"
	"fmt"
	"io"
	"net/url"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
)

const (
	// RouteHeader 標明回應由誰處理：「群組 方法 路徑」或 Forwarded。
	RouteHeader = "X-Parity-Route"
	// Forwarded 表示請求轉給了 Next.js。
	Forwarded = "forwarded"
	// database 是右邊那站的資料庫。左邊永遠是 Node。
	database = "parity_b_test"
)

// Station 是 Go 站的測試替身。
type Station struct {
	now    time.Time
	socket string // bridge.mjs 監聽的 Unix socket
	calls  string // 記錄外部呼叫的檔案，和同一站的 Next.js 共用

	mu  sync.Mutex
	ids io.Writer
}

// New 檢查環境是否真的由 twins.mjs 準備，不符合就拒絕啟動。
// 帶有測試能力的執行檔即使被誤用，也不會連到正式資料庫。
func New(env config.Env, ids io.Writer) (*Station, error) {
	home := env.Get("HOME")
	db, err := url.Parse(env.Get("DATABASE_URL"))
	if home == "" || env.Get("ENV_PATH") != filepath.Join(home, ".env") || env.Get("PARITY_LOG") != database ||
		err != nil || db.Hostname() != "127.0.0.1" || db.Path != "/"+database || db.RawQuery != "" {
		return nil, errors.New("這是雙站比對專用的測試版，只能由 twins.mjs 啟動")
	}
	// 和 offline.mjs 相同：admin 組用 PARITY_NOW，其他組用 PARITY_ISSUANCE_NOW。
	fixed := env.Get("PARITY_NOW")
	if fixed == "" {
		fixed = env.Get("PARITY_ISSUANCE_NOW")
	}
	ms, err := strconv.ParseInt(fixed, 10, 64)
	if err != nil || ms <= 0 {
		return nil, errors.New("缺少固定時鐘 PARITY_NOW 或 PARITY_ISSUANCE_NOW")
	}
	socket := env.Get("PARITY_BRIDGE")
	if !filepath.IsAbs(socket) || !strings.HasPrefix(socket, home+string(filepath.Separator)) {
		return nil, errors.New("缺少模擬服務的連線位置 PARITY_BRIDGE")
	}
	return &Station{now: time.UnixMilli(ms), socket: socket, calls: filepath.Join(home, database+".calls"), ids: ids}, nil
}

// Now 固定不動，與 Node 站的 Date.now() 相同。
func (s *Station) Now() time.Time { return s.now }

// Issued 記下一個新識別碼。寫不進去時中止請求，不能默默漏掉，
// 否則會變成看不出原因的資料庫差異。
func (s *Station) Issued(uuid string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if _, err := io.WriteString(s.ids, uuid+"\n"); err != nil {
		panic(fmt.Sprintf("無法回報新識別碼：%v", err))
	}
}
