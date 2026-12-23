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
	"errors"

	"github.com/jackc/pgx/v5"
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

var errPending = errors.New("尚未完成")

// BuildTransactionEventData 對應 buildTransactionEventData。
func BuildTransactionEventData(row TransactionEventRow) TransactionEventData {
	return TransactionEventData{}
}

// EmitTransactionEvent 對應 emitTransactionEvent 的寫入部分：替每個啟用中、有訂閱這個事件的網址
// 寫入一筆待投遞紀錄，回傳筆數。和 tx 一起成功或一起還原。
//
// 這裡不會對外連線。提交之後筆數大於 0 才呼叫 (*Service).TriggerDelivery。
// 會用 FOR KEY SHARE 鎖住訂閱，請在其他寫入都做完之後才呼叫。
func EmitTransactionEvent(ctx context.Context, tx pgx.Tx, ownerID string, event Event, row TransactionEventRow, nowMS int64) (int, error) {
	return 0, errPending
}
