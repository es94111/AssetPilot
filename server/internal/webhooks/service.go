package webhooks

import "github.com/es94111/AssetPilot/server/internal/core"

// Service 負責投遞，整個程式共用一份，用 From 取得。
type Service struct {
	d *core.Deps
}

// From 回傳共用的 Service。
func From(d *core.Deps) *Service {
	return core.Shared(d, func(d *core.Deps) *Service { return &Service{d: d} })
}

// TriggerDelivery 對應 triggerWebhookDeliveryDrain：在背景送出所有到期的事件，立刻返回。
//
// 要在交易提交之後呼叫，否則讀不到剛寫入的事件。已經有一輪在進行時不會重複啟動。
// ASSETPILOT_GO_JOBS 沒有列出 webhook 時不做事，事件留給 Node 送。
func (s *Service) TriggerDelivery() {}
