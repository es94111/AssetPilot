package mcpserver

import (
	"context"

	"github.com/es94111/AssetPilot/server/internal/dashboard"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/stocks"
)

func (c *caller) listHoldings(ctx context.Context, args arguments) (outcome, error) {
	scope, err := c.scope(ctx, args, false)
	if err != nil {
		return outcome{}, err
	}
	var p dashboard.Portfolio
	err = c.read(ctx, func(q *queries) (err error) {
		p, err = dashboard.LoadPortfolio(ctx, q.db, scope.OwnerID)
		return err
	})
	if p.Holdings == nil {
		p.Holdings = []dashboard.Holding{}
	}
	return queried("stock_holdings", struct {
		Holdings    []dashboard.Holding       `json:"holdings"`
		MarketValue float64                   `json:"marketValue"`
		Health      dashboard.PortfolioHealth `json:"health"`
	}{p.Holdings, p.MarketValue, p.Health}), err
}

type stockTransactionItem struct {
	ID       string  `json:"id"`
	StockID  string  `json:"stockId"`
	Market   string  `json:"market"`
	Currency string  `json:"currency"`
	Symbol   string  `json:"symbol"`
	Name     string  `json:"name"`
	Type     string  `json:"type"`
	Shares   float64 `json:"shares"`
	Price    float64 `json:"price"`
	Fee      float64 `json:"fee"`
	Tax      float64 `json:"tax"`
	DayTrade bool    `json:"dayTrade"`
	Date     string  `json:"date"`
	Note     string  `json:"note"`
}

func (c *caller) listStockTransactions(ctx context.Context, args arguments) (outcome, error) {
	stock, from, to, kind := args.text("stockId"), args.text("dateFrom"), args.text("dateTo"), args.text("type")
	return listOwned(c, ctx, args, "stock_transactions_list",
		func(q *queries, owner string) (int64, error) {
			return q.MCPCountStockTransactions(ctx, dbq.MCPCountStockTransactionsParams{UserID: owner, StockID: stock, DateFrom: from, DateTo: to, Type: kind})
		},
		func(q *queries, owner string, p page) ([]dbq.MCPStockTransactionsRow, error) {
			return q.MCPStockTransactions(ctx, dbq.MCPStockTransactionsParams{
				UserID: owner, StockID: stock, DateFrom: from, DateTo: to, Type: kind, PageSize: p.limit(), Skip: p.skip(),
			})
		},
		func(t dbq.MCPStockTransactionsRow) stockTransactionItem { return stockTransactionItem(t) })
}

type dividendItem struct {
	ID             string  `json:"id"`
	StockID        string  `json:"stockId"`
	Market         string  `json:"market"`
	Currency       string  `json:"currency"`
	Symbol         string  `json:"symbol"`
	Name           string  `json:"name"`
	Date           string  `json:"date"`
	CashDividend   float64 `json:"cashDividend"`
	StockShares    float64 `json:"stockDividendShares"`
	Reinvest       bool    `json:"reinvest"`
	ReinvestShares float64 `json:"reinvestShares"`
	ReinvestPrice  float64 `json:"reinvestPrice"`
	Note           string  `json:"note"`
}

func (c *caller) listDividends(ctx context.Context, args arguments) (outcome, error) {
	stock, from, to := args.text("stockId"), args.text("dateFrom"), args.text("dateTo")
	return listOwned(c, ctx, args, "stock_dividends_list",
		func(q *queries, owner string) (int64, error) {
			return q.MCPCountStockDividends(ctx, dbq.MCPCountStockDividendsParams{UserID: owner, StockID: stock, DateFrom: from, DateTo: to})
		},
		func(q *queries, owner string, p page) ([]dbq.MCPStockDividendsRow, error) {
			return q.MCPStockDividends(ctx, dbq.MCPStockDividendsParams{
				UserID: owner, StockID: stock, DateFrom: from, DateTo: to, PageSize: p.limit(), Skip: p.skip(),
			})
		},
		func(d dbq.MCPStockDividendsRow) dividendItem {
			return dividendItem{
				d.ID, d.StockID, d.Market, d.Currency, d.Symbol, d.Name, d.Date, d.CashDividend, d.StockDividendShares,
				d.Reinvest, d.ReinvestShares, d.ReinvestPrice, d.Note,
			}
		})
}

type stockRecurringItem struct {
	ID        string  `json:"id"`
	StockID   string  `json:"stockId"`
	Market    string  `json:"market"`
	Currency  string  `json:"currency"`
	Symbol    string  `json:"symbol"`
	Name      string  `json:"name"`
	Amount    float64 `json:"amount"`
	Frequency string  `json:"frequency"`
	StartDate *string `json:"startDate"`
	IsActive  bool    `json:"isActive"`
	Note      string  `json:"note"`
}

func (c *caller) listStockRecurring(ctx context.Context, args arguments) (outcome, error) {
	return listOwned(c, ctx, args, "stock_recurring_list",
		func(q *queries, owner string) (int64, error) { return q.MCPCountStockRecurring(ctx, owner) },
		func(q *queries, owner string, p page) ([]dbq.MCPStockRecurringRow, error) {
			return q.MCPStockRecurring(ctx, dbq.MCPStockRecurringParams{UserID: owner, PageSize: p.limit(), Skip: p.skip()})
		},
		func(r dbq.MCPStockRecurringRow) stockRecurringItem { return stockRecurringItem(r) })
}

func (c *caller) realized(ctx context.Context, args arguments) (outcome, error) {
	scope, err := c.scope(ctx, args, false)
	if err != nil {
		return outcome{}, err
	}
	p, err := paginate(args)
	if err != nil {
		return outcome{}, err
	}
	var report stocks.RealizedReport
	err = c.read(ctx, func(q *queries) (err error) {
		report, err = stocks.LoadRealized(ctx, q.db, c.d.Now(), scope.OwnerID, stocks.RealizedOptions{
			DateFrom: args.text("dateFrom"), DateTo: args.text("dateTo"), StockID: args.text("stockId"),
		})
		return err
	})
	total := int64(len(report.Entries))
	start := min(p.skip(), total)
	return queried("stock_realized_pl", struct {
		listing[stocks.RealizedEntry]
		Summary stocks.RealizedSummary `json:"summary"`
	}{paged(p, total, report.Entries[start:min(start+p.limit(), total)]), report.Summary}), err
}
