// Package networth 計算每個帳戶與每檔股票在某一天值多少台幣。首頁的總資產、總資產走勢與年度月表都從這裡加總，
// 同一天才會是同一個數字。
package networth

import (
	"cmp"
	"context"
	"slices"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/quotes"
	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/stocks"
)

// Latest 當成日期使用，代表目前的餘額與持股，和帳戶頁、持股頁一樣包含日期在未來的交易。
const Latest = "9999-12-31"

// Value 是一個帳戶或一檔股票在某一天的台幣金額。
type Value struct {
	TWD       float64
	NoRate    bool // 有餘額但沒有匯率，沒有算進去
	NoPrice   bool // 有持股但完全沒有股價，沒有算進去
	Estimated bool // 沒有當月的收盤價，用目前的股價代替
}

// Book 是一本帳的全部帳戶與股票，讀一次就能算出任何一天。設定不計入總資產的帳戶不在裡面。
type Book struct {
	Accounts []Account
	Stocks   []Stock
}

// Account 是一個帳戶。
type Account struct {
	Name     string
	Category string // accounts 的類別，例如 accounts.CreditCard
	Currency string // 已經正規化

	rate    float64
	hasRate bool
	initial float64
	current float64  // 目前的餘額，照帳戶頁的順序相加
	changes []change // 依日期排序
}

type change struct {
	date   string
	amount float64
}

// Stock 是一檔股票，包含下市與賣光的。
type Stock struct {
	Symbol, Name string
	Market       string // 已經正規化
	CloseKey     string // stock_month_close_prices 的 symbol

	price, fx float64
	held      stocks.History
}

// Load 用固定的查詢次數讀出所有帳戶與股票，順序和年度月表相同。
func Load(ctx context.Context, tx pgx.Tx, ownerID string) (Book, error) {
	q := dbq.New(tx)
	table, err := rates.Load(ctx, tx, ownerID)
	if err != nil {
		return Book{}, err
	}
	var out Book
	rows, err := q.ReportsBoardAccounts(ctx, ownerID)
	if err != nil {
		return Book{}, err
	}
	rows = slices.DeleteFunc(rows, func(a dbq.ReportsBoardAccountsRow) bool { return deref(a.ExcludeFromTotal) == 1 })
	position := make(map[string]int, len(rows))
	for i, a := range rows {
		position[a.ID] = i
		rate, ok := table.Lookup(deref(a.Currency))
		out.Accounts = append(out.Accounts, Account{
			Name: a.Name, Category: cmp.Or(deref(a.Category), accounts.CategoryFromType(deref(a.AccountType))),
			Currency: money.NormalizeCurrency(deref(a.Currency)), rate: rate, hasRate: ok,
			initial: deref(a.InitialBalance), current: deref(a.InitialBalance),
		})
	}
	entries, err := q.HomeEntries(ctx, ownerID)
	if err != nil {
		return Book{}, err
	}
	for _, e := range entries {
		i, ok := position[e.AccountID]
		if !ok {
			continue
		}
		a := &out.Accounts[i]
		amount := accounts.Delta(accounts.Entry{Type: e.Type, Amount: e.Amount, Currency: e.Currency, OriginalAmount: e.OriginalAmount}, a.Currency, a.rate)
		a.current += amount
		a.changes = append(a.changes, change{e.Date, amount})
	}
	for _, a := range out.Accounts {
		slices.SortStableFunc(a.changes, func(x, y change) int { return cmp.Compare(x.date, y.date) })
	}

	list, err := q.HomeStocks(ctx, ownerID)
	if err != nil || len(list) == 0 {
		return out, err
	}
	ids := make([]string, len(list))
	for i, s := range list {
		ids[i] = s.ID
	}
	held, err := stocks.LoadHistories(ctx, tx, ownerID, ids)
	if err != nil {
		return Book{}, err
	}
	for _, s := range list {
		market := stocks.NormalizeMarket(deref(s.Market))
		fx, _ := table.Lookup(stocks.Currency(market)) // 台幣與美元一定有內建的匯率
		out.Stocks = append(out.Stocks, Stock{
			Symbol: s.Symbol, Name: s.Name, Market: market, CloseKey: stocks.CloseKey(market, s.Symbol),
			price: deref(s.CurrentPrice), fx: fx, held: held[s.ID],
		})
	}
	return out, nil
}

// CloseKeys 列出每檔股票的 CloseKey，用來讀取月底收盤價。
func (b Book) CloseKeys() []string {
	out := make([]string, len(b.Stocks))
	for i, s := range b.Stocks {
		out[i] = s.CloseKey
	}
	return out
}

// Values 計算帳戶在每一天的台幣金額，信用卡的欠款是負的。dates 要由早到晚，最後一個可以是 Latest。
//
// 外幣一律用現在的匯率：資料庫沒有過去的匯率。
func (a Account) Values(dates []string) []Value {
	out := make([]Value, len(dates))
	balance, next := a.initial, 0
	for i, date := range dates {
		if date == Latest {
			balance = a.current
		}
		for ; date != Latest && next < len(a.changes) && a.changes[next].date <= date; next++ {
			balance += a.changes[next].amount
		}
		rounded := money.Round2(balance) // 和帳戶頁相同：先取兩位小數，換算後再取一次
		if a.hasRate {
			out[i].TWD = money.Round2(rounded * a.rate)
		} else {
			out[i].NoRate = rounded != 0
		}
	}
	return out
}

// Shares 是某一天的持股。
func (s Stock) Shares(date string) float64 {
	if date == Latest {
		return s.held.Latest()
	}
	return s.held.At(date)
}

// Values 計算股票在每一天的台幣市值，取到整數，和持股頁相同。
// 過去的月底用當天的持股乘上當月收盤價，沒有收盤價時用目前的股價。
func (s Stock) Values(dates []string, closes map[quotes.MonthClose]float64) ([]Value, error) {
	out := make([]Value, len(dates))
	for i, date := range dates {
		price, shares := s.price, s.Shares(date)
		if shares <= 0 {
			continue
		}
		if date != Latest {
			if locked := closes[quotes.MonthClose{Symbol: s.CloseKey, Month: date[:7]}]; locked > 0 {
				price = locked
			} else {
				out[i].Estimated = true
			}
		}
		if !(price > 0) {
			out[i].NoPrice = true
			continue
		}
		_, value, err := stocks.MarketValue(shares, price, s.fx)
		if err != nil {
			return nil, err
		}
		out[i].TWD = stocks.RoundPlaces(value, 0)
	}
	return out, nil
}

// Worth 是某一天的總資產，台幣。Total = Cash + Stocks + Debt。
type Worth struct {
	Total  float64 `json:"total"`
	Cash   float64 `json:"cash"`   // 信用卡欠款以外的所有帳戶，透支的銀行帳戶是負的，信用卡多繳的錢是正的
	Stocks float64 `json:"stocks"` // 台幣整數
	Debt   float64 `json:"debt"`   // 信用卡的欠款，是負數

	Unpriced     int      `json:"-"` // 有持股但沒有股價的檔數
	MissingRates []string `json:"-"` // 有餘額但沒有匯率的幣別，沒有算進去
	Estimated    bool     `json:"-"` // 有股票沒有當月的收盤價，用目前的股價代替
}

// Complete 是每一檔持股都有當時的股價，每個帳戶都有匯率。
func (w Worth) Complete() bool { return !w.Estimated && w.Unpriced == 0 && len(w.MissingRates) == 0 }

// Totals 計算每一天的總資產。dates 要由早到晚，最後一個可以是 Latest。
func (b Book) Totals(dates []string, closes map[quotes.MonthClose]float64) ([]Worth, error) {
	out := make([]Worth, len(dates))
	for _, a := range b.Accounts {
		for i, v := range a.Values(dates) {
			p := &out[i]
			switch {
			case v.NoRate:
				if !slices.Contains(p.MissingRates, a.Currency) {
					p.MissingRates = append(p.MissingRates, a.Currency)
				}
			case a.Category == accounts.CreditCard && v.TWD < 0:
				p.Debt += v.TWD
			default:
				p.Cash += v.TWD
			}
		}
	}
	for _, s := range b.Stocks {
		values, err := s.Values(dates, closes)
		if err != nil {
			return nil, err
		}
		for i, v := range values {
			p := &out[i]
			p.Stocks += v.TWD
			p.Estimated = p.Estimated || v.Estimated
			if v.NoPrice {
				p.Unpriced++
			}
		}
	}
	for i := range out {
		p := &out[i]
		p.Cash, p.Debt = money.Round2(p.Cash), money.Round2(p.Debt)
		p.Total = money.Round2(p.Cash + p.Stocks + p.Debt)
		slices.Sort(p.MissingRates)
	}
	return out, nil
}

func deref[T any](p *T) T {
	if p == nil {
		var zero T
		return zero
	}
	return *p
}
