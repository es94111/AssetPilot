package invoices

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// MatchInterval 是 RetryMatches 的執行間隔，和 lib/invoiceMatchScheduler.ts 相同。
const MatchInterval = 10 * time.Second

// RetryMatches 對應 startInvoiceMatchScheduler 每 10 秒執行一次的工作：補做因為交易正被修改而略過的配對。
// 沒有把 invoice-match 交給 Go 時直接返回。失敗只寫紀錄，下一次會再試。
func (s *Service) RetryMatches(ctx context.Context) {
	if !config.GoRuns(s.d.Env, config.JobInvoiceMatch) {
		return
	}
	if err := s.retryMatches(ctx); err != nil && ctx.Err() == nil && !store.IsUnavailable(err) {
		s.d.Log.Warn("發票自動配對重試失敗", "err", err)
	}
}

// retryMatches 對應 retryPendingInvoiceMatches。拿不到鎖的帳本正在寫入，留給下一次。
func (s *Service) retryMatches(ctx context.Context) error {
	owners, err := dbq.New(s.d.Store.Pool).InvoicesRetryOwners(ctx)
	if err != nil {
		return err
	}
	for _, owner := range owners {
		err := s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
			q := dbq.New(tx)
			acquired, err := q.InvoicesTryLock(ctx, owner)
			if err == nil && acquired {
				_, err = q.InvoicesMatch(ctx, owner)
			}
			return err
		})
		if err != nil {
			return err
		}
	}
	return nil
}
