package statsreport

import (
	"context"
	"math"
	"slices"
	"time"

	"github.com/cockroachdb/apd/v3"
	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/stocks"
)

// figures 是一份報表需要的資料庫內容。
type figures struct {
	totals     dbq.StatsReportTotalsRow
	accounts   []dbq.StatsReportAccountsRow
	entries    []dbq.AccountsOwnerEntriesRow // 所有帳戶的交易
	categories []dbq.StatsReportTopCategoriesRow
	recent     []dbq.StatsReportRecentRow
	days       []dbq.StatsReportDailyRow // 只有週報需要
	stocks     []dbq.StatsReportStocksRow
	trades     []dbq.StatsReportStockTradesRow
	dividends  map[string][]stocks.DividendShares // 每檔股票的配股
	rates      rates.Map                          // 用到的幣別換成台幣的匯率
}

type balance struct {
	currency string
	amount   float64
}

// holdings 對應 buildStockSummary。
type holdings struct {
	count                   int
	cost, value, unrealized float64
	returnPct               *float64 // 沒有成本時是 nil
}

// report 是信件要顯示的內容，對應 buildUserStatsReport。
type report struct {
	calendar
	figures
	net, periodNet                       float64
	incomeChange, expenseChange, netDiff *float64 // 前一期是 0 而這期不是時無法計算，為 nil
	balances                             []balance
	stock                                holdings
}

// Email 是一封寫好的統計信。
type Email struct{ Subject, HTML string }

// Build 對應 buildUserStatsReport 加上 renderStatsEmailHtml。
//
// ownerID 是資料擁有者，name 與 address 是收件人。時區無效時回傳錯誤。
func (s *Service) Build(ctx context.Context, ownerID, freq, timezone, name, address string, now time.Time) (Email, error) {
	c, err := newCalendar(freq, timezone, now)
	if err != nil {
		return Email{}, err
	}
	var f figures
	if err := s.d.Store.ReadSnapshot(ctx, func(tx pgx.Tx) (err error) {
		f, err = load(ctx, tx, ownerID, c)
		return err
	}); err != nil {
		return Email{}, err
	}
	r, err := assemble(c, f)
	if err != nil {
		return Email{}, err
	}
	return Email{Subject: r.subject(), HTML: r.html(name, address)}, nil
}

func load(ctx context.Context, tx pgx.Tx, owner string, c calendar) (f figures, err error) {
	q := dbq.New(tx)
	month := c.month + "%"
	if f.totals, err = q.StatsReportTotals(ctx, dbq.StatsReportTotalsParams{
		UserID: owner, MonthPattern: month, CompareStart: c.compare.start, CompareEnd: c.compare.end,
		PeriodStart: c.period.start, PeriodEnd: c.period.end,
	}); err != nil {
		return f, err
	}
	if f.accounts, err = q.StatsReportAccounts(ctx, owner); err != nil {
		return f, err
	}
	if f.entries, err = q.AccountsOwnerEntries(ctx, owner); err != nil {
		return f, err
	}
	// 月報列出上個月的支出分類，日報與週報列出本月。
	if c.kind == monthly {
		month = ""
	}
	if f.categories, err = q.StatsReportTopCategories(ctx, dbq.StatsReportTopCategoriesParams{
		UserID: owner, MonthPattern: month, PeriodStart: c.period.start, PeriodEnd: c.period.end,
	}); err != nil {
		return f, err
	}
	if f.recent, err = q.StatsReportRecent(ctx, dbq.StatsReportRecentParams{
		UserID: owner, PeriodStart: c.period.start, PeriodEnd: c.period.end,
	}); err != nil {
		return f, err
	}
	if c.kind == weekly {
		if f.days, err = q.StatsReportDaily(ctx, dbq.StatsReportDailyParams{
			UserID: owner, PeriodStart: c.period.start, PeriodEnd: c.period.end,
		}); err != nil {
			return f, err
		}
	}
	if f.stocks, err = q.StatsReportStocks(ctx, owner); err != nil {
		return f, err
	}
	if f.trades, err = q.StatsReportStockTrades(ctx, owner); err != nil {
		return f, err
	}
	if f.dividends, err = stocks.LoadDividendShares(ctx, tx, owner, ""); err != nil {
		return f, err
	}
	f.rates = rates.Map{}
	for _, currency := range f.currencies() {
		if f.rates[currency], err = rates.ToTWD(ctx, tx, owner, currency); err != nil {
			return f, err
		}
	}
	return f, nil
}

// currencies 列出需要換算匯率的幣別。
func (f figures) currencies() (out []string) {
	for _, a := range f.accounts {
		out = append(out, money.NormalizeCurrency(a.Currency))
	}
	for _, s := range f.stocks {
		out = append(out, stocks.Currency(s.Market))
	}
	slices.Sort(out)
	return slices.Compact(out)
}

func assemble(c calendar, f figures) (r report, err error) {
	t := f.totals
	r = report{calendar: c, figures: f, net: t.MonthIncome - t.MonthExpense, periodNet: t.PeriodIncome - t.PeriodExpense}
	r.incomeChange = change(t.PeriodIncome, t.CompareIncome)
	r.expenseChange = change(t.PeriodExpense, t.CompareExpense)
	r.netDiff = change(r.periodNet, t.CompareIncome-t.CompareExpense)
	r.balances = sumBalances(f.accounts, f.entries, f.rates)
	if r.stock, err = summarize(f.stocks, f.trades, f.dividends, f.rates); err != nil {
		return report{}, err
	}
	return r, nil
}

// change 對應 pctChange。
func change(current, previous float64) *float64 {
	var pct float64
	if previous != 0 {
		pct = (current - previous) / math.Abs(previous) * 100
	} else if current != 0 {
		return nil
	}
	return &pct
}

// sumBalances 依幣別加總帳戶餘額，保留幣別第一次出現的順序。每個帳戶的餘額和帳戶頁相同，以帳戶自己的幣別計算。
func sumBalances(list []dbq.StatsReportAccountsRow, rows []dbq.AccountsOwnerEntriesRow, fx rates.Map) []balance {
	entries := map[string][]accounts.Entry{}
	for _, e := range rows {
		entries[e.AccountID] = append(entries[e.AccountID], accounts.Entry{Type: e.Type, Amount: e.Amount, Currency: e.Currency, OriginalAmount: e.OriginalAmount})
	}
	var out []balance
	at := map[string]int{}
	for _, a := range list {
		if a.ExcludeFromTotal != 0 {
			continue
		}
		currency := money.NormalizeCurrency(a.Currency)
		i, ok := at[currency]
		if !ok {
			i = len(out)
			at[currency] = i
			out = append(out, balance{currency: currency})
		}
		out[i].amount += accounts.Sum(a.InitialBalance, currency, fx[currency], entries[a.ID])
	}
	return out
}

// summarize 對應 buildStockSummary，用平均成本計算目前持股，美股換算成台幣後再加總。
// 同一天持股不足時先算買進，和先進先出相同，見 stocks.SettleOrder。
//
// float64(...) 不能省略，否則 arm64 會把乘法與加法合併成一次運算，結果和 Node 不同。
func summarize(list []dbq.StatsReportStocksRow, trades []dbq.StatsReportStockTradesRow, dividends map[string][]stocks.DividendShares, fx rates.Map) (holdings, error) {
	byStock := map[string][]dbq.StatsReportStockTradesRow{}
	for _, t := range trades {
		byStock[t.StockID] = append(byStock[t.StockID], t)
	}
	var h holdings
	var cost, value float64
	for _, stock := range list {
		var shares, spent float64
		history, err := stocks.WithUnbooked(byStock[stock.ID], dividends[stock.ID],
			func(t dbq.StatsReportStockTradesRow) stocks.TradeShares {
				return stocks.TradeShares{Date: t.Date, Type: t.Type, Shares: t.Shares, Price: t.Price, Note: t.Note, DividendID: t.LinkedDividendID}
			},
			func(d stocks.DividendShares) dbq.StatsReportStockTradesRow {
				return dbq.StatsReportStockTradesRow{Date: d.Date, Type: "buy", Shares: d.Shares}
			})
		if err != nil {
			return holdings{}, err
		}
		order, err := settleOrder(history)
		if err != nil {
			return holdings{}, err
		}
		for _, i := range order {
			t := history[i]
			switch {
			case t.Type == "buy":
				shares += t.Shares
				spent += float64(t.Shares*t.Price) + t.Fee + t.Tax
			case t.Type == "sell" && shares > 0:
				spent -= float64(spent * min(1, t.Shares/shares))
				shares -= t.Shares
			}
		}
		if shares <= 0 {
			continue
		}
		h.count++
		rate := fx[stocks.Currency(stock.Market)]
		cost += float64(spent * rate)
		value += float64(float64(shares*stock.CurrentPrice) * rate)
	}
	gain := value - cost
	h.cost, h.value, h.unrealized = money.JSRound(cost), money.JSRound(value), money.JSRound(gain)
	if cost > 0 {
		pct := gain / cost * 100
		h.returnPct = &pct
	}
	return h, nil
}

func settleOrder(history []dbq.StatsReportStockTradesRow) ([]int, error) {
	trades := make([]stocks.Trade, len(history))
	for i, t := range history {
		shares, err := new(apd.Decimal).SetFloat64(t.Shares)
		if err != nil {
			return nil, err
		}
		trades[i] = stocks.Trade{Date: t.Date, Sell: t.Type == "sell", Shares: shares}
	}
	return stocks.SettleOrder(trades)
}
