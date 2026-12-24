package transactions

import (
	"context"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/attachments"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/invoices"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/tags"
	"github.com/es94111/AssetPilot/server/internal/webhooks"
)

// UpdateInput 是 updateTransactionCore 的輸入。
type UpdateInput struct {
	OwnerID string
	TxID    string
	Body    jsin.Body
	// IncomeExpenseOnly 對應 restrictToIncomeExpense，給公開 API 使用：
	// 轉帳與手續費交易當成不存在，分類的類型也必須和交易相同。
	IncomeExpenseOnly bool
}

// Summary 是修改後的交易，給公開 API 的回應使用。
type Summary struct {
	ID               string  `json:"id"`
	Type             string  `json:"type"`
	Amount           float64 `json:"amount"`
	OriginalAmount   float64 `json:"originalAmount"`
	Currency         string  `json:"currency"`
	Date             string  `json:"date"`
	CategoryID       *string `json:"categoryId"`
	AccountID        *string `json:"accountId"`
	Note             string  `json:"note"`
	ExcludeFromStats bool    `json:"excludeFromStats"`
	UpdatedAt        int64   `json:"updatedAt"`
}

// Updated 是修改成功的結果。
type Updated struct {
	FXFee       float64
	Transaction Summary

	after []func()
}

// AfterCommit 執行必須等提交後才能做的工作，交易成功後呼叫一次。
func (u Updated) AfterCommit() { run(u.after) }

// DeleteInput 是 deleteTransactionCore 的輸入。
type DeleteInput struct {
	OwnerID           string
	TxID              string
	ExpectedUpdatedAt any // JSON 送來的值，nil 代表不檢查版本
	IncomeExpenseOnly bool
}

// Deleted 是刪除的結果。
type Deleted struct {
	// IDs 是要求刪除的交易，包含連動的那一筆。
	IDs []string

	after []func()
}

// AfterCommit 刪除附件的實體檔並送出 Webhook，交易成功後呼叫一次。
func (r Deleted) AfterCommit() { run(r.after) }

// Delete 對應 deleteTransactionCore，連同手續費或另一筆轉帳、附件與標籤一起刪除，
// 並寫入 transaction.deleted 的 Webhook。錯誤的處理方式和 Update 相同。
func Delete(ctx context.Context, tx pgx.Tx, d *core.Deps, in DeleteInput) (Deleted, error) {
	t, err := lockOne(ctx, tx, in.OwnerID, in.TxID)
	if err != nil {
		return Deleted{}, err
	}
	if t == nil || in.IncomeExpenseOnly && !public(t) {
		if in.IncomeExpenseOnly {
			return Deleted{}, errPublicMissing()
		}
		return Deleted{}, httpapi.Reject(http.StatusNotFound, "NotFound")
	}
	if in.ExpectedUpdatedAt != nil {
		if err := httpapi.CheckVersion(deInt(t.UpdatedAt), in.ExpectedUpdatedAt); err != nil {
			return Deleted{}, err
		}
	}
	return deleteAndNotify(ctx, tx, d, in.OwnerID, t)
}

// deleteAndNotify 刪除一筆交易與連動的那一筆，並寫入事件。刪除手續費時原交易也會一起刪除，要另外通知，
// 否則串接的程式不知道原交易已經不在。
func deleteAndNotify(ctx context.Context, tx pgx.Tx, d *core.Deps, ownerID string, t *dbq.Transaction) (Deleted, error) {
	linked := deText(t.LinkedID)
	told := []string{t.ID}
	if deInt(t.IsFxFee) == 1 {
		told = append(told, linked)
	}
	rows, err := eventRows(ctx, tx, ownerID, told)
	if err != nil {
		return Deleted{}, err
	}
	out, err := DeleteCascade(ctx, tx, d, ownerID, []string{t.ID, linked})
	if err != nil {
		return Deleted{}, err
	}
	notify, err := emitAll(ctx, tx, d, ownerID, webhooks.TransactionDeleted, rows)
	out.after = append(out.after, notify)
	return out, err
}

// DeleteCascade 對應 deleteTransactionCascade，刪除指定的交易、附件與標籤連結。
//
// ids 要自己列出連動的交易（linked_id），空字串與重複的會略過，批次刪除可以一次傳入全部。
// 不檢查版本，也不發出 Webhook。
func DeleteCascade(ctx context.Context, tx pgx.Tx, d *core.Deps, ownerID string, ids []string) (Deleted, error) {
	ids = tags.DedupeIDs(ids)
	if len(ids) == 0 {
		return Deleted{IDs: ids}, nil
	}
	q := dbq.New(tx)
	// 資料列一定要先鎖，之後才能拿發票鎖。修改交易時是先改資料列，提交時觸發器才拿發票鎖，
	// 這裡反過來就會互相等待。
	if err := q.TransactionsLock(ctx, dbq.TransactionsLockParams{UserID: ownerID, Ids: ids}); err != nil {
		return Deleted{}, err
	}
	files, err := attachments.DeleteForTransactions(ctx, tx, ownerID, ids)
	if err != nil {
		return Deleted{}, err
	}
	if err := tags.DeleteLinks(ctx, tx, ownerID, ids); err != nil {
		return Deleted{}, err
	}
	if err := invoices.LockTransactionDeletion(ctx, tx, ownerID, ids); err != nil {
		return Deleted{}, err
	}
	if err := q.TransactionsDelete(ctx, dbq.TransactionsDeleteParams{UserID: ownerID, Ids: ids}); err != nil {
		return Deleted{}, err
	}
	return Deleted{IDs: ids, after: []func(){func() { attachments.From(d).RemoveFiles(ctx, files) }}}, nil
}

func run(after []func()) {
	for _, fn := range after {
		fn()
	}
}

// lockOne 鎖住交易與連動的那一筆，回傳要處理的交易，不存在時是 nil。
func lockOne(ctx context.Context, tx pgx.Tx, ownerID, txID string) (*dbq.Transaction, error) {
	rows, err := dbq.New(tx).TransactionsLockPair(ctx, dbq.TransactionsLockPairParams{UserID: ownerID, ID: txID})
	if err != nil {
		return nil, err
	}
	for i := range rows {
		if rows[i].ID == txID {
			return &rows[i], nil
		}
	}
	return nil, nil
}

// public 對應 isPubliclyVisible：公開 API 看不到轉帳與自動產生的手續費。
func public(t *dbq.Transaction) bool { return tags.Taggable(t.Type) && deInt(t.IsFxFee) != 1 }

func errPublicMissing() error { return reject(http.StatusNotFound, "NotFound", "找不到交易") }

// emit 寫入待投遞的事件，回傳提交後要做的工作。
func emit(ctx context.Context, tx pgx.Tx, d *core.Deps, ownerID string, event webhooks.Event, row webhooks.TransactionEventRow) (func(), error) {
	queued, err := webhooks.EmitTransactionEvent(ctx, tx, ownerID, event, row, d.NowMS())
	if err != nil {
		return nil, err
	}
	return func() {
		if queued > 0 {
			webhooks.From(d).TriggerDelivery()
		}
	}, nil
}
