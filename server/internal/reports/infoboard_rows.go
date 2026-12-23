package reports

import (
	"cmp"
	"context"
	"regexp"
	"slices"
	"strconv"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/textx"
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
	rate   func(code *string) (currency string, rate float64, err error)
}

func (r *boardReader) lastDay() string { return LastDate(r.months[r.visible]) }

// accounts 對應 buildAccountRows，計算每個帳戶各月底的餘額。信用卡列在負債，只看欠款。
func (r *boardReader) accounts(ctx context.Context) error {
	r.assets, r.debts = []BoardRow{}, []BoardRow{}
	rows, err := r.q.ReportsBoardAccounts(ctx, r.userID)
	if err != nil {
		return err
	}
	rows = slices.DeleteFunc(rows, func(a dbq.ReportsBoardAccountsRow) bool { return deref(a.ExcludeFromTotal) == 1 })
	ids := make([]string, len(rows))
	for i, a := range rows {
		ids[i] = a.ID
	}
	all, err := r.q.ReportsBoardEntries(ctx, dbq.ReportsBoardEntriesParams{UserID: r.userID, AccountIds: ids, ThroughDate: r.lastDay()})
	if err != nil {
		return err
	}
	entries := map[string][]dbq.ReportsBoardEntriesRow{}
	for _, e := range all {
		entries[e.AccountID] = append(entries[e.AccountID], e)
	}
	for _, a := range rows {
		currency, rate, err := r.rate(a.Currency)
		if err != nil {
			return err
		}
		category := cmp.Or(deref(a.Category), accounts.CategoryFromType(deref(a.AccountType)))
		row := BoardRow{Group: cmp.Or(accountGroups[category], "帳戶"), Item: a.Name}
		created := textx.Slice(deref(a.CreatedAt), 10)
		changes := make([]float64, len(entries[a.ID]))
		for i, e := range entries[a.ID] {
			changes[i] = accounts.Delta(accounts.Entry{Type: e.Type, Amount: e.Amount, Currency: e.Currency, OriginalAmount: e.OriginalAmount}, currency, rate)
		}
		for m := range r.visible + 1 {
			end := LastDate(r.months[m])
			if boardDate.MatchString(created) && created > end {
				continue // 還沒有這個帳戶
			}
			balance := deref(a.InitialBalance)
			for i, e := range entries[a.ID] {
				if e.Date <= end {
					balance += changes[i]
				}
			}
			row.Values[m] = money.JSRound(float64(balance * rate))
			if category == accounts.CreditCard {
				row.Values[m] = max(0, -row.Values[m])
			}
		}
		if category == accounts.CreditCard {
			r.debts = append(r.debts, row)
		} else {
			r.assets = append(r.assets, row)
		}
	}
	return nil
}

// stocks 讀取股票與到本月為止的交易，市值等取得收盤價以後才計算。
func (r *boardReader) stocks(ctx context.Context) error {
	rows, err := r.q.ReportsBoardStocks(ctx, r.userID)
	if err != nil || len(rows) == 0 {
		return err
	}
	all, err := r.q.ReportsBoardTrades(ctx, dbq.ReportsBoardTradesParams{UserID: r.userID, ThroughDate: r.lastDay()})
	if err != nil {
		return err
	}
	trades := map[string][]dbq.ReportsBoardTradesRow{}
	for _, t := range all {
		trades[t.StockID] = append(trades[t.StockID], t)
	}
	dividends, err := stocks.LoadDividendShares(ctx, r.db, r.userID, r.lastDay())
	if err != nil {
		return err
	}
	for _, s := range rows {
		_, rate, err := r.rate(s.Currency)
		if err != nil {
			return err
		}
		list, err := stocks.WithUnbooked(trades[s.ID], dividends[s.ID],
			func(t dbq.ReportsBoardTradesRow) stocks.TradeShares {
				return stocks.TradeShares{Date: t.Date, Type: t.Type, Shares: t.Shares, Price: t.Price, Note: deref(t.Note), DividendID: deref(t.LinkedDividendID)}
			},
			func(d stocks.DividendShares) dbq.ReportsBoardTradesRow {
				return dbq.ReportsBoardTradesRow{Date: d.Date, Type: "buy", Shares: d.Shares}
			})
		if err != nil {
			return err
		}
		r.board.stocks = append(r.board.stocks, boardStock{s, rate, list})
	}
	return nil
}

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

// dividends 對應 buildCashDividendRow，現金股利接在收入的最後一列。
func (r *boardReader) dividends(ctx context.Context) error {
	rows, err := r.q.ReportsBoardDividends(ctx, dbq.ReportsBoardDividendsParams{UserID: r.userID, FromDate: r.months[0] + "-01", ToDate: r.lastDay()})
	if err != nil {
		return err
	}
	row := BoardRow{Item: "現金股利"}
	for _, d := range rows {
		m := r.monthIndex(d.Date)
		if m < 0 {
			continue
		}
		_, rate, err := r.rate(d.Currency)
		if err != nil {
			return err
		}
		row.Values[m] += float64(deref(d.CashDividend) * rate)
	}
	if row.Values != (monthValues{}) {
		r.income = append(r.income, row.rounded())
	}
	return nil
}

func (b BoardRow) rounded() BoardRow {
	for m, v := range b.Values {
		b.Values[m] = money.JSRound(v)
	}
	return b
}
