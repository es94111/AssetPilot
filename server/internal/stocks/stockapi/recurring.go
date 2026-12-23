// Package stockapi 是持股清單、股票設定與定期定額的 API。
//
// 定期定額要查股價，而 quotes 已經匯入 stocks，所以不能放在 stocks。費用、持股等規則仍在 stocks。
package stockapi

import (
	"context"
	"errors"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/quotes"
)

// Jobs 是定期定額。整個程式共用一份，用 Recurring 取得。
//
// 每天檢查一次、同一本共用帳本合併執行與稽核都由內嵌的 ledger.StockRecurring 負責，
// 所以自動觸發和手動執行的端點一定要用同一份：
//
//	jobs := stockapi.Recurring(d)
//	d.Access.Hooks.PersonalStockRecurring = jobs.Personal
//	d.Access.Hooks.LedgerStockRecurring = jobs.Ledger
type Jobs struct {
	*ledger.StockRecurring

	d      *core.Deps
	quotes *quotes.Service
}

// Recurring 取得共用的定期定額。這裡不會掛上 Hooks，由背景工作的套件決定何時接手。
func Recurring(d *core.Deps) *Jobs {
	return core.Shared(d, func(d *core.Deps) *Jobs {
		j := &Jobs{d: d, quotes: quotes.From(d)}
		j.StockRecurring = d.Ledger.StockRecurring(j.Process, j.DuePlans)
		return j
	})
}

// Process 對應 processStockRecurringForUser：把 ownerID 到期的計畫逐期補到今天，型別是 ledger.StockRecurringFunc。
//
// 會對外查詢股價，不能在交易裡呼叫。每一期各用一個交易，中途失敗時已經入帳的期數會保留，
// 下次從停下的那一期繼續。同時執行好幾次也只會各入帳一次。
func (j *Jobs) Process(ctx context.Context, ownerID, timezone string) (ledger.StockResult, error) {
	return ledger.StockResult{}, errors.New("尚未完成")
}

// DuePlans 對應 getDueStockRecurringPlanIds：今天以前到期、啟用中的計畫，型別是 ledger.DueStockPlansFunc。
func (j *Jobs) DuePlans(ctx context.Context, ownerID, timezone string) ([]string, error) {
	return nil, errors.New("尚未完成")
}
