package transactions

import (
	"context"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/jsin"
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

// Update 對應 updateTransactionCore：整份覆寫一筆交易，並同步手續費、標籤與 Webhook。
//
// 不能修改時回傳 *httpapi.RejectError，狀態碼與內容和 Node 相同。站內 API 直接往外傳即可，
// 需要另加標頭的公開 API 可用 errors.As 取出 Response。
func Update(ctx context.Context, tx pgx.Tx, d *core.Deps, in UpdateInput) (Updated, error) {
	return Updated{}, errPending
}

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
	return Deleted{}, errPending
}

// DeleteCascade 對應 deleteTransactionCascade，刪除指定的交易、附件與標籤連結。
//
// ids 要自己列出連動的交易（linked_id），空字串與重複的會略過，批次刪除可以一次傳入全部。
// 不檢查版本，也不發出 Webhook。
func DeleteCascade(ctx context.Context, tx pgx.Tx, d *core.Deps, ownerID string, ids []string) (Deleted, error) {
	return Deleted{}, errPending
}

func run(after []func()) {
	for _, fn := range after {
		fn()
	}
}
