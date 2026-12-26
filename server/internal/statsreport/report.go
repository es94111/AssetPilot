package statsreport

import (
	"cmp"
	"context"
	"math"
	"slices"
	"time"

	"github.com/cockroachdb/apd/v3"
	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/mailer"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/reports"
	"github.com/es94111/AssetPilot/server/internal/stocks"
)

// figures 是一份報表需要的資料庫內容。
type figures struct {
	totals     dbq.StatsReportTotalsRow
	accounts   []dbq.StatsReportAccountsRow
	entries    []dbq.AccountsOwnerEntriesRow // 所有帳戶的交易
	categories []topCategory                 // 由大到小。日報是本月，週報與月報是這一期
	recent     []dbq.StatsReportRecentRow    // 只有日報需要
	daily      []dbq.StatsReportDailyRow     // 週報與月報每天的收支，沒有交易的日期不在裡面
	largest    []dbq.StatsReportLargestRow   // 週報與月報最大的幾筆支出
	months     []dbq.StatsReportMonthsRow    // 月報最近幾個月，包含這一期
	goals      []goalProgress                // 週報與月報還在進行的存錢目標
	badGoals   []string                      // 日期看不懂、沒有放進信裡的存錢目標
	budget     *float64                      // 總預算。日報與週報是本月，月報是上個月
	count      int                           // 這一期的收支筆數
	before     int                           // 前一期的收支筆數
	stocks     []dbq.StatsReportStocksRow
	trades     []dbq.StatsReportStockTradesRow
	dividends  map[string][]stocks.DividendShares // 每檔股票的配股
	rates      rates.Map                          // 用到的幣別換成台幣的匯率
}

type balance struct {
	currency string
	amount   float64
}

// holdings 是股票的合計，和儀表板的投資組合相同：沒有股價的不算成本、市值與損益，否則會變成賠光。
type holdings struct {
	unpriced                int // 還沒有股價的檔數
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
type Email struct {
	Subject, HTML, Text string
	Images              []mailer.Image
}

// Reader 是收信的人。Ledger 是共用帳本的名稱，個人帳本是空字串。
type Reader struct{ Name, Address, Ledger string }

// Build 讀取一期的收支並寫成信。ownerID 是資料擁有者。時區無效時回傳錯誤。
func (s *Service) Build(ctx context.Context, ownerID, freq, timezone string, to Reader, now time.Time) (Email, error) {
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
	for _, id := range f.badGoals {
		s.d.Log.Warn("存錢目標的日期無效，沒有放進報表信", "goal", id)
	}
	r, err := assemble(c, f)
	if err != nil {
		return Email{}, err
	}
	return r.email(to, config.MailLinkOrigin(s.d.Env))
}

func load(ctx context.Context, tx pgx.Tx, owner string, c calendar) (f figures, err error) {
	q := dbq.New(tx)
	if f.totals, err = q.StatsReportTotals(ctx, dbq.StatsReportTotalsParams{
		UserID: owner, MonthPattern: c.month + "%", CompareStart: c.compare.start, CompareEnd: c.compare.end,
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
	if err = f.loadSpending(ctx, tx, owner, c); err != nil {
		return f, err
	}
	budgetMonth := c.month
	if c.kind == monthly {
		budgetMonth = c.period.start[:7]
	}
	budget, err := q.HomeTotalBudget(ctx, dbq.HomeTotalBudgetParams{UserID: owner, YearMonth: budgetMonth})
	if err != nil {
		return f, err
	}
	if len(budget) > 0 && budget[0] >= 1 {
		f.budget = &budget[0]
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

// loadSpending 讀取這一期的分類與明細。日報短，只列出每一筆；週報與月報看的是節奏和變化。
func (f *figures) loadSpending(ctx context.Context, tx pgx.Tx, owner string, c calendar) error {
	q := dbq.New(tx)
	now, err := reports.LoadPeriod(ctx, tx, owner, c.period.start, c.period.end)
	if err != nil {
		return err
	}
	earlier, err := reports.LoadPeriod(ctx, tx, owner, c.compare.start, c.compare.end)
	if err != nil {
		return err
	}
	f.count, f.before = now.Count, earlier.Count
	if c.kind == daily {
		if f.recent, err = q.StatsReportRecent(ctx, dbq.StatsReportRecentParams{UserID: owner, PeriodStart: c.period.start, PeriodEnd: c.period.end}); err != nil {
			return err
		}
		f.categories, err = monthCategories(ctx, tx, owner, c.month)
		return err
	}
	if f.categories, err = topCategories(now, earlier); err != nil {
		return err
	}
	if f.daily, err = q.StatsReportDaily(ctx, dbq.StatsReportDailyParams{UserID: owner, PeriodStart: c.period.start, PeriodEnd: c.period.end}); err != nil {
		return err
	}
	if f.largest, err = q.StatsReportLargest(ctx, dbq.StatsReportLargestParams{UserID: owner, PeriodStart: c.period.start, PeriodEnd: c.period.end}); err != nil {
		return err
	}
	if c.kind == monthly {
		first := c.period.start
		for range trendMonths - 1 {
			first = monthBefore(first[:7]).start
		}
		if f.months, err = q.StatsReportMonths(ctx, dbq.StatsReportMonthsParams{UserID: owner, FromDate: first, ToDate: c.period.end}); err != nil {
			return err
		}
	}
	f.goals, f.badGoals, err = loadGoals(ctx, tx, owner, c.period)
	return err
}

// trendMonths 是月報往回看幾個月，包含這一期。
const trendMonths = 6

// goalProgress 是一個存錢目標到這一期最後一天為止的進度。
type goalProgress struct {
	accounts.GoalView
	Gained  float64 // 這一期多了多少
	Reached bool    // 在這一期達成
}

// loadGoals 列出還沒達成的目標，以及剛好在這一期達成的。更早達成的不用每次都提。
// 日期無效的放在 bad，一個壞掉的目標不能讓整封信寄不出去。
func loadGoals(ctx context.Context, tx pgx.Tx, owner string, p period) (out []goalProgress, bad []string, err error) {
	list, err := accounts.ListGoals(ctx, tx, owner)
	if err != nil {
		return nil, nil, err
	}
	for _, goal := range list {
		if !isDate(goal.StartDate) || !isDate(goal.TargetDate) {
			bad = append(bad, goal.ID)
			continue
		}
		if goal.StartDate > p.end || goal.TargetAmount < 1 {
			continue
		}
		earlier, err := accounts.GoalSaved(ctx, tx, owner, goal, addDays(p.start, -1))
		if err != nil {
			return nil, nil, err
		}
		if earlier >= goal.TargetAmount {
			continue
		}
		view, err := accounts.ViewGoal(ctx, tx, owner, goal, p.end)
		if err != nil {
			return nil, nil, err
		}
		out = append(out, goalProgress{view, view.ContributedAmount - earlier, view.Achieved})
	}
	slices.SortStableFunc(out, func(a, b goalProgress) int { return cmp.Compare(b.ProgressPercent, a.ProgressPercent) })
	return out, bad, nil
}

func isDate(s string) bool {
	_, err := time.Parse(time.DateOnly, s)
	return err == nil
}

// topCategory 是一個父分類花了多少。
type topCategory struct {
	Name, Color string
	Total       float64
	Before      float64 // 前一期
}

const topCount = 5

func monthCategories(ctx context.Context, tx pgx.Tx, owner, month string) ([]topCategory, error) {
	p, err := reports.LoadPeriod(ctx, tx, owner, month+"-01", month+"-31")
	if err != nil {
		return nil, err
	}
	return topCategories(p, reports.Period{})
}

// topCategories 由大到小列出這一期的父分類，照發票拆分，和報表、首頁相同。
func topCategories(now, before reports.Period) (out []topCategory, err error) {
	at := func(c reports.PeriodCategory) int {
		return slices.IndexFunc(out, func(t topCategory) bool { return t.Name == c.Name && t.Color == c.Color })
	}
	for _, c := range now.Categories {
		if c.Type != "expense" {
			continue
		}
		amount, err := reports.Decimal(c.Amount).Float64()
		if err != nil {
			return nil, err
		}
		i := at(c)
		if i < 0 {
			i, out = len(out), append(out, topCategory{Name: c.Name, Color: c.Color})
		}
		out[i].Total += amount
	}
	for _, c := range before.Categories {
		if i := at(c); i >= 0 && c.Type == "expense" {
			amount, err := reports.Decimal(c.Amount).Float64()
			if err != nil {
				return nil, err
			}
			out[i].Before += amount
		}
	}
	slices.SortStableFunc(out, func(a, b topCategory) int { return cmp.Compare(b.Total, a.Total) })
	return out, nil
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
	list, err := positions(f.stocks, f.trades, f.dividends, f.rates)
	if err != nil {
		return report{}, err
	}
	r.stock = summarize(list)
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

// position 是一檔還持有的股票，換算成台幣整數。
type position struct {
	cost, value float64
	priced      bool
}

// positions 對應 buildStockSummary 的每一檔。股數、成本與取整都和持股頁相同，美股換算成台幣。
func positions(list []dbq.StatsReportStocksRow, trades []dbq.StatsReportStockTradesRow, dividends map[string][]stocks.DividendShares, fx rates.Map) (out []position, err error) {
	byStock := map[string][]dbq.StatsReportStockTradesRow{}
	for _, t := range trades {
		byStock[t.StockID] = append(byStock[t.StockID], t)
	}
	for _, stock := range list {
		history, err := stocks.WithUnbooked(byStock[stock.ID], dividends[stock.ID],
			func(t dbq.StatsReportStockTradesRow) stocks.TradeShares {
				return stocks.TradeShares{Date: t.Date, Type: t.Type, Shares: t.Shares, Price: t.Price, Note: t.Note, DividendID: t.LinkedDividendID}
			},
			func(d stocks.DividendShares) dbq.StatsReportStockTradesRow {
				return dbq.StatsReportStockTradesRow{Date: d.Date, Type: "buy", Shares: d.Shares}
			})
		if err != nil {
			return nil, err
		}
		var list []stocks.Trade
		for _, t := range history {
			if t.Type == "buy" || t.Type == "sell" {
				list = append(list, stocks.Trade{Date: t.Date, Sell: t.Type == "sell", Shares: reports.Decimal(t.Shares), Price: reports.Decimal(t.Price),
					Fee: reports.Decimal(t.Fee), Tax: reports.Decimal(t.Tax)})
			}
		}
		fifo, err := stocks.CalcFIFO(list)
		if err != nil {
			return nil, err
		}
		if fifo.TotalShares.Sign() <= 0 {
			continue
		}
		rate := reports.Decimal(fx[stocks.Currency(stock.Market)])
		c := apd.MakeErrDecimal(money.Default)
		var cost, value apd.Decimal
		c.Mul(&cost, fifo.TotalCost, rate)
		c.Mul(&value, c.Mul(&value, fifo.TotalShares, reports.Decimal(stock.CurrentPrice)), rate)
		if err := c.Err(); err != nil {
			return nil, err
		}
		out = append(out, position{cost: stocks.RoundPlaces(&cost, 0), value: stocks.RoundPlaces(&value, 0), priced: stock.CurrentPrice > 0})
	}
	return out, nil
}

func summarize(list []position) (h holdings) {
	for _, p := range list {
		if !p.priced {
			h.unpriced++
			continue
		}
		h.count++
		h.cost += p.cost
		h.value += p.value
	}
	h.unrealized = h.value - h.cost
	if h.cost > 0 {
		pct := h.unrealized / h.cost * 100
		h.returnPct = &pct
	}
	return h
}
