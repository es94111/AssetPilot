// Package webhooks 管理 Webhook 訂閱、寫入交易事件，並把事件送到使用者的網址。
// 對應 lib/transactionWebhooks.ts、lib/webhookHelpers.ts、lib/webhookDelivery.ts，
// 以及 lib/apiTokenCore.ts 的 Webhook 部分。
//
// 交易異動時，在同一個資料庫交易裡寫入事件，提交成功後再觸發投遞：
//
//	queued := 0
//	err := d.Store.InTx(ctx, func(tx pgx.Tx) error {
//		...
//		queued, err = webhooks.EmitTransactionEvent(ctx, tx, ownerID, webhooks.TransactionCreated, row, d.NowMS())
//		return err
//	})
//	if err == nil && queued > 0 {
//		webhooks.From(d).TriggerDelivery()
//	}
package webhooks

import (
	"context"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"net/http"
	"slices"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// Event 是可以訂閱的事件，對應 WEBHOOK_EVENTS。
type Event string

const (
	TransactionCreated Event = "transaction.created"
	TransactionUpdated Event = "transaction.updated"
	TransactionDeleted Event = "transaction.deleted"
)

// TransactionEventRow 對應 TransactionEventRow，是事件要送出的交易欄位。
// 指標為 nil 等於 Node 的 null：Currency 會變成 TWD，帳戶與分類送出 null。
type TransactionEventRow struct {
	ID         string
	Type       string
	Amount     float64
	Currency   *string
	Date       string
	AccountID  *string
	CategoryID *string
	Note       string
}

// TransactionEventData 是接收端看到的 data 欄位。順序和名稱是對外格式，不能改。
type TransactionEventData struct {
	ID         string  `json:"id"`
	Type       string  `json:"type"`
	Amount     float64 `json:"amount"`
	Currency   string  `json:"currency"`
	Date       string  `json:"date"`
	AccountID  *string `json:"accountId"`
	CategoryID *string `json:"categoryId"`
	Note       string  `json:"note"`
}

// BuildTransactionEventData 對應 buildTransactionEventData。
func BuildTransactionEventData(row TransactionEventRow) TransactionEventData {
	currency := "TWD"
	if row.Currency != nil {
		currency = *row.Currency
	}
	return TransactionEventData{
		ID: row.ID, Type: row.Type, Amount: row.Amount, Currency: currency, Date: row.Date,
		AccountID: row.AccountID, CategoryID: row.CategoryID, Note: row.Note,
	}
}

// envelope 是實際送給接收端的內容，對應 WebhookEventEnvelope。
type envelope struct {
	ID        string               `json:"id"`
	Type      Event                `json:"type"`
	CreatedAt string               `json:"createdAt"`
	Data      TransactionEventData `json:"data"`
}

func newEnvelope(id string, event Event, row TransactionEventRow, nowMS int64) envelope {
	return envelope{ID: id, Type: event, CreatedAt: usertime.ISOMillis(nowMS), Data: BuildTransactionEventData(row)}
}

// encode 的結果和 JSON.stringify 相同。這份文字會原樣存進資料庫，投遞時簽章與送出的都是它。
func (e envelope) encode() (string, error) {
	b, err := json.Marshal(e, jsontext.AllowInvalidUTF8(true), json.WithMarshalers(
		json.MarshalFunc(func(f float64) ([]byte, error) { return store.JSNumber(f), nil })))
	return string(b), err
}

// EmitTransactionEvent 對應 emitTransactionEvent 的寫入部分：替每個啟用中、有訂閱這個事件的網址
// 寫入一筆待投遞紀錄，回傳筆數。和 tx 一起成功或一起還原。
//
// 這裡不會對外連線。提交之後筆數大於 0 才呼叫 (*Service).TriggerDelivery。
// 會用 FOR KEY SHARE 鎖住訂閱，請在其他寫入都做完之後才呼叫。
func EmitTransactionEvent(ctx context.Context, tx pgx.Tx, ownerID string, event Event, row TransactionEventRow, nowMS int64) (int, error) {
	return EmitTransactionEvents(ctx, tx, ownerID, event, []TransactionEventRow{row}, nowMS)
}

// EmitTransactionEvents 一次寫入多筆交易的同一種事件，規則和 EmitTransactionEvent 相同。
func EmitTransactionEvents(ctx context.Context, tx pgx.Tx, ownerID string, event Event, rows []TransactionEventRow, nowMS int64) (int, error) {
	if len(rows) == 0 {
		return 0, nil
	}
	q := dbq.New(tx)
	subscriptions, err := q.WebhooksActive(ctx, ownerID)
	if err != nil {
		return 0, err
	}
	queued := 0
	for _, s := range subscriptions {
		if !slices.Contains(splitEvents(s.Events), string(event)) {
			continue
		}
		for _, row := range rows {
			id := ids.New()
			payload, err := newEnvelope(id, event, row, nowMS).encode()
			if err != nil {
				return 0, err
			}
			if err := q.WebhooksEnqueue(ctx, dbq.WebhooksEnqueueParams{
				ID: id, SubscriptionID: s.ID, UserID: ownerID, EventType: string(event), Payload: payload, NowMs: nowMS,
			}); err != nil {
				return 0, err
			}
			queued++
		}
	}
	return queued, nil
}

func splitEvents(column string) []string {
	return append([]string{}, strings.FieldsFunc(column, textx.IsSpace)...)
}

// parseEvents 對應 parseWebhookEvents。沒有送或送 null 代表訂閱全部事件。
func parseEvents(raw any) ([]string, error) {
	all := []string{string(TransactionCreated), string(TransactionUpdated), string(TransactionDeleted)}
	if raw == nil {
		return all, nil
	}
	events := apitoken.ParseList(raw)
	if len(events) == 0 {
		return nil, apitoken.Invalid("至少需要訂閱一個事件類型")
	}
	for _, event := range events {
		if !slices.Contains(all, event) {
			return nil, &apitoken.Error{Message: "不支援的事件類型：" + event, Status: http.StatusBadRequest, Code: "InvalidEvent"}
		}
	}
	return events, nil
}
