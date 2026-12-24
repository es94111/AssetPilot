//go:build parity

package webhooks

import (
	"context"
	"net/http"
	"net/netip"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
)

// 雙站比對的 Go 站不能查網域，也不能直接對外連線（見 internal/station）。
// 這裡改由 d.HTTP 把請求交給 Node 站的替身，查詢與固定 IP 的檢查都在那裡進行。
// 用建置標籤切換，正式執行檔裡沒有這條路，不會因為設定錯誤而略過位址檢查。

func lookup(context.Context, string, time.Duration) []netip.Addr {
	return []netip.Addr{netip.AddrFrom4([4]byte{8, 8, 8, 8})}
}

func pinned(d *core.Deps, _ netip.Addr) http.RoundTripper { return d.HTTP.Transport }
