package invoices

import (
	"context"
	"errors"

	"github.com/cockroachdb/apd/v3"
	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/money"
)

// imported 是同步結果的回應。
type imported struct {
	Period          string `json:"period"`
	Imported        int    `json:"imported"`
	AlreadyImported int    `json:"alreadyImported"`
	Matched         int32  `json:"matched"`
}

// importInvoices 對應同名的 Node 函式，必須在拿到發票鎖之後執行。
func importInvoices(ctx context.Context, q *dbq.Queries, ownerID, period string, source []providerInvoice) (imported, error) {
	out := imported{Period: period}
	method, err := currentMethod(ctx, q, ownerID)
	if err != nil {
		return out, err
	}
	for _, in := range source {
		id := ids.New()
		n, err := q.InvoicesInsert(ctx, dbq.InvoicesInsertParams{
			ID: id, UserID: ownerID, InvoiceNumber: in.InvoiceNumber, IssueDate: in.IssueDate, IssuedAt: in.IssuedAt,
			Period: period, SellerName: in.SellerName, SellerID: in.SellerID, InvoiceTotal: in.InvoiceTotal, AllocationMethod: method,
		})
		if err != nil {
			return out, err
		}
		target := dbq.InvoicesImportedRow{ID: id, DetailsDiscountTotal: "0"}
		if n > 0 {
			out.Imported++
		}
		if len(in.Items) == 0 && in.DetailsDiscountTotal == "0" {
			continue
		}
		if n == 0 {
			// 發票總額改變時不是同一份明細，保留原本的內容。
			target, err = q.InvoicesImported(ctx, dbq.InvoicesImportedParams{
				UserID: ownerID, InvoiceNumber: in.InvoiceNumber, IssueDate: in.IssueDate, InvoiceTotal: in.InvoiceTotal,
			})
			if errors.Is(err, pgx.ErrNoRows) {
				continue
			}
			if err != nil {
				return out, err
			}
		}
		if err := mergeItems(ctx, q, ownerID, target, in); err != nil {
			return out, err
		}
	}
	out.AlreadyImported = len(source) - out.Imported
	out.Matched, err = q.InvoicesMatch(ctx, ownerID)
	return out, err
}

func conflicting(stored, incoming *string) bool {
	return deref(stored) != "" && deref(incoming) != "" && *stored != *incoming
}

func firstText(values ...string) string {
	for _, v := range values {
		if v != "" {
			return v
		}
	}
	return ""
}

func firstPresent(a, b *string) *string {
	if a != nil {
		return a
	}
	return b
}

func sameText(a, b *string) bool { return (a == nil) == (b == nil) && deref(a) == deref(b) }

// mergeItems 對應 mergeInvoiceItems，把新取得的明細補進已匯入的發票。
//
// 既有品項必須是新明細的開頭，否則整張略過，使用者填好的分類與金額才不會對到別的品項。
func mergeItems(ctx context.Context, q *dbq.Queries, ownerID string, target dbq.InvoicesImportedRow, in providerInvoice) error {
	var stored []dbq.ExpenseInvoiceItem
	if len(in.Items) > 0 {
		var err error
		if stored, err = getItems(ctx, q, ownerID, target.ID); err != nil {
			return err
		}
	}
	if len(stored) > len(in.Items) {
		return nil
	}
	for i, item := range stored {
		add := in.Items[i]
		if item.Position != int64(i) || item.Name != add.Name ||
			conflicting(item.Quantity, add.Quantity) || conflicting(item.UnitPrice, add.UnitPrice) ||
			conflicting(&item.Subtotal, &add.Subtotal) {
			return nil
		}
	}

	known, err := money.ParseDecimal(target.DetailsDiscountTotal)
	if err != nil {
		return err
	}
	discount, err := money.ParseDecimal(in.DetailsDiscountTotal)
	if err != nil {
		return err
	}
	if discount.Cmp(known) > 0 {
		err := q.InvoicesSetDiscount(ctx, dbq.InvoicesSetDiscountParams{
			DetailsDiscountTotal: fixed(discount), UserID: ownerID, InvoiceID: target.ID,
		})
		if err != nil {
			return err
		}
	} else {
		discount = known
	}
	if len(in.Items) == 0 {
		return nil
	}

	merged, err := mergeSubtotals(stored, in.Items, discount)
	if err != nil {
		return err
	}
	for i, add := range in.Items {
		if i >= len(stored) {
			err = q.InvoicesInsertItem(ctx, dbq.InvoicesInsertItemParams{
				ID: ids.New(), UserID: ownerID, InvoiceID: target.ID, Position: int64(i), Name: add.Name,
				Quantity: add.Quantity, UnitPrice: add.UnitPrice, Subtotal: add.Subtotal, AdjustedSubtotal: merged[i],
			})
		} else {
			item := stored[i]
			next := dbq.InvoicesFillItemParams{
				Quantity: firstPresent(item.Quantity, add.Quantity), UnitPrice: firstPresent(item.UnitPrice, add.UnitPrice),
				Subtotal: firstText(item.Subtotal, add.Subtotal), AdjustedSubtotal: merged[i], UserID: ownerID, ItemID: item.ID,
			}
			if sameText(next.Quantity, item.Quantity) && sameText(next.UnitPrice, item.UnitPrice) &&
				next.Subtotal == item.Subtotal && next.AdjustedSubtotal == item.AdjustedSubtotal {
				continue
			}
			err = q.InvoicesFillItem(ctx, next)
		}
		if err != nil {
			return err
		}
	}
	return nil
}

// mergeSubtotals 決定每個品項折扣後的小計。
//
// 每次同步拿到的折扣可能不完整，所以取已知與新值中較低的。合併後的折扣超過整張發票已知的
// 折扣時不合併，沿用原本的小計。stored 比 items 少的部分是新品項。
func mergeSubtotals(stored []dbq.ExpenseInvoiceItem, items []providerItem, discount *apd.Decimal) ([]string, error) {
	merged := make([]string, len(items))
	var total apd.Decimal
	for i, add := range items {
		var item dbq.ExpenseInvoiceItem
		if i < len(stored) {
			item = stored[i]
		}
		merged[i] = firstText(item.AdjustedSubtotal, add.AdjustedSubtotal)
		if merged[i] == "" {
			continue
		}
		lowest, err := money.ParseDecimal(merged[i])
		if err != nil {
			return nil, err
		}
		if item.AdjustedSubtotal != "" && add.AdjustedSubtotal != "" {
			other, err := money.ParseDecimal(add.AdjustedSubtotal)
			if err != nil {
				return nil, err
			}
			if other.Cmp(lowest) < 0 {
				lowest = other
			}
			merged[i] = fixed(lowest)
		}
		if gross := firstText(add.Subtotal, item.Subtotal); gross != "" {
			value, err := money.ParseDecimal(gross)
			if err != nil {
				return nil, err
			}
			c := apd.MakeErrDecimal(money.Default)
			c.Sub(value, value, lowest)
			c.Add(&total, &total, value)
			if err := c.Err(); err != nil {
				return nil, err
			}
		}
	}
	if total.Cmp(discount) <= 0 {
		return merged, nil
	}
	for i, add := range items {
		merged[i] = add.Subtotal
		if i < len(stored) {
			merged[i] = firstText(stored[i].AdjustedSubtotal, add.Subtotal)
		}
	}
	return merged, nil
}
