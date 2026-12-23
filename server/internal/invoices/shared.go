package invoices

import (
	"context"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// LinkedInvoiceSummary 是交易清單上顯示的發票摘要，對應 LinkedInvoiceSummary。
type LinkedInvoiceSummary struct {
	ID            string `json:"id"`
	InvoiceNumber string `json:"invoiceNumber"`
	SellerName    string `json:"sellerName"`
}

// CanUsePersonalInvoices 對應 canUsePersonalInvoices：發票只能在自己的個人帳本使用。
//
// 網頁登入傳 id.OwnerID、id.ActorID、id.Ledger != nil && id.Ledger.Shared，
// API Token 傳 scope.OwnerID、權杖所屬的使用者、scope.Shared。
func CanUsePersonalInvoices(ownerID, actorID string, shared bool) bool {
	return !shared && ownerID == actorID
}

// LockChanges 對應 lockInvoiceChanges，和資料庫觸發器用同一把鎖。
// 觸發器在修改交易時也會拿這一把，所以其他的鎖與資料列都要先鎖好才呼叫。
func LockChanges(ctx context.Context, tx pgx.Tx, ownerID string) error {
	return store.LockOwner(ctx, tx, "expense-invoices", ownerID)
}

// LockTransactionDeletion 對應 lockInvoiceTransactionDeletion(userId, ids)，刪除多筆交易前呼叫。
//
// 先依 id 鎖住要刪的交易，再拿發票鎖。發票端挑選交易時用 SKIP LOCKED，不會反過來等待。
// 沒有 ID 時什麼都不鎖。要刪除整個帳本的交易時用 LockAllTransactionDeletion。
func LockTransactionDeletion(ctx context.Context, tx pgx.Tx, ownerID string, transactionIDs []string) error {
	if len(transactionIDs) == 0 {
		return nil
	}
	err := dbq.New(tx).InvoicesLockTransactions(ctx, dbq.InvoicesLockTransactionsParams{UserID: ownerID, Ids: transactionIDs})
	if err != nil {
		return err
	}
	return LockChanges(ctx, tx, ownerID)
}

// LockAllTransactionDeletion 對應 lockInvoiceTransactionDeletion(userId)，鎖住這個擁有者的全部交易。
func LockAllTransactionDeletion(ctx context.Context, tx pgx.Tx, ownerID string) error {
	if err := dbq.New(tx).InvoicesLockAllTransactions(ctx, ownerID); err != nil {
		return err
	}
	return LockChanges(ctx, tx, ownerID)
}

// CategoryShare 是一個發票品項分到的實付金額。CategoryID 為 nil 時沿用交易原本的分類。
type CategoryShare struct {
	CategoryID *string
	Amount     int64
}

// CategoryShares 對應 getInvoiceCategoryShares，以交易 ID 為鍵，品項維持發票上的順序。
//
// 只包含計入統計、而且分攤已完成的交易，每筆的合計等於交易金額。from 與 to 是
// YYYY-MM-DD，包含當天，空字串代表不限。要和交易清單對得起來，請在同一個 ReadSnapshot 裡查詢。
func CategoryShares(ctx context.Context, db dbq.DBTX, ownerID, from, to string) (map[string][]CategoryShare, error) {
	rows, err := dbq.New(db).InvoicesCategoryShares(ctx, dbq.InvoicesCategorySharesParams{UserID: ownerID, FromDate: from, ToDate: to})
	if err != nil {
		return nil, err
	}
	out := map[string][]CategoryShare{}
	for len(rows) > 0 {
		// 查詢依發票排序，一張發票最多綁一筆交易，所以同一筆交易的品項一定相鄰。
		first, n := rows[0], 1
		for n < len(rows) && rows[n].TransactionID == first.TransactionID {
			n++
		}
		items := make([]dbq.ExpenseInvoiceItem, n)
		for i, r := range rows[:n] {
			items[i] = dbq.ExpenseInvoiceItem{Subtotal: r.Subtotal, AdjustedSubtotal: r.AdjustedSubtotal, ManualAmount: r.ManualAmount}
		}
		p := payment{true, &first.PaidAmount, first.BoundAmount, first.AllocationMethod, first.InvoiceTotal, first.DetailsDiscountTotal}
		status, split, err := p.status(items)
		if err != nil {
			return nil, err
		}
		if status == "ready" {
			shares := make([]CategoryShare, n)
			for i, r := range rows[:n] {
				shares[i] = CategoryShare{r.CategoryID, split.ItemAmounts[i]}
			}
			out[first.TransactionID] = shares
		}
		rows = rows[n:]
	}
	return out, nil
}
