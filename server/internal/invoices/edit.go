package invoices

import (
	"context"
	"errors"
	"math"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
)

// write 對應 writeInvoices：先拿發票鎖再讀資料。work 可能重跑，只能做資料庫工作。
func (s *Service) write(ctx context.Context, ownerID string, work func(*dbq.Queries) error) error {
	return s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if err := LockChanges(ctx, tx, ownerID); err != nil {
			return err
		}
		return work(dbq.New(tx))
	})
}

// bind 對應 setInvoiceBinding。transactionID 為 nil 時解除綁定。
func (s *Service) bind(ctx context.Context, ownerID, invoiceID string, transactionID *string) error {
	return s.write(ctx, ownerID, func(q *dbq.Queries) error {
		r, err := getRow(ctx, q, ownerID, invoiceID)
		if err != nil {
			return err
		}
		var bound *int64
		if transactionID != nil {
			if r.FullyVoucherCovered {
				return Error(http.StatusConflict, "InvoiceFullyVoucherCovered", "請先取消全額禮券折抵，再綁定支出")
			}
			amount, err := q.InvoicesPayment(ctx, dbq.InvoicesPaymentParams{UserID: ownerID, TransactionID: *transactionID})
			if err != nil && !errors.Is(err, pgx.ErrNoRows) {
				return err
			}
			if err != nil || !twdAmount(amount) || amount == 0 {
				return Error(http.StatusNotFound, "NotFound", "找不到這筆新台幣支出")
			}
			linked, err := q.InvoicesLinkedElsewhere(ctx, dbq.InvoicesLinkedElsewhereParams{TransactionID: *transactionID, InvoiceID: invoiceID})
			if err != nil {
				return err
			}
			if linked {
				return Error(http.StatusConflict, "InvoiceAlreadyLinked", "這筆支出已綁定另一張發票")
			}
			bound = new(int64(amount))
		}
		err = q.InvoicesBind(ctx, dbq.InvoicesBindParams{
			TransactionID: transactionID, BoundAmount: bound, InvoiceID: invoiceID, UserID: ownerID,
		})
		if err != nil {
			return err
		}
		_, err = q.InvoicesMatch(ctx, ownerID)
		return err
	})
}

// setIgnored 記下或取消「不處理」。取消後仍不自動配對，由使用者決定。
func (s *Service) setIgnored(ctx context.Context, ownerID, invoiceID string, want bool) error {
	return s.write(ctx, ownerID, func(q *dbq.Queries) error {
		r, err := getRow(ctx, q, ownerID, invoiceID)
		if err != nil || ignored(r) == want {
			return err
		}
		if r.TransactionID != nil {
			return Error(http.StatusConflict, "InvoiceAlreadyLinked", "這張發票已綁定支出，請先解除綁定")
		}
		return q.InvoicesSetIgnored(ctx, dbq.InvoicesSetIgnoredParams{Ignored: want, InvoiceID: invoiceID, UserID: ownerID})
	})
}

type itemEdit struct {
	id         string
	categoryID *string
	manual     *int64
}

// allocationEdit 對應 InvoiceAllocationEdit。covered 為 nil 時維持原本的設定。
type allocationEdit struct {
	method  string
	voucher *int64
	covered *bool
	items   []itemEdit
}

func itemsChanged() error {
	return Error(http.StatusConflict, "InvoiceItemsChanged", "品項明細已變更，請重新開啟發票")
}

// checkCategories 對應 assertExpenseCategories。
func checkCategories(ctx context.Context, q *dbq.Queries, ownerID string, edits []itemEdit) error {
	unique := map[string]bool{}
	var ids []string
	for _, e := range edits {
		if e.categoryID != nil && !unique[*e.categoryID] {
			unique[*e.categoryID] = true
			ids = append(ids, *e.categoryID)
		}
	}
	if len(ids) == 0 {
		return nil
	}
	n, err := q.InvoicesExpenseCategories(ctx, dbq.InvoicesExpenseCategoriesParams{UserID: ownerID, Ids: ids})
	if err == nil && n != int64(len(ids)) {
		err = Invalid("請選擇這本帳本的支出分類")
	}
	return err
}

func same(a, b *int64) bool { return (a == nil) == (b == nil) && (a == nil || *a == *b) }

// checkManual 對應 updateInvoiceAllocation 對手動金額的檢查。
// 還沒有實付金額時，只能原封不動保留先前填好的金額。
func (e allocationEdit) checkManual(paid *float64, stored []dbq.ExpenseInvoiceItem, byID map[string]itemEdit) error {
	filled, complete, sum := false, true, 0.0
	for _, item := range e.items {
		if item.manual == nil {
			complete = false
			continue
		}
		filled = true
		sum += float64(*item.manual)
	}
	retained := paid == nil
	for _, item := range stored {
		retained = retained && same(byID[item.ID].manual, item.ManualAmount)
	}
	if e.method == manual && filled && !retained && (paid == nil || !twdAmount(*paid) || !complete || sum != *paid) {
		return Error(http.StatusBadRequest, "InvoiceAllocationTotal", "請填寫每個品項，並確認合計等於記帳實付")
	}
	return nil
}

// allocate 對應 updateInvoiceAllocation。
func (s *Service) allocate(ctx context.Context, ownerID, invoiceID string, e allocationEdit) error {
	return s.write(ctx, ownerID, func(q *dbq.Queries) error {
		r, err := getRow(ctx, q, ownerID, invoiceID)
		if err != nil {
			return err
		}
		stored, err := getItems(ctx, q, ownerID, invoiceID)
		if err != nil {
			return err
		}
		byID := map[string]itemEdit{}
		for _, item := range e.items {
			byID[item.id] = item
		}
		if len(byID) != len(e.items) || len(byID) != len(stored) {
			return itemsChanged()
		}
		for _, item := range stored {
			if _, ok := byID[item.ID]; !ok {
				return itemsChanged()
			}
		}

		covered := r.FullyVoucherCovered
		if e.covered != nil {
			covered = *e.covered
		}
		if covered && (r.TransactionID != nil || r.InvoiceTotal <= 0 || e.voucher == nil || *e.voucher != r.InvoiceTotal) {
			return Invalid("請確認這張發票尚未綁定，且禮券折抵等於發票總額")
		}
		if err := e.checkManual(r.PaidAmount, stored, byID); err != nil {
			return err
		}
		if err := checkCategories(ctx, q, ownerID, e.items); err != nil {
			return err
		}
		for _, item := range e.items {
			err := q.InvoicesUpdateItem(ctx, dbq.InvoicesUpdateItemParams{
				CategoryID: item.categoryID, ManualAmount: item.manual, ItemID: item.id, UserID: ownerID, InvoiceID: invoiceID,
			})
			if err != nil {
				return err
			}
		}
		var bound *int64
		if ignored(r) {
			bound = r.BoundAmount // 改品項不影響「不處理」
		}
		if r.PaidAmount != nil {
			// 綁定後才把交易改成有小數的金額時，Node 寫入整數欄位會失敗並回 500。
			if v := *r.PaidAmount; v != math.Trunc(v) || math.Abs(v) >= 1<<63 {
				return errors.New("綁定的交易金額不是整數，無法儲存分攤")
			}
			bound = new(int64(*r.PaidAmount))
		}
		err = q.InvoicesUpdateAllocation(ctx, dbq.InvoicesUpdateAllocationParams{
			AllocationMethod: e.method, VoucherAmount: e.voucher, BoundAmount: bound, FullyVoucherCovered: covered,
			InvoiceID: invoiceID, UserID: ownerID,
		})
		if err == nil && covered != r.FullyVoucherCovered {
			_, err = q.InvoicesMatchDay(ctx, dbq.InvoicesMatchDayParams{UserID: ownerID, IssueDate: r.IssueDate, InvoiceTotal: r.InvoiceTotal})
		}
		return err
	})
}

// categorize 對應 updateInvoiceItemCategories，只改指定品項的分類。
// 分攤方式、折抵與金額都不動，才不會順便接受已經改變的實付金額。
func (s *Service) categorize(ctx context.Context, ownerID, invoiceID string, edits []itemEdit) error {
	return s.write(ctx, ownerID, func(q *dbq.Queries) error {
		if _, err := getRow(ctx, q, ownerID, invoiceID); err != nil {
			return err
		}
		stored, err := getItems(ctx, q, ownerID, invoiceID)
		if err != nil {
			return err
		}
		known := map[string]bool{}
		for _, item := range stored {
			known[item.ID] = true
		}
		for _, e := range edits {
			if !known[e.id] {
				return itemsChanged()
			}
		}
		if err := checkCategories(ctx, q, ownerID, edits); err != nil {
			return err
		}
		for _, e := range edits {
			err := q.InvoicesUpdateItemCategory(ctx, dbq.InvoicesUpdateItemCategoryParams{
				CategoryID: e.categoryID, ItemID: e.id, UserID: ownerID, InvoiceID: invoiceID,
			})
			if err != nil {
				return err
			}
		}
		return nil
	})
}
