// Package spending 計算某一類花了多少。預算、推播、AI 工具、存錢目標、報表、首頁與報表信都用這裡的拆分，
// 同一筆支出在每個地方才會算在同一類。
package spending

import (
	"context"
	"strings"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/invoices"
	"github.com/es94111/AssetPilot/server/internal/money"
)

// Split 把綁有發票明細的支出依品項拆到各分類，其他的維持原樣。shares 來自 invoices.CategoryShares。
//
// 拆出來的合計和交易金額不同時，整筆交易不拆。assign 回傳一個品項的那一份，categoryID 是空字串時代表
// 品項沒有分類，要沿用交易的分類。
func Split[T any](entries []T, shares map[string][]invoices.CategoryShare, id func(T) string, amount func(T) *apd.Decimal,
	assign func(e T, categoryID string, amount int64) T) []T {
	if len(shares) == 0 {
		return entries
	}
	out := make([]T, 0, len(entries))
	for _, e := range entries {
		items := shares[id(e)]
		var total int64
		for _, s := range items {
			total += s.Amount
		}
		if len(items) == 0 || amount(e).Cmp(apd.New(total, 0)) != 0 {
			out = append(out, e)
			continue
		}
		for _, s := range items {
			category := ""
			if s.CategoryID != nil {
				category = *s.CategoryID
			}
			out = append(out, assign(e, category, s.Amount))
		}
	}
	return out
}

type part struct {
	id, date, category string
	amount             *apd.Decimal
}

// Spending 是一段期間計入統計的支出，已經照發票拆到各分類。
type Spending struct {
	parts  []part
	parent map[string]string // 分類的上層，沒有上層是空字串。已刪除的分類不在裡面
}

// Load 讀取一段期間的支出，日期包含頭尾兩天，金額是台幣。db 請傳同一個交易，才會和其他數字對得起來。
func Load(ctx context.Context, db dbq.DBTX, ownerID, from, to string) (Spending, error) {
	q := dbq.New(db)
	rows, err := q.SpendingEntries(ctx, dbq.SpendingEntriesParams{UserID: ownerID, FromDate: from, ToDate: to})
	if err != nil {
		return Spending{}, err
	}
	parts := make([]part, len(rows))
	for i, r := range rows {
		amount, err := money.ParseDecimal(r.Amount)
		if err != nil || amount.Form != apd.Finite { // 升級後的資料庫可能有 NaN 與無限大
			amount = new(apd.Decimal)
		}
		parts[i] = part{r.ID, r.Date, r.CategoryID, amount}
	}
	shares, err := invoices.CategoryShares(ctx, db, ownerID, from, to)
	if err != nil {
		return Spending{}, err
	}
	s := Spending{parent: map[string]string{}, parts: Split(parts, shares, func(p part) string { return p.id }, func(p part) *apd.Decimal { return p.amount },
		func(p part, category string, amount int64) part {
			if category != "" {
				p.category = category
			}
			p.amount = apd.New(amount, 0)
			return p
		})}
	categories, err := q.SpendingCategories(ctx, ownerID)
	for _, c := range categories {
		s.parent[c.ID] = c.ParentID
	}
	return s, err
}

// Total 是日期以 prefix 開頭（例如 2026-12）的支出裡，屬於 categoryID 的合計。categoryID 是空字串時是全部支出。
// 父分類（包括已刪除的）包含子分類。
func (s Spending) Total(categoryID, prefix string) (float64, error) {
	total, c := new(apd.Decimal), apd.MakeErrDecimal(money.Default)
	for _, p := range s.parts {
		if strings.HasPrefix(p.date, prefix) && (categoryID == "" || p.category == categoryID || s.parent[p.category] == categoryID && s.parent[categoryID] == "") {
			c.Add(total, total, p.amount)
		}
	}
	if err := c.Err(); err != nil {
		return 0, err
	}
	return total.Float64()
}

// Exists 是分類還在不在。
func (s Spending) Exists(categoryID string) bool { _, ok := s.parent[categoryID]; return ok }
