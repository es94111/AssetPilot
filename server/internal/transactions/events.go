package transactions

import (
	"context"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/webhooks"
)

// 批次操作與還原也要通知 Webhook。Node 只有單筆修改與刪除會送，串接的程式會漏掉其他的變動。

// eventRows 讀出要通知的交易，依 ids 的順序。沒有啟用中的訂閱時是空的，不必讀取。
// 刪除之前就要先呼叫，刪掉之後讀不到內容。
func eventRows(ctx context.Context, tx pgx.Tx, ownerID string, ids []string) ([]webhooks.TransactionEventRow, error) {
	q := dbq.New(tx)
	if subscribed, err := q.WebhooksSubscribed(ctx, ownerID); err != nil || !subscribed {
		return nil, err
	}
	rows, err := q.TransactionsEventRows(ctx, dbq.TransactionsEventRowsParams{UserID: ownerID, Ids: ids})
	if err != nil {
		return nil, err
	}
	out := make([]webhooks.TransactionEventRow, len(rows))
	for i, t := range rows {
		out[i] = webhooks.TransactionEventRow{
			ID: t.ID, Type: t.Type, Amount: t.Amount, Currency: optional(deText(t.Currency)), Date: t.Date,
			AccountID: optional(deText(t.AccountID)), CategoryID: optional(deText(t.CategoryID)), Note: deText(t.Note),
		}
	}
	return out, nil
}

// emitAll 寫入每一筆的事件，回傳提交後要做的工作。
func emitAll(ctx context.Context, tx pgx.Tx, d *core.Deps, ownerID string, event webhooks.Event, rows []webhooks.TransactionEventRow) (func(), error) {
	queued, err := webhooks.EmitTransactionEvents(ctx, tx, ownerID, event, rows, d.NowMS())
	if err != nil {
		return nil, err
	}
	return func() {
		if queued > 0 {
			webhooks.From(d).TriggerDelivery()
		}
	}, nil
}
