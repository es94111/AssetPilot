package reports

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"strconv"
	"time"

	"github.com/cockroachdb/apd/v3"
	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/invoices"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// ErrInvalidDateRange 對應 InvalidDateRangeError。文字會直接回給使用者，狀態碼與其他欄位由各 API 決定。
var ErrInvalidDateRange = errors.New("起始日不可晚於結束日")

// 沒有分類的交易使用的名稱與顏色。
const (
	uncategorized      = "未分類"
	uncategorizedColor = "#94a3b8"
)

// SummaryOptions 對應 TransactionsSummaryOptions。日期是 YYYY-MM-DD，包含頭尾兩天，這裡不檢查格式。
//
// 都沒填是使用者時區的本月，只填 From 是到今天，只填 To 是從那個月的 1 日開始。
type SummaryOptions struct {
	Type     string // 留空代表 expense
	From, To string
}

// LoadSummary 對應 getTransactionsSummary，統計一段期間的收入或支出，金額是台幣。
//
// 不計「不列入統計」的交易。支出綁有發票明細時，分類依品項拆分，每日、每月與總計仍以交易為準。
// timezone 決定「今天」與「本月」，留空時採用 ownerID 的時區設定。日期顛倒時回傳 ErrInvalidDateRange。
//
// 會查詢好幾次，db 請傳 Store.ReadSnapshot 的交易，各項合計才會一致。
// 要換成其他幣別時接著用 ConvertSummary（對應 convertTransactionsSummaryToBaseCurrency）。
func LoadSummary(ctx context.Context, db dbq.DBTX, now time.Time, ownerID string, o SummaryOptions, timezone string) (Summary, error) {
	s, _, err := summarize(ctx, db, now, ownerID, o, timezone)
	return s, err
}

// IncomeExpense 對應 getIncomeExpenseSummaries 的結果。
type IncomeExpense struct {
	Income   Summary `json:"income"`
	Expense  Summary `json:"expense"`
	NetTotal float64 `json:"netTotal"` // 先以十進位相減再轉成數字，不要用兩個 Total 相減
}

// LoadIncomeExpense 對應 getIncomeExpenseSummaries，同一段期間的收入與支出。
// from、to、timezone、db 與錯誤都和 LoadSummary 相同。
func LoadIncomeExpense(ctx context.Context, db dbq.DBTX, now time.Time, ownerID, from, to, timezone string) (IncomeExpense, error) {
	var out IncomeExpense
	var income, expense *apd.Decimal
	var err error
	if out.Income, income, err = summarize(ctx, db, now, ownerID, SummaryOptions{"income", from, to}, timezone); err != nil {
		return IncomeExpense{}, err
	}
	if out.Expense, expense, err = summarize(ctx, db, now, ownerID, SummaryOptions{"expense", from, to}, timezone); err != nil {
		return IncomeExpense{}, err
	}
	var net apd.Decimal
	if _, err = money.Default.Sub(&net, income, expense); err != nil {
		return IncomeExpense{}, err
	}
	out.NetTotal, err = number(&net)
	return out, err
}

// LastDate 對應 lastDateOfMonth，month 是 YYYY-MM。
func LastDate(month string) string {
	year, _ := strconv.Atoi(month[:4])
	number, _ := strconv.Atoi(month[5:])
	return fmt.Sprintf("%s-%02d", month, time.Date(JSYear(year), time.Month(number)+1, 0, 0, 0, 0, 0, time.UTC).Day())
}

// JSYear 是 JavaScript 的 Date 對年份的解讀：0 到 99 年會變成 1900 到 1999 年。
func JSYear(year int) int {
	if year >= 0 && year <= 99 {
		return year + 1900
	}
	return year
}

func (o *SummaryOptions) fill(now time.Time, timezone string) error {
	if o.Type == "" {
		o.Type = "expense"
	}
	if o.From != "" && o.To != "" && o.From > o.To {
		return ErrInvalidDateRange
	}
	today, err := usertime.Today(now, timezone)
	if err != nil {
		return err
	}
	switch {
	case o.From == "" && o.To == "":
		o.From, o.To = today[:7]+"-01", LastDate(today[:7])
	case o.To == "":
		o.To = today
	case o.From == "":
		o.From = textx.Slice(o.To, 7) + "-01"
	}
	return nil
}

// summarize 對應 summarizeTransactions，另外回傳還沒轉成浮點數的總計。
func summarize(ctx context.Context, db dbq.DBTX, now time.Time, ownerID string, o SummaryOptions, timezone string) (Summary, *apd.Decimal, error) {
	q := dbq.New(NodePlan(db))
	if timezone == "" {
		saved, err := q.ReportsTimezone(ctx, ownerID)
		if err != nil && !errors.Is(err, pgx.ErrNoRows) {
			return Summary{}, nil, err
		}
		timezone = deref(saved)
	}
	if err := o.fill(now, timezone); err != nil {
		return Summary{}, nil, err
	}
	rows, err := q.ReportsTransactions(ctx, dbq.ReportsTransactionsParams{UserID: ownerID, FromDate: o.From, ToDate: o.To, Type: o.Type})
	if err != nil {
		return Summary{}, nil, err
	}
	entries := make([]entry, len(rows))
	for i, r := range rows {
		entries[i] = newEntry(r)
	}
	parts := categoryRows(entries)
	if o.Type == "expense" {
		if parts, err = splitByInvoice(ctx, db, ownerID, o.From, o.To, entries); err != nil {
			return Summary{}, nil, err
		}
	}
	out := Summary{PeriodStart: o.From, PeriodEnd: o.To}
	if out.CategoryBreakdown, err = BuildCategoryAggregateNodes(parts); err != nil {
		return Summary{}, nil, err
	}
	if out.CatMap, err = totalsByName(parts); err != nil {
		return Summary{}, nil, err
	}
	if out.DailyMap, err = totalsByPeriod(entries, 10); err != nil {
		return Summary{}, nil, err
	}
	if out.MonthlyMap, err = totalsByPeriod(entries, 7); err != nil {
		return Summary{}, nil, err
	}
	total, err := sum(entries)
	if err != nil {
		return Summary{}, nil, err
	}
	out.Total, err = number(total)
	return out, total, err
}

// entry 是一筆交易與它的分類。
type entry struct {
	id, date, kind string
	amount         *apd.Decimal
	CategoryRow
}

func newEntry(r dbq.ReportsTransactionsRow) entry {
	e := entry{id: r.ID, date: r.Date, kind: r.Type, amount: Decimal(r.Amount)}
	e.CategoryRow = CategoryRow{
		CategoryID: deref(r.CategoryID), Name: deref(r.CatName), Color: deref(r.CatColor),
		ParentID: deref(r.CatParentID), ParentName: deref(r.CatParentName), ParentColor: deref(r.CatParentColor), Amount: r.Amount,
	}
	return e
}

func categoryRows(entries []entry) []CategoryRow {
	out := make([]CategoryRow, len(entries))
	for i, e := range entries {
		out[i] = e.CategoryRow
	}
	return out
}

// splitByInvoice 對應 expandExpenseCategories，把綁有發票明細的支出依品項拆到各分類。
// 品項沒有分類時沿用交易的分類。拆出來的合計和交易金額不同時，整筆交易維持原樣。
func splitByInvoice(ctx context.Context, db dbq.DBTX, ownerID, from, to string, entries []entry) ([]CategoryRow, error) {
	shares, err := invoices.CategoryShares(ctx, db, ownerID, from, to)
	if err != nil {
		return nil, err
	}
	if len(shares) == 0 {
		return categoryRows(entries), nil
	}
	rows, err := dbq.New(db).ReportsExpenseCategories(ctx, ownerID)
	if err != nil {
		return nil, err
	}
	categories := make(map[string]CategoryRow, len(rows))
	for _, r := range rows {
		categories[r.ID] = CategoryRow{
			CategoryID: r.ID, Name: r.CatName, Color: deref(r.CatColor),
			ParentID: deref(r.CatParentID), ParentName: deref(r.CatParentName), ParentColor: deref(r.CatParentColor),
		}
	}
	out := make([]CategoryRow, 0, len(entries))
	for _, e := range entries {
		var total int64
		for _, s := range shares[e.id] {
			total += s.Amount
		}
		if len(shares[e.id]) == 0 || e.amount.Cmp(apd.New(total, 0)) != 0 {
			out = append(out, e.CategoryRow)
			continue
		}
		for _, s := range shares[e.id] {
			row, ok := categories[deref(s.CategoryID)]
			if !ok {
				row = e.CategoryRow
			}
			row.Amount = strconv.FormatInt(s.Amount, 10)
			out = append(out, row)
		}
	}
	return out, nil
}

func totalsByName(rows []CategoryRow) (Buckets[CategoryTotal], error) {
	var sums Buckets[*apd.Decimal]
	colors := map[string]string{}
	c := apd.MakeErrDecimal(money.Default)
	for _, r := range rows {
		name := cmp.Or(r.Name, uncategorized)
		total, ok := sums.Get(name)
		if !ok {
			total = new(apd.Decimal)
			sums.Set(name, total)
			colors[name] = cmp.Or(r.Color, uncategorizedColor)
		}
		c.Add(total, total, Decimal(r.Amount))
	}
	var out Buckets[CategoryTotal]
	for name, total := range sums.All() {
		x, err := number(total)
		if err != nil {
			return out, err
		}
		out.Set(name, CategoryTotal{x, colors[name]})
	}
	return out, c.Err()
}

// totalsByPeriod 依日期的前 size 個字分組：10 是每日，7 是每月。
func totalsByPeriod(entries []entry, size int) (Buckets[float64], error) {
	var sums Buckets[*apd.Decimal]
	c := apd.MakeErrDecimal(money.Default)
	for _, e := range entries {
		period := e.date
		if size < 10 {
			period = textx.Slice(period, size)
		}
		total, ok := sums.Get(period)
		if !ok {
			total = new(apd.Decimal)
			sums.Set(period, total)
		}
		c.Add(total, total, e.amount)
	}
	var out Buckets[float64]
	for period, total := range sums.All() {
		x, err := number(total)
		if err != nil {
			return out, err
		}
		out.Set(period, x)
	}
	return out, c.Err()
}

func sum(entries []entry) (*apd.Decimal, error) {
	total := new(apd.Decimal)
	c := apd.MakeErrDecimal(money.Default)
	for _, e := range entries {
		c.Add(total, total, e.amount)
	}
	return total, c.Err()
}

func deref[T any](p *T) T {
	if p == nil {
		var zero T
		return zero
	}
	return *p
}
