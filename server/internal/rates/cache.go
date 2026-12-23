package rates

import (
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
)

// CacheTTL 對應 EXCHANGE_RATE_CACHE_TTL_MS。取得時間在這個時間以內的匯率才算有效。
const CacheTTL = 30 * time.Minute

// Cached 是共用快取裡的一筆匯率。
type Cached struct {
	Rate      string // 1 單位外幣等於多少台幣，最多 8 位小數
	FetchedAt int64  // 向匯率服務取得的時間（毫秒）
}

// Service 保存所有使用者共用的匯率快取，用 From 取得。
type Service struct{ d *core.Deps }

// From 取得共用的匯率服務。
func From(d *core.Deps) *Service {
	return core.Shared(d, func(d *core.Deps) *Service { return &Service{d: d} })
}

// Snapshot 對應 getSharedAutoRateCacheSnapshot，給報表換算使用。來源一律是 exchangerate-api。
//
// Node 的 reportCurrencyContext 還會合併 lib/exchangeRateCache.ts 的 _cache，但沒有任何程式寫入它，
// 所以這份就是全部的快取。使用時仍要檢查 FetchedAt 是否在 CacheTTL 以內。
func (s *Service) Snapshot() map[string]Cached { return map[string]Cached{} }
