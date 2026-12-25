package reports

import (
	"cmp"
	"context"
	"regexp"
	"slices"
	"strconv"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/invoices"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/spending"
	"github.com/es94111/AssetPilot/server/internal/stocks"
)

var (
	boardDate      = regexp.MustCompile(`^(\d{4})-(\d{2})-\d{2}$`)
	investmentName = regexp.MustCompile(`(?i)投資|股票|基金|ETF`)
	accountGroups  = map[string]string{"bank": "銀行", "cash": "現金", "virtual_wallet": "虛擬錢包", accounts.CreditCard: "信用卡"}
)

type boardReader struct {
	*board
	db     dbq.DBTX
	q      *dbq.Queries
	userID string
	rate   func(currency string) (float64, error)
}

func (r *boardReader) lastDay() string { return LastDate(r.months[r.visible]) }

// monthIndex 對應 monthIndexFor，不是今年的有效月份時回傳 -1。
func (r *boardReader) monthIndex(date string) int {
	m := boardDate.FindStringSubmatch(date)
	if m == nil || m[1] != r.months[0][:4] {
		return -1
	}
	month, _ := strconv.Atoi(m[2])
	if month < 1 || month > 12 {
		return -1
	}
	return month - 1
}

type boardCategory struct {
	BoardRow
	parentOrder, order int64
	total              float64
}

// categories 對應 buildCategoryRows，統計每個分類各月的收入或支出。同名的分類合併成一列。
func (r *boardReader) categories(ctx context.Context, kind string) ([]BoardRow, error) {
	rows, err := r.q.ReportsBoardCategories(ctx, dbq.ReportsBoardCategoriesParams{
		UserID: r.userID, Type: kind, FromDate: r.months[0] + "-01", ToDate: r.lastDay(),
	})
	if err != nil {
		return nil, err
	}
	if kind == "expense" {
		if rows, err = r.splitCategories(ctx, rows); err != nil {
			return nil, err
		}
	}
	var list []*boardCategory
	byName := map[[2]string]*boardCategory{}
	for _, t := range rows {
		m := r.monthIndex(t.Date)
		if m < 0 {
			continue
		}
		key := [2]string{deref(t.CatParentName), cmp.Or(deref(t.CatName), uncategorized)}
		c := byName[key]
		if c == nil {
			c = &boardCategory{BoardRow: BoardRow{Group: key[0], Item: key[1]}, parentOrder: 9999, order: 9999}
			if t.CatSortOrder != nil {
				c.parentOrder, c.order = *t.CatSortOrder, *t.CatSortOrder
			}
			if t.CatParentSortOrder != nil {
				c.parentOrder = *t.CatParentSortOrder
			}
			if kind == "expense" && investmentName.MatchString(c.Group+" "+c.Item) {
				c.Tone = "investment"
			}
			byName[key] = c
			list = append(list, c)
		}
		c.Values[m] += t.Amount
	}
	names := make([]string, len(list))
	for i, c := range list {
		names[i] = c.Item
		for _, v := range c.Values {
			c.total += v
		}
	}
	order, err := r.nameOrder(ctx, names)
	if err != nil {
		return nil, err
	}
	slices.SortStableFunc(list, func(a, b *boardCategory) int {
		return cmp.Or(cmp.Compare(a.parentOrder, b.parentOrder), cmp.Compare(a.order, b.order),
			cmp.Compare(b.total, a.total), cmp.Compare(order[a.Item], order[b.Item]))
	})
	out := make([]BoardRow, len(list))
	for i, c := range list {
		out[i] = c.rounded()
	}
	return out, nil
}

// splitCategories 照發票把支出拆到各分類，和報表相同。
func (r *boardReader) splitCategories(ctx context.Context, rows []dbq.ReportsBoardCategoriesRow) ([]dbq.ReportsBoardCategoriesRow, error) {
	shares, err := invoices.CategoryShares(ctx, r.db, r.userID, r.months[0]+"-01", r.lastDay())
	if err != nil || len(shares) == 0 {
		return rows, err
	}
	list, err := r.q.ReportsBoardExpenseCategories(ctx, r.userID)
	if err != nil {
		return nil, err
	}
	categories := map[string]dbq.ReportsBoardExpenseCategoriesRow{}
	for _, c := range list {
		categories[c.ID] = c
	}
	return spending.Split(rows, shares, func(t dbq.ReportsBoardCategoriesRow) string { return t.ID },
		func(t dbq.ReportsBoardCategoriesRow) *apd.Decimal { return Decimal(t.Amount) },
		func(t dbq.ReportsBoardCategoriesRow, category string, amount int64) dbq.ReportsBoardCategoriesRow {
			if c, ok := categories[category]; ok {
				t.CatName, t.CatSortOrder, t.CatParentName, t.CatParentSortOrder = &c.CatName, c.CatSortOrder, c.CatParentName, c.CatParentSortOrder
			}
			t.Amount = float64(amount)
			return t
		}), nil
}

// nameOrder 取得名稱在 zh-Hant 語系的順位，對應 localeCompare(name, "zh-Hant")。
func (r *boardReader) nameOrder(ctx context.Context, names []string) (map[string]int64, error) {
	order := map[string]int64{}
	if len(names) < 2 {
		return order, nil
	}
	rows, err := r.q.SmartassistNameRanks(ctx, names)
	for _, row := range rows {
		order[row.Name] = row.Rank
	}
	return order, err
}

// dividends 對應 buildCashDividendRow，現金股利接在收入的最後一列。只算到今天，還沒發放的不是收入，和持股頁的已領股利相同。
func (r *boardReader) dividends(ctx context.Context) error {
	rows, err := r.q.ReportsBoardDividends(ctx, dbq.ReportsBoardDividendsParams{UserID: r.userID, FromDate: r.months[0] + "-01", ToDate: r.today})
	if err != nil {
		return err
	}
	row := BoardRow{Item: "現金股利"}
	for _, d := range rows {
		m := r.monthIndex(d.Date)
		if m < 0 {
			continue
		}
		rate, err := r.rate(stocks.Currency(deref(d.Market)))
		if err != nil {
			return err
		}
		twd, err := stocks.DividendTWD(deref(d.CashDividend), rate)
		if err != nil {
			return err
		}
		row.Values[m] += twd
	}
	if row.Values != (monthValues{}) {
		r.income = append(r.income, row)
	}
	return nil
}

func (b BoardRow) rounded() BoardRow {
	for m, v := range b.Values {
		b.Values[m] = money.JSRound(v)
	}
	return b
}
