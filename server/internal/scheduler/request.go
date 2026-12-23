package scheduler

import (
	"context"
	"errors"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/adminusers"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/push"
	"github.com/es94111/AssetPilot/server/internal/quotes/quoteapi"
	"github.com/es94111/AssetPilot/server/internal/statsreport"
	"github.com/es94111/AssetPilot/server/internal/stocks/stockapi"
)

const (
	pruneInterval  = 24 * time.Hour      // 對應 AUDIT_PRUNE_COOLDOWN_MS
	loginRetention = 90 * 24 * time.Hour // 對應 LOGIN_AUDIT_RETENTION_DAYS，和操作稽核的設定無關
	pruneBatch     = 5000                // 對應 AUDIT_PRUNE_BATCH_SIZE
)

// Attach 掛上已登入的請求順便做的工作，對應 triggerUserRequestMaintenance。
//
// 要在登記路由之後呼叫，而且只能呼叫一次。每一項都立刻交給 d.Tasks，不拖慢請求；
// 冷卻時間由各自的服務計算，大量請求也只會查詢一次。
func Attach(d *core.Deps) {
	p := pruner{d: d, cooldown: httpapi.NewCooldown(pruneInterval, 1)}
	// 個人帳本與共用帳本的定期定額，是否由 Go 執行由 ledger 判斷。
	plans := stockapi.Recurring(d)
	d.Access.Hooks.PersonalStockRecurring, d.Access.Hooks.LedgerStockRecurring = plans.Personal, plans.Ledger

	next := d.Access.Hooks.Maintenance // webhooks 也掛在這裡，不能蓋掉
	d.Access.Hooks.Maintenance = func(ctx context.Context, actorID, timezone string) {
		if next != nil {
			next(ctx, actorID, timezone)
		}
		if config.GoRuns(d.Env, config.JobAuditPrune) {
			p.trigger()
		}
		if config.GoRuns(d.Env, config.JobReports) {
			statsreport.From(d).RunDue(actorID, timezone)
		}
		if config.GoRuns(d.Env, config.JobStockPrice) {
			d.Tasks.Go(config.JobStockPrice, quoteapi.Prices(d).Auto)
		}
		if config.GoRuns(d.Env, config.JobPush) {
			push.From(d).RunDue(actorID, timezone)
		}
	}
}

// pruner 清理逾期的登入紀錄與操作稽核，對應 runAuditPruneOnUserRequest。
type pruner struct {
	d        *core.Deps
	cooldown *httpapi.Cooldown
}

func (p pruner) trigger() {
	if p.cooldown.TryAcquire("", p.d.Now()) && !p.d.Tasks.Go(config.JobAuditPrune, p.run) {
		p.cooldown.Clear()
	}
}

func (p pruner) run(ctx context.Context) error {
	now := p.d.Now()
	q, before := dbq.New(p.d.Store.Pool), now.Add(-loginRetention).UnixMilli()
	for {
		n, err := q.SchedulerPruneLogins(ctx, dbq.SchedulerPruneLoginsParams{Before: before, Batch: pruneBatch})
		if err != nil {
			p.cooldown.Clear() // 下一個請求再試，不必等一天
			return err
		}
		if n < pruneBatch {
			break
		}
	}
	err := p.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		_, err := adminusers.PurgeExpiredAudit(ctx, tx, now)
		return err
	})
	switch {
	case errors.Is(err, adminusers.ErrInvalidRetention):
		p.d.Log.Warn("操作稽核的保留天數無效，這次不清除")
	case err != nil: // 和 Node 相同，這部分失敗時等下一次，不重試
		p.d.Log.Warn("清除逾期的操作稽核失敗", "err", err)
	}
	return nil
}
