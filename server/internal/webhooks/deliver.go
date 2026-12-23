package webhooks

import (
	"context"
	"errors"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	batchSize = 20
	maxError  = 300
	// lease 對應 WEBHOOK_DELIVERY_CLAIM_LEASE_MS，比查網域加上投遞的期限多 10 秒。
	lease = lookupTimeout + 2*sendTimeout
	// prepareTimeout 是領取後到開始投遞的期限。超過就放棄這次領取，等租約到期再送，
	// 才不會在別的程式已經重新領取之後又送一次。
	prepareTimeout = lease - lookupTimeout - sendTimeout
)

// deliverDue 對應 runDueWebhookDeliveries，回傳這次處理的筆數。
//
// Node、Go 和多個請求可能同時執行，誰能投遞由資料庫的租約決定。每一筆輪到時才領取，
// 前面送得慢也不會用掉後面的租約。程式中途停止時，租約到期後會再送。
func (s *Service) deliverDue(ctx context.Context) (int, error) {
	if !s.enabled() {
		return 0, nil
	}
	q := dbq.New(s.d.Store.Pool)
	now := s.d.NowMS()
	due, err := q.WebhooksDue(ctx, dbq.WebhooksDueParams{MaxAttempts: maxAttempts, NowMs: now, Batch: batchSize})
	if err != nil {
		return 0, err
	}
	processed := 0
	for _, row := range due {
		claimed, err := s.deliverOne(ctx, row, now)
		if err != nil {
			return processed, err
		}
		if claimed {
			processed++
		}
	}
	return processed, nil
}

func (s *Service) deliverOne(ctx context.Context, row dbq.WebhooksDueRow, batchStart int64) (claimed bool, err error) {
	prepare, cancel := context.WithTimeout(ctx, prepareTimeout) // 從領取之前開始計時
	defer cancel()
	now := max(s.d.NowMS(), batchStart)
	until := now + lease.Milliseconds()
	q := dbq.New(s.d.Store.Pool)
	n, err := q.WebhooksClaim(prepare, dbq.WebhooksClaimParams{ID: row.ID, ClaimedUntil: until, Seen: value(row.NextRetryAt)})
	if err != nil || n == 0 {
		return false, err
	}
	return true, s.attempt(ctx, prepare, row.ID, now, until)
}

// attempt 對應 attemptWebhookDelivery。until 是這次領取的租約，寫入結果時要仍是同一個。
func (s *Service) attempt(ctx, prepare context.Context, id string, now, until int64) error {
	q := dbq.New(s.d.Store.Pool)
	d, err := q.WebhooksClaimed(prepare, id)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil // 剛被刪除或取消
	}
	if err != nil {
		return err
	}
	if d.Url == nil || d.SecretEncrypted == nil {
		return q.WebhooksDrop(ctx, dbq.WebhooksDropParams{ID: id, LastError: "訂閱已不存在", NowMs: now})
	}
	if value(d.Active) != 1 {
		return q.WebhooksDrop(ctx, dbq.WebhooksDropParams{ID: id, LastError: errDisabled, NowMs: now})
	}
	end := dbq.WebhooksFinishParams{ID: id, Status: "failed", Attempts: d.Attempts + 1, NowMs: now, ClaimedUntil: until}
	secret, err := DecryptSecret(prepare, s.d, *d.SecretEncrypted)
	if err != nil {
		if prepare.Err() != nil || store.IsUnavailable(err) {
			return err // 只是暫時讀不到金鑰，不能讓事件永久失敗
		}
		// 金鑰換過或資料損毀就不可能再簽章，重試也沒有用。
		end.LastError = "無法解密簽章密鑰（請重新建立此 Webhook 訂閱）：" + textx.Slice(err.Error(), maxError)
		return s.finish(ctx, end, d.SubscriptionID)
	}
	if prepare.Err() != nil {
		return prepare.Err()
	}
	r := s.send(ctx, message{url: *d.Url, secret: secret, id: id, event: d.EventType, body: d.Payload}, sendTimeout)
	if ctx.Err() != nil {
		return ctx.Err() // 關機中斷的投遞不算失敗，租約到期後再送
	}
	status := int64(r.status)
	end.LastStatusCode, end.ResponseBody, end.LastError = &status, &r.body, textx.Slice(r.err, maxError)
	if r.ok {
		end.Status = "success"
	} else if !r.blocked && retryable(r.status) {
		if at, again := nextRetry(end.Attempts, now); again {
			end.Status, end.NextRetryAt = "pending", at
		}
	}
	return s.finish(ctx, end, d.SubscriptionID)
}

var errLeaseLost = errors.New("租約已經失效")

// finish 寫入結果。先更新訂閱再更新投遞紀錄，順序和刪除訂閱相同才不會互相等待。
func (s *Service) finish(ctx context.Context, end dbq.WebhooksFinishParams, subscriptionID string) error {
	ctx, cancel := context.WithTimeout(ctx, 10*time.Second)
	defer cancel()
	err := s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		q := dbq.New(tx)
		var err error
		switch end.Status {
		case "success":
			err = q.WebhooksMarkSuccess(ctx, dbq.WebhooksMarkSuccessParams{ID: subscriptionID, NowMs: end.NowMs})
		case "failed":
			err = q.WebhooksMarkFailure(ctx, dbq.WebhooksMarkFailureParams{ID: subscriptionID, NowMs: end.NowMs})
		}
		if err != nil {
			return err
		}
		n, err := q.WebhooksFinish(ctx, end)
		if err == nil && n == 0 {
			return errLeaseLost
		}
		return err
	})
	if errors.Is(err, errLeaseLost) {
		return nil // 訂閱已刪除，或結果已由重新領取的程式寫入
	}
	return err
}

func value(v *int64) int64 {
	if v == nil {
		return 0
	}
	return *v
}
