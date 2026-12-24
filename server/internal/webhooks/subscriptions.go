package webhooks

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const (
	maxSubscriptions = 10
	// lockDomain 是 store.LockOwner 的名稱，擁有者是訂閱所屬的使用者。
	lockDomain = "webhooks"
)

// subscription 對應 serializeWebhookSubscription，不含簽章密鑰。
type subscription struct {
	ID            string   `json:"id"`
	URL           string   `json:"url"`
	Events        []string `json:"events"`
	Active        bool     `json:"active"`
	SecretPrefix  string   `json:"secretPrefix"`
	CreatedAt     string   `json:"createdAt"`
	UpdatedAt     string   `json:"updatedAt"`
	LastSuccessAt *string  `json:"lastSuccessAt"`
	LastFailureAt *string  `json:"lastFailureAt"`
}

func describe(row dbq.WebhookSubscription) subscription {
	return subscription{
		ID: row.ID, URL: row.Url, Events: splitEvents(row.Events), Active: row.Active == 1, SecretPrefix: row.SecretPrefix,
		CreatedAt: usertime.ISOMillis(row.CreatedAt), UpdatedAt: usertime.ISOMillis(row.UpdatedAt),
		LastSuccessAt: isoOrNull(row.LastSuccessAt), LastFailureAt: isoOrNull(row.LastFailureAt),
	}
}

func isoOrNull(ms *int64) *string {
	if value(ms) == 0 {
		return nil
	}
	s := usertime.ISOMillis(*ms)
	return &s
}

func (s *Service) list(ctx context.Context, userID string) ([]subscription, error) {
	rows, err := dbq.New(s.d.Store.Pool).WebhooksList(ctx, userID)
	if err != nil {
		return nil, err
	}
	out := make([]subscription, len(rows))
	for i, row := range rows {
		out[i] = describe(row)
	}
	return out, nil
}

// hold 在寫入的交易裡再確認一次登入或 API Token 仍有效，見 auth.HoldLogin。
type hold func(context.Context, pgx.Tx) error

// create 對應 createWebhookSubscription。secret 只能放進這一次的回應，不能寫入紀錄。
func (s *Service) create(ctx context.Context, hold hold, userID string, url, events any) (created subscription, secret string, err error) {
	target, err := ValidateURL(url)
	if err != nil {
		return created, "", err
	}
	list, err := parseEvents(events)
	if err != nil {
		return created, "", err
	}
	secret = newSecret()
	// 金鑰要在交易之前讀取。Node 先檢查數量才加密，所以加密的錯誤晚一點才回報。
	encrypted, encryptErr := EncryptSecret(ctx, s.d, secret)
	err = s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if err := store.LockOwner(ctx, tx, lockDomain, userID); err != nil {
			return err
		}
		if err := hold(ctx, tx); err != nil {
			return err
		}
		q := dbq.New(tx)
		n, err := q.WebhooksCount(ctx, userID)
		if err != nil {
			return err
		}
		if n >= maxSubscriptions {
			return &apitoken.Error{
				Message: fmt.Sprintf("Webhook 訂閱已達上限（%d 組），請先刪除既有訂閱", maxSubscriptions),
				Status:  http.StatusBadRequest, Code: "SubscriptionLimitReached",
			}
		}
		if encryptErr != nil {
			return encryptErr
		}
		row, err := q.WebhooksInsert(ctx, dbq.WebhooksInsertParams{
			ID: ids.New(), UserID: userID, Url: target, SecretEncrypted: encrypted, SecretPrefix: secret[:14],
			Events: strings.Join(list, " "), NowMs: s.d.NowMS(),
		})
		created = describe(row)
		return err
	})
	return created, secret, err
}

// update 對應 updateWebhookSubscription，找不到時 ok 是 false。
func (s *Service) update(ctx context.Context, hold hold, userID, id string, patch jsin.Body) (updated subscription, ok bool, err error) {
	in := dbq.WebhooksUpdateParams{ID: id, UserID: userID, NowMs: s.d.NowMS()}
	if raw, sent := patch["url"]; sent {
		target, err := ValidateURL(raw)
		if err != nil {
			return updated, false, err
		}
		in.Url = &target
	}
	if raw, sent := patch["events"]; sent {
		list, err := parseEvents(raw)
		if err != nil {
			return updated, false, err
		}
		events := strings.Join(list, " ")
		in.Events = &events
	}
	if raw, sent := patch["active"]; sent {
		on, isBool := raw.(bool)
		if !isBool {
			return updated, false, apitoken.Invalid("active 必須為布林值")
		}
		var active int64
		if on {
			active = 1
		}
		in.Active = &active
	}
	if in.Url == nil && in.Events == nil && in.Active == nil {
		return updated, false, apitoken.Invalid("必須提供 url、events 或 active 其中之一")
	}
	var row dbq.WebhookSubscription
	err = s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if err := hold(ctx, tx); err != nil {
			return err
		}
		var err error
		row, err = dbq.New(tx).WebhooksUpdate(ctx, in)
		return err
	})
	if errors.Is(err, pgx.ErrNoRows) {
		return updated, false, nil
	}
	return describe(row), err == nil, err
}

// remove 對應 deleteWebhookSubscription，投遞紀錄一併刪除。
func (s *Service) remove(ctx context.Context, userID, id string) (found bool, err error) {
	err = s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		q := dbq.New(tx)
		// 先鎖住訂閱，等正在寫入的事件提交，下一句才刪得到它們。
		if err := q.WebhooksLock(ctx, dbq.WebhooksLockParams{ID: id, UserID: userID}); err != nil {
			return err
		}
		if err := q.WebhooksDeleteDeliveries(ctx, dbq.WebhooksDeleteDeliveriesParams{SubscriptionID: id, UserID: userID}); err != nil {
			return err
		}
		n, err := q.WebhooksDelete(ctx, dbq.WebhooksDeleteParams{ID: id, UserID: userID})
		found = n > 0
		return err
	})
	return found, err
}

// DisableAll 停用一個人所有的 Webhook，並取消還沒送出的投遞，包含等待重試的。回傳原本啟用中的筆數。
// 設定都留著，使用者確認網址後可以自己開啟。呼叫前要先鎖住使用者（FOR UPDATE），見 auth.HoldUser。
func DisableAll(ctx context.Context, tx pgx.Tx, userID string, now int64) (int64, error) {
	q := dbq.New(tx)
	// 先鎖住訂閱，等正在寫入的事件提交，後面才取消得到它們。
	if err := q.WebhooksLockAll(ctx, userID); err != nil {
		return 0, err
	}
	n, err := q.WebhooksDisableAll(ctx, dbq.WebhooksDisableAllParams{UserID: userID, NowMs: now})
	if err != nil {
		return 0, err
	}
	return n, q.WebhooksCancelPending(ctx, dbq.WebhooksCancelPendingParams{UserID: userID, NowMs: now, LastError: errRecovered})
}

// 停止投遞的原因，會顯示在投遞紀錄。
const (
	errRecovered = "帳號復原時已停用這個 Webhook"
	errDisabled  = "這個 Webhook 已停用"
)

// delivery 對應 serializeWebhookDelivery。
type delivery struct {
	ID             string  `json:"id"`
	SubscriptionID string  `json:"subscriptionId"`
	EventType      string  `json:"eventType"`
	Status         string  `json:"status"`
	Attempts       int64   `json:"attempts"`
	LastStatusCode *int64  `json:"lastStatusCode"`
	LastError      string  `json:"lastError"`
	CreatedAt      string  `json:"createdAt"`
	UpdatedAt      string  `json:"updatedAt"`
	DeliveredAt    *string `json:"deliveredAt"`
}

// deliveries 對應 listWebhookDeliveries。subscriptionID 空白代表全部，limit 會限制在 1 到 200。
func (s *Service) deliveries(ctx context.Context, userID, subscriptionID string, limit float64) ([]delivery, error) {
	rows, err := dbq.New(s.d.Store.Pool).WebhooksDeliveries(ctx, dbq.WebhooksDeliveriesParams{
		UserID: userID, SubscriptionID: subscriptionID, MaxRows: int32(min(max(limit, 1), maxLimit)),
	})
	if err != nil {
		return nil, err
	}
	out := make([]delivery, len(rows))
	for i, row := range rows {
		out[i] = delivery{
			ID: row.ID, SubscriptionID: row.SubscriptionID, EventType: row.EventType, Status: row.Status, Attempts: row.Attempts,
			CreatedAt: usertime.ISOMillis(row.CreatedAt), UpdatedAt: usertime.ISOMillis(row.UpdatedAt), DeliveredAt: isoOrNull(row.DeliveredAt),
		}
		if value(row.LastStatusCode) != 0 {
			out[i].LastStatusCode = row.LastStatusCode
		}
		if row.LastError != nil {
			out[i].LastError = *row.LastError
		}
	}
	return out, nil
}
