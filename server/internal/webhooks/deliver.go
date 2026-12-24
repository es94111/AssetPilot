package webhooks

import (
	"context"
	"errors"
	"slices"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	batchSize = 20 // 每一輪最多幾筆
	perUser   = 5  // 每一輪每個人最多幾筆
	maxError  = 300
	// lease 對應 WEBHOOK_DELIVERY_CLAIM_LEASE_MS，比查網域加上投遞的期限多 10 秒。
	lease = lookupTimeout + 2*sendTimeout
	// prepareTimeout 是領取後到開始投遞的期限。超過就放棄這次領取，等租約到期再送，
	// 才不會在別的程式已經重新領取之後又送一次。
	prepareTimeout = lease - lookupTimeout - sendTimeout
)

// drain 一輪一輪送，直到沒有到期的事件。Node 每次觸發只送一輪，批次修改幾百筆時要等有人再開頁面才會送完。
//
// 暫時連不上的網址這次不再嘗試，其餘的留到下次觸發，才不會為了一個壞掉的網址卡住所有人。
func (s *Service) drain(ctx context.Context) error {
	var down []string
	for {
		n, failing, err := s.deliverDue(ctx, down)
		if err != nil || n+len(failing) == 0 {
			return err
		}
		down = append(down, failing...)
	}
}

// deliverDue 對應 runDueWebhookDeliveries，回傳這一輪處理的筆數，以及這次不要再試的訂閱。skip 裡的訂閱不送。
//
// Node、Go 和多個請求可能同時執行，誰能投遞由資料庫的租約決定。每一筆輪到時才領取，
// 前面送得慢也不會用掉後面的租約。程式中途停止時，租約到期後會再送。
func (s *Service) deliverDue(ctx context.Context, skip []string) (processed int, failing []string, err error) {
	if !s.enabled() {
		return 0, nil, nil
	}
	q := dbq.New(s.d.Store.Pool)
	now := s.d.NowMS()
	due, err := q.WebhooksDue(ctx, dbq.WebhooksDueParams{MaxAttempts: maxAttempts, NowMs: now, Skip: skip, PerUser: perUser, Batch: batchSize})
	if err != nil {
		return 0, nil, err
	}
	for _, row := range due {
		if slices.Contains(failing, row.SubscriptionID) {
			continue
		}
		claimed, retry, err := s.deliverOne(ctx, row, now)
		if ctx.Err() != nil || store.IsUnavailable(err) {
			return processed, failing, err
		}
		if err != nil {
			// 只有這個訂閱有問題就先跳過，不能讓後面的人每次都等在這裡。
			s.d.Log.Error("無法投遞 Webhook", "delivery_id", row.ID, "err", err)
			retry = true
		}
		if claimed {
			processed++
		}
		if retry {
			failing = append(failing, row.SubscriptionID)
		}
	}
	return processed, failing, nil
}

// deliverOne 領取並投遞一筆。retry 代表接收端暫時有問題，已經排定重試。
func (s *Service) deliverOne(ctx context.Context, row dbq.WebhooksDueRow, batchStart int64) (claimed, retry bool, err error) {
	prepare, cancel := context.WithTimeout(ctx, prepareTimeout) // 從領取之前開始計時
	defer cancel()
	now := max(s.d.NowMS(), batchStart)
	until := now + lease.Milliseconds()
	q := dbq.New(s.d.Store.Pool)
	n, err := q.WebhooksClaim(prepare, dbq.WebhooksClaimParams{ID: row.ID, ClaimedUntil: until, Seen: value(row.NextRetryAt)})
	if err != nil || n == 0 {
		return false, false, err
	}
	retry, err = s.attempt(ctx, prepare, row.ID, now, until)
	return true, retry, err
}

// attempt 對應 attemptWebhookDelivery。until 是這次領取的租約，寫入結果時要仍是同一個。
func (s *Service) attempt(ctx, prepare context.Context, id string, now, until int64) (retry bool, err error) {
	q := dbq.New(s.d.Store.Pool)
	d, err := q.WebhooksClaimed(prepare, id)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil // 剛被刪除或取消
	}
	if err != nil {
		return false, err
	}
	if d.Url == nil || d.SecretEncrypted == nil {
		return false, q.WebhooksDrop(ctx, dbq.WebhooksDropParams{ID: id, LastError: "訂閱已不存在", NowMs: now})
	}
	if value(d.Active) != 1 {
		return false, q.WebhooksDrop(ctx, dbq.WebhooksDropParams{ID: id, LastError: errDisabled, NowMs: now})
	}
	end := dbq.WebhooksFinishParams{ID: id, Status: "failed", Attempts: d.Attempts + 1, NowMs: now, ClaimedUntil: until}
	secret, err := DecryptSecret(prepare, s.d, *d.SecretEncrypted)
	if err != nil {
		if prepare.Err() != nil || store.IsUnavailable(err) {
			return false, err // 只是暫時讀不到金鑰，不能讓事件永久失敗
		}
		// 金鑰換過或資料損毀就不可能再簽章，重試也沒有用。
		end.LastError = "無法解密簽章密鑰（請重新建立此 Webhook 訂閱）：" + textx.Storable(err.Error(), maxError)
		return false, s.finish(ctx, end, d.SubscriptionID)
	}
	if prepare.Err() != nil {
		return false, prepare.Err()
	}
	r := s.send(ctx, message{url: *d.Url, secret: secret, id: id, event: d.EventType, body: d.Payload}, sendTimeout)
	if ctx.Err() != nil {
		return false, ctx.Err() // 關機中斷的投遞不算失敗，租約到期後再送
	}
	// 錯誤文字也來自對方，例如 TLS 的錯誤會帶出憑證上的名稱。
	status, reply := int64(r.status), textx.Storable(r.body, maxResponse)
	end.LastStatusCode, end.ResponseBody, end.LastError = &status, &reply, textx.Storable(r.err, maxError)
	if r.ok {
		end.Status = "success"
	} else if retry = !r.blocked && retryable(r.status); retry {
		if at, again := nextRetry(end.Attempts, now); again {
			end.Status, end.NextRetryAt = "pending", at
		}
	}
	err = s.finish(ctx, end, d.SubscriptionID)
	if err != nil && ctx.Err() == nil && !store.IsUnavailable(err) {
		// 結果存不進去也要記下次數，否則租約到期後會一直重送，沒有上限。
		end.Status, end.NextRetryAt, end.LastStatusCode, end.ResponseBody = "failed", 0, nil, nil
		end.LastError = "投遞結果無法存入資料庫"
		if at, again := nextRetry(end.Attempts, now); again {
			end.Status, end.NextRetryAt = "pending", at
		}
		return true, errors.Join(err, s.finish(ctx, end, d.SubscriptionID))
	}
	return retry, err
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
