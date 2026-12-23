package reports

import (
	"cmp"
	"context"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
)

// Period 是一段期間的收支，對應 summarizeComparisonPeriod。儀表板用兩段期間比較增減。
type Period struct {
	Income, Expense, Net *apd.Decimal
	Count                int // 交易筆數，拆分發票不影響
	Categories           []PeriodCategory
}

// PeriodCategory 是一筆金額與它的上層分類，對應 DashboardComparisonCategory。同一分類可以有很多筆。
type PeriodCategory struct {
	Type       string  `json:"type"`
	CategoryID *string `json:"categoryId"` // 沒有分類時是 nil
	Name       string  `json:"name"`
	Color      string  `json:"color"`
	Amount     any     `json:"amount"` // 十進位文字或數字
}

// LoadPeriod 對應 summarizeComparisonPeriod，日期包含頭尾兩天。db 請傳 Store.ReadSnapshot 的交易。
func LoadPeriod(ctx context.Context, db dbq.DBTX, ownerID, from, to string) (Period, error) {
	rows, err := dbq.New(NodePlan(db)).ReportsIncomeExpense(ctx, dbq.ReportsIncomeExpenseParams{UserID: ownerID, FromDate: from, ToDate: to})
	if err != nil {
		return Period{}, err
	}
	var income, expense []entry
	for _, r := range rows {
		if e := newEntry(dbq.ReportsTransactionsRow(r)); e.kind == "income" {
			income = append(income, e)
		} else {
			expense = append(expense, e)
		}
	}
	p := Period{Count: len(rows), Net: new(apd.Decimal)}
	if p.Income, err = sum(income); err != nil {
		return Period{}, err
	}
	if p.Expense, err = sum(expense); err != nil {
		return Period{}, err
	}
	if _, err = money.Default.Sub(p.Net, p.Income, p.Expense); err != nil {
		return Period{}, err
	}
	parts, err := splitByInvoice(ctx, db, ownerID, from, to, expense)
	if err != nil {
		return Period{}, err
	}
	p.Categories = append(topCategories("income", categoryRows(income)), topCategories("expense", parts)...)
	return p, nil
}

func topCategories(kind string, rows []CategoryRow) []PeriodCategory {
	out := make([]PeriodCategory, len(rows))
	for i, r := range rows {
		out[i] = PeriodCategory{
			Type: kind, Name: cmp.Or(r.ParentName, r.Name, uncategorized),
			Color: cmp.Or(r.ParentColor, r.Color, uncategorizedColor), Amount: r.Amount,
		}
		if id := cmp.Or(jsin.String(r.ParentID), jsin.String(r.CategoryID)); id != "" {
			out[i].CategoryID = &id
		}
	}
	return out
}

// Minus 是這一段期間減去 other 的差額，只計算金額。
func (p Period) Minus(other Period) (Period, error) {
	out := Period{Income: new(apd.Decimal), Expense: new(apd.Decimal), Net: new(apd.Decimal)}
	c := apd.MakeErrDecimal(money.Default)
	c.Sub(out.Income, p.Income, other.Income)
	c.Sub(out.Expense, p.Expense, other.Expense)
	c.Sub(out.Net, p.Net, other.Net)
	return out, c.Err()
}

// Amounts 把金額轉成輸出用的數字。
func (p Period) Amounts() (income, expense, net float64, err error) {
	for target, d := range map[*float64]*apd.Decimal{&income: p.Income, &expense: p.Expense, &net: p.Net} {
		if *target, err = number(d); err != nil {
			return 0, 0, 0, err
		}
	}
	return income, expense, net, nil
}
