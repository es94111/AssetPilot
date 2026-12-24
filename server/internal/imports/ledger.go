package imports

import (
	"context"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// loadLedger 讀出帳本裡和檔案同一天的交易，其他日子的不可能重複，也不會是同一組。
//
// 分類與帳戶換成匯入時會找到的那一個，同名的才不會當成不同。已經不在的分類與帳戶在匯出檔裡是空白。
func loadLedger(ctx context.Context, q *dbq.Queries, j *job, categories []dbq.ImportsCategoriesRow, accounts []dbq.ImportsAccountsRow, known lookup) ([]*half, error) {
	dates := fileDates(j.rows)
	if len(dates) == 0 {
		return nil, nil
	}
	rows, err := q.ImportsLedger(ctx, dbq.ImportsLedgerParams{UserID: j.ownerID, Dates: dates})
	if err != nil {
		return nil, err
	}
	same := known.canonical(categories, accounts)
	list, byID := make([]*half, len(rows)), make(map[string]*half, len(rows))
	for i, t := range rows {
		h := &half{
			id: t.ID, kind: t.Type, date: t.Date, amount: t.Amount, currency: currencyOf(t.Currency), original: t.OriginalAmount, fee: t.FxFee,
			category: same[t.CategoryID], from: same[t.AccountID], to: same[t.TransferToAccountID], note: jsin.Trim(t.Note),
			isFee: t.IsFxFee == 1 && t.Type == "expense", linkedID: t.LinkedID,
		}
		h.contents = []string{contentKey(h.date, h.kind, h.category, h.amount, h.from, t.Note)}
		h.money, h.detail = h.currency, h.to
		list[i], byID[h.id] = h, h
	}
	relink(rows, list, byID)
	for _, h := range list {
		other := byID[h.linkedID]
		if other == nil || other.linkedID != h.id {
			continue
		}
		h.partner = other
		if h.isFee && !other.isFee {
			h.detail = purchaseKey(other.currency, other.original)
		}
	}
	return list, nil
}

// relink 處理只有一邊指著另一邊的舊連結：對方也沒有別的對象時接回來，其他的當成沒有連結。
func relink(rows []dbq.ImportsLedgerRow, list []*half, byID map[string]*half) {
	wanted := map[*half]*half{}
	for i, h := range list {
		if h.linkedID != "" && !rows[i].Mutual {
			wanted[h] = byID[h.linkedID]
			h.linkedID = ""
		}
	}
	for _, h := range list {
		if o := wanted[h]; o != nil && h.linkedID == "" && o.linkedID == "" && (h.transfer() && o.transfer() && h.kind != o.kind || h.isFee != o.isFee && h.kind == "expense" && o.kind == "expense") {
			link(h, o)
		}
	}
}

// fileDates 列出檔案裡看得懂的日期，不重複。
func fileDates(rows []any) (dates []string) {
	seen, written := map[string]bool{}, map[string]bool{}
	for _, row := range rows {
		text := textOr(cell(row, "date", "日期"), "")
		if written[text] {
			continue
		}
		written[text] = true
		if date := usertime.NormalizeDate(text); date != "" && !seen[date] {
			seen[date] = true
			dates = append(dates, date)
		}
	}
	return dates
}

// half 是檔案的一列在比對時的樣子。
func (t *transactionRow) half() *half {
	h := &half{
		kind: t.kind, date: t.date, amount: t.amount, currency: currencyOf(t.currency), original: t.original, fee: t.fee,
		category: t.categoryID, from: t.accountID, to: t.toAccount, note: jsin.Trim(t.note),
		isFee: t.isFee && t.kind == "expense", anyPurchase: t.isFee && t.purchase == "", detail: t.toAccount,
	}
	if h.from == "" {
		h.from = accountText(t.accountName)
	}
	if h.to == "" {
		h.to = accountText(t.toAccountName)
		h.detail = h.to
	}
	if h.isFee {
		h.detail = t.purchase
	}
	if h.money = h.currency; !t.currencyWritten {
		h.money = ""
	}
	h.contents = append(make([]string, 0, 3), contentKey(t.date, t.kind, t.categoryID, t.amount, t.accountID, t.note))
	if t.written != t.amount { // 修正前匯入的外幣交易，amount 存的是檔案裡的原幣金額
		h.contents = append(h.contents, contentKey(t.date, t.kind, t.categoryID, t.written, t.accountID, t.note))
	}
	if t.otherCategoryID != "" { // 舊版匯入時不看收支類型，可能掛在另一種類型的同名分類
		h.contents = append(h.contents, contentKey(t.date, t.kind, t.otherCategoryID, t.amount, t.accountID, t.note))
	}
	return h
}
