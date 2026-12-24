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
	wanted    atomic.Bool // 有人要求投遞，進行中的那一輪結束前會再看一次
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
// 要在交易提交之後呼叫，否則讀不到剛寫入的事件。
// ASSETPILOT_GO_JOBS 沒有列出 webhook 時不做事，事件留給 Node 送。
func (s *Service) TriggerDelivery() {
	if s.enabled() {
		s.d.Tasks.Go("webhook-delivery", s.DeliverNow)
	}
}

// DeliverNow 送出所有到期的事件才返回。同一個程式同時只有一個在送，其他人的要求由它接著做。
func (s *Service) DeliverNow(ctx context.Context) error {
	s.wanted.Store(true)
	for s.wanted.Load() && s.running.CompareAndSwap(false, true) {
		if err := s.serve(ctx); err != nil {
			return err
		}
	}
	return nil
}

func (s *Service) serve(ctx context.Context) error {
	defer s.running.Store(false) // 一定要在 DeliverNow 再看 wanted 之前，剛好這時送來的要求才不會漏掉
	s.wanted.Store(false)
	return s.drain(ctx)
}

// maintain 是已登入的請求順便執行的投遞，對應 triggerUserRequestMaintenance 的 Webhook 部分。
func (s *Service) maintain(context.Context, string, string) {
	if s.cooldown.TryAcquire("", s.d.Now()) {
		s.TriggerDelivery()
	}
}
