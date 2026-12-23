package webhooks

import (
	"context"
	"net/http"
	"net/netip"
	"sync/atomic"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

// Service 負責投遞，整個程式共用一份，用 From 取得。
type Service struct {
	d         *core.Deps
	resolve   resolver
	transport connector
	running   atomic.Bool
	cooldown  *httpapi.Cooldown
}

// drainCooldown 對應 WEBHOOK_DRAIN_COOLDOWN_MS。重試最快 30 秒後才到期，不必每個請求都查。
const drainCooldown = 15 * time.Second

// From 回傳共用的 Service。
func From(d *core.Deps) *Service {
	return core.Shared(d, func(d *core.Deps) *Service {
		return &Service{
			d: d, resolve: ResolveTargetAddresses, cooldown: httpapi.NewCooldown(drainCooldown, 1),
			transport: func(addr netip.Addr) http.RoundTripper { return PinnedTransport(d, addr) },
		}
	})
}

func (s *Service) enabled() bool { return config.GoRuns(s.d.Env, config.JobWebhook) }

// TriggerDelivery 對應 triggerWebhookDeliveryDrain：在背景送出所有到期的事件，立刻返回。
//
// 要在交易提交之後呼叫，否則讀不到剛寫入的事件。已經有一輪在進行時不會重複啟動。
// ASSETPILOT_GO_JOBS 沒有列出 webhook 時不做事，事件留給 Node 送。
func (s *Service) TriggerDelivery() {
	if s.enabled() {
		s.d.Tasks.Go("webhook-delivery", s.deliverOnce)
	}
}

// deliverOnce 同一個程式同時只跑一輪。
func (s *Service) deliverOnce(ctx context.Context) error {
	if !s.running.CompareAndSwap(false, true) {
		return nil
	}
	defer s.running.Store(false)
	_, err := s.deliverDue(ctx)
	return err
}

// maintain 是已登入的請求順便執行的投遞，對應 triggerUserRequestMaintenance 的 Webhook 部分。
// 和 Node 相同，不管有沒有另一輪在進行，前面送得慢時後面的事件才不會一直等。
func (s *Service) maintain(context.Context, string, string) {
	if s.enabled() && s.cooldown.TryAcquire("", s.d.Now()) {
		s.d.Tasks.Go("webhook-delivery", func(ctx context.Context) error {
			_, err := s.deliverDue(ctx)
			return err
		})
	}
}
