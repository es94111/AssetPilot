package imports

import (
	"cmp"
	"context"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

// duplicates 記下帳本裡每種內容各有幾筆。內容相同的交易可以有好幾筆，例如同一天買了兩杯一樣的咖啡，
// 所以用次數扣，不能只看有沒有。
type duplicates struct {
	count map[string]int
	// exact 另外比對轉帳的另一個帳戶、手續費的原交易。只有內容相同的有好幾筆時才需要，用來決定略過哪一筆。
	exact map[string]int
	same  map[string]string // 帳本的分類與帳戶對應匯入時會找到的那一個
}

// loadDuplicates 把帳本的分類與帳戶換成匯入時會找到的那一個，同名的才不會當成不同。
// 已經不在的分類與帳戶在匯出檔裡是空白。
func loadDuplicates(ctx context.Context, q *dbq.Queries, ownerID string, categories []dbq.ImportsCategoriesRow, accounts []dbq.ImportsAccountsRow, known lookup) (duplicates, error) {
	rows, err := q.ImportsTransactionKeys(ctx, ownerID)
	if err != nil {
		return duplicates{}, err
	}
	names, same := make(map[string]string, len(categories)), make(map[string]string, len(categories)+len(accounts))
	for _, c := range categories {
		names[c.ID] = c.Name
	}
	for _, c := range categories {
		name := c.Name
		if parent, child := names[c.ParentID]; child {
			name = parent + categorySeparator + name
		}
		same[c.ID] = known.categories[nameKey{c.Type, name}]
	}
	for _, a := range accounts {
		same[a.ID] = known.accounts[a.Name]
	}
	d := duplicates{make(map[string]int, len(rows)), map[string]int{}, same}
	for _, t := range rows {
		k := contentKey(t.Date, t.Type, same[t.CategoryID], t.Amount, same[t.AccountID], t.Note)
		d.count[k]++
		if t.TransferToAccountID != "" {
			d.exact[exactKey(k, same[t.TransferToAccountID])]++
		}
	}
	return d, nil
}

// contentKey 不看備註前後的空白與換行的寫法，網頁讀取檔案時會去掉。
func contentKey(date, kind, categoryID string, amount float64, accountID, note string) string {
	if strings.ContainsRune(note, '\r') {
		note = strings.ReplaceAll(strings.ReplaceAll(note, "\r\n", "\n"), "\r", "\n")
	}
	return audit.TxHash(date, kind, categoryID, amount, accountID, jsin.Trim(note))
}

// loadFees 讀取帳本裡的手續費與它們的原交易。檔案裡有手續費時才需要。
func (d duplicates) loadFees(ctx context.Context, q *dbq.Queries, ownerID string) error {
	fees, err := q.ImportsFees(ctx, ownerID)
	for _, t := range fees {
		k := contentKey(t.Date, "expense", d.same[t.CategoryID], t.Amount, d.same[t.AccountID], t.Note)
		d.exact[exactKey(k, purchaseKey(t.Currency, t.OriginalAmount))]++
	}
	return err
}

// exactKey 的 detail 是轉入帳戶，或手續費的原交易。
func exactKey(content, detail string) string { return content + "\x01" + detail }

// contents 列出這一列在帳本裡可能的寫法。
func (t *transactionRow) contents() []string {
	keys := make([]string, 1, 3)
	keys[0] = contentKey(t.date, t.kind, t.categoryID, t.amount, t.accountID, t.note)
	if t.written != t.amount { // 修正前匯入的外幣交易，amount 存的是檔案裡的原幣金額
		keys = append(keys, contentKey(t.date, t.kind, t.categoryID, t.written, t.accountID, t.note))
	}
	if t.otherCategoryID != "" { // 舊版匯入時不看收支類型，可能掛在另一種類型的同名分類
		keys = append(keys, contentKey(t.date, t.kind, t.otherCategoryID, t.amount, t.accountID, t.note))
	}
	return keys
}

// drop 拿掉帳本裡已經有的，剩下的才要寫入。檔案裡重複幾次，就扣掉帳本已有的次數。
func (d duplicates) drop(rows []transactionRow) (fresh []transactionRow, skipped int) {
	contents, found := make([][]string, len(rows)), make([]bool, len(rows))
	for i := range rows {
		contents[i] = rows[i].contents()
		detail := cmp.Or(rows[i].toAccount, rows[i].feeOf)
		if detail == "" {
			continue
		}
		for _, k := range contents[i] {
			if e := exactKey(k, detail); d.exact[e] > 0 && d.count[k] > 0 {
				d.exact[e]--
				d.count[k]--
				found[i] = true
				break
			}
		}
	}
	for i := range rows {
		for _, k := range contents[i] {
			if !found[i] && d.count[k] > 0 {
				d.count[k]--
				found[i] = true
			}
		}
		if !found[i] {
			fresh = append(fresh, rows[i])
		}
	}
	return fresh, len(rows) - len(fresh)
}
