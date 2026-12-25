package rates

import (
	"context"
	"errors"
	"net/url"
	"sync"
	"time"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/upstream"
)

// CacheTTL 對應 EXCHANGE_RATE_CACHE_TTL_MS。取得時間在這個時間以內的匯率才算有效。
const CacheTTL = 30 * time.Minute

const (
	globalTTL     = 5 * time.Minute
	globalTimeout = 8 * time.Second
	// maxCached 只是保險。只有匯率服務認得的幣別才會存進來，目前約 160 種。
	maxCached = 500
)

// Cached 是共用快取裡的一筆匯率。
type Cached struct {
	Rate      string // 1 單位外幣等於多少台幣，最多 8 位小數
	FetchedAt int64  // 向匯率服務取得的時間（毫秒）
}

func (c Cached) fresh(now int64) bool { return now-c.FetchedAt < CacheTTL.Milliseconds() }

// Service 保存所有使用者共用的匯率快取，用 From 取得。
type Service struct {
	d     *core.Deps
	calls upstream.Once[any]

	mu       sync.Mutex
	shared   map[string]Cached
	global   any // 匯率服務最近一次的回應。過期後仍保留，抓取失敗時沿用
	globalAt time.Time
}

// From 取得共用的匯率服務。
func From(d *core.Deps) *Service {
	return core.Shared(d, func(d *core.Deps) *Service { return &Service{d: d, shared: map[string]Cached{}} })
}

// Snapshot 對應 getSharedAutoRateCacheSnapshot，給報表換算使用。來源一律是 exchangerate-api。
//
// Node 的 reportCurrencyContext 還會合併 lib/exchangeRateCache.ts 的 _cache，但沒有任何程式寫入它，
// 所以這份就是全部的快取。使用時仍要檢查 FetchedAt 是否在 CacheTTL 以內。
func (s *Service) Snapshot() map[string]Cached {
	s.mu.Lock()
	defer s.mu.Unlock()
	now, out := s.d.NowMS(), make(map[string]Cached, len(s.shared))
	for currency, c := range s.shared {
		if c.fresh(now) {
			out[currency] = c
		}
	}
	return out
}

func (s *Service) remember(rates map[string]Cached) {
	s.mu.Lock()
	defer s.mu.Unlock()
	now := s.d.NowMS()
	for currency, c := range s.shared {
		if !c.fresh(now) {
			delete(s.shared, currency)
		}
	}
	for currency, c := range rates {
		if _, exists := s.shared[currency]; exists || len(s.shared) < maxCached {
			s.shared[currency] = c
		}
	}
}

// fetchGlobal 對應 fetchGlobalRealtimeRates，一次取得所有幣別。
// 失敗時沿用上一次的回應，從來沒有成功過就是 nil。
func (s *Service) fetchGlobal(ctx context.Context) any {
	v, _ := s.calls.Do(ctx, "", func(ctx context.Context) (any, error) {
		s.mu.Lock()
		last, fresh := s.global, jsin.Truthy(s.global) && s.d.Now().Sub(s.globalAt) < globalTTL
		s.mu.Unlock()
		if fresh {
			return last, nil
		}
		key := s.d.Env.Get("EXCHANGE_RATE_API_KEY")
		if key == "" {
			key = "free"
		}
		data, err := upstream.GetJSON(ctx, s.d.HTTP, globalTimeout, "https://v6.exchangerate-api.com/v6/"+url.PathEscape(key)+"/latest/TWD", nil)
		if err != nil {
			// 連線錯誤與 JSON 解析錯誤都可能帶出網址中的金鑰，只記錄失敗類型。
			reason := "連線或回應格式錯誤"
			if status, ok := errors.AsType[upstream.StatusError](err); ok {
				reason = status.Error()
			} else if errors.Is(err, context.DeadlineExceeded) {
				reason = "逾時"
			}
			s.d.Log.Warn("匯率服務查詢失敗", "err", reason)
			return last, nil
		}
		s.mu.Lock()
		defer s.mu.Unlock()
		s.global, s.globalAt = data, s.d.Now()
		return data, nil
	})
	return v
}

// inverse 對應 resolveRateToTwd。匯率服務給的是 1 元台幣等於多少外幣，這裡反過來。
// 沒有這個幣別時是空字串。
func inverse(global any, currency string) (string, error) {
	data, _ := global.(map[string]any)
	all, _ := data["conversion_rates"].(map[string]any)
	v := all[currency]
	if !jsin.Truthy(v) || jsin.Number(v) <= 0 {
		return "", nil
	}
	text := "true" // 只剩數字、文字與 true，後者由 ParseDecimal 拒絕
	switch x := v.(type) {
	case string:
		text = x
	case float64:
		text = string(store.JSNumber(x))
	}
	rate, err := money.ParseDecimal(text)
	if err != nil {
		return "", err
	}
	var out apd.Decimal
	if _, err := money.Default.Quo(&out, apd.New(1, 0), rate); err != nil {
		return "", err
	}
	rounded, err := money.RoundPlaces(&out, 8)
	if err != nil {
		return "", err
	}
	return money.Text(rounded), nil
}
