// Package dashboard 提供儀表板，對應 lib/dashboardHelpers.ts 的 computeDashboardPayload、
// lib/dashboardForecast.ts、lib/dashboardInsights.ts 與 app/api/dashboard。
//
// 收支彙總在 reports，這裡只有儀表板才用到的部分。
package dashboard

import (
	"cmp"
	"context"
	"slices"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/reports"
	"github.com/es94111/AssetPilot/server/internal/stocks"
)

// Holding 對應 StockHoldingSummary，是一檔還有持股的股票。金額是股票本身的幣別，取兩位小數。
type Holding struct {
	StockID      string  `json:"stockId"`
	Symbol       string  `json:"symbol"`
	Name         string  `json:"name"`
	Shares       float64 `json:"shares"`
	AvgCost      float64 `json:"avgCost"`
	CurrentPrice float64 `json:"currentPrice"`
	Currency     string  `json:"currency"`
	MarketValue  float64 `json:"marketValue"`
	UnrealizedPL float64 `json:"unrealizedPL"`
	Priced       bool    `json:"priced"` // 沒有現價時是 false，市值與損益都是 0
}

// LargestHolding 是市值最大的持股。
type LargestHolding struct {
	Name        string  `json:"name"`
	Symbol      string  `json:"symbol"`
	MarketValue float64 `json:"marketValue"`
	Share       float64 `json:"share"` // 百分比，取一位小數
}

// PortfolioHealth 對應 DashboardResponse.portfolioHealth。
type PortfolioHealth struct {
	Available          bool            `json:"available"`
	UnavailableReason  *string         `json:"unavailableReason"` // noHoldings、missingPrices 或 mixedCurrencies
	Currency           *string         `json:"currency"`          // 持股幣別不只一種時是 null
	MarketValue        float64         `json:"marketValue"`
	TotalCost          float64         `json:"totalCost"`
	UnrealizedGrossPL  float64         `json:"unrealizedGrossPL"`
	CostReturnRate     *float64        `json:"costReturnRate"`
	PricedHoldingCount int             `json:"pricedHoldingCount"`
	HoldingCount       int             `json:"holdingCount"`
	LargestHolding     *LargestHolding `json:"largestHolding"`
}

// Portfolio 對應 getStockPortfolioStatus 的結果。
type Portfolio struct {
	MarketValue          float64         `json:"marketValue"`
	UnpricedHoldingCount int             `json:"unpricedHoldingCount"`
	Holdings             []Holding       `json:"holdings"`
	Health               PortfolioHealth `json:"health"`
}

// LoadPortfolio 對應 getStockPortfolioStatus，只讀資料庫裡的現價，不會對外連線。
func LoadPortfolio(ctx context.Context, db dbq.DBTX, ownerID string) (Portfolio, error) {
	q := dbq.New(reports.NodePlan(db))
	rows, err := q.DashboardStocks(ctx, ownerID)
	if err != nil {
		return Portfolio{}, err
	}
	if len(rows) == 0 {
		return summarizePortfolio(nil), nil
	}
	trades, err := q.DashboardStockTrades(ctx, ownerID)
	if err != nil {
		return Portfolio{}, err
	}
	dividends, err := stocks.LoadDividendShares(ctx, reports.NodePlan(db), ownerID, "")
	if err != nil {
		return Portfolio{}, err
	}
	history := map[string][]dbq.DashboardStockTradesRow{}
	for _, t := range trades {
		history[t.StockID] = append(history[t.StockID], t)
	}
	var positions []position
	for _, s := range rows {
		p, err := newPosition(s, history[s.ID], dividends[s.ID])
		if err != nil {
			return Portfolio{}, err
		}
		if p.Shares > 0 {
			positions = append(positions, p)
		}
	}
	return summarizePortfolio(positions), nil
}

// position 是還沒四捨五入的持股。
type position struct {
	Holding
	cost float64
}

// newPosition 計算一檔股票的持股。
func newPosition(s dbq.DashboardStocksRow, trades []dbq.DashboardStockTradesRow, dividends []stocks.DividendShares) (position, error) {
	trades, err := stocks.WithUnbooked(trades, dividends,
		func(t dbq.DashboardStockTradesRow) stocks.TradeShares {
			return stocks.TradeShares{Date: t.Date, Type: t.Type, Shares: t.Shares, Price: t.Price, Note: deref(t.Note), DividendID: deref(t.LinkedDividendID)}
		},
		func(d stocks.DividendShares) dbq.DashboardStockTradesRow {
			return dbq.DashboardStockTradesRow{Date: d.Date, Type: "buy", Shares: d.Shares}
		})
	if err != nil {
		return position{}, err
	}
	var list []stocks.Trade
	for _, t := range trades {
		if t.Type == "buy" || t.Type == "sell" {
			list = append(list, stocks.Trade{
				Date: t.Date, Sell: t.Type == "sell", Shares: reports.Decimal(t.Shares), Price: reports.Decimal(t.Price),
				Fee: reports.Decimal(deref(t.Fee)), Tax: reports.Decimal(deref(t.Tax)),
			})
		}
	}
	fifo, err := stocks.CalcFIFO(list)
	if err != nil {
		return position{}, err
	}
	c := apd.MakeErrDecimal(money.Default)
	var average apd.Decimal
	shares, err := fifo.TotalShares.Float64()
	if err != nil {
		return position{}, err
	}
	p := position{Holding: Holding{
		StockID: s.ID, Symbol: s.Symbol, Name: cmp.Or(s.Name, s.Symbol, "—"), Shares: shares,
		CurrentPrice: deref(s.CurrentPrice), Currency: money.NormalizeCurrency(deref(s.Currency)),
	}}
	if shares <= 0 {
		return p, c.Err()
	}
	c.Quo(&average, fifo.TotalCost, reports.Decimal(shares))
	if err := c.Err(); err != nil {
		return position{}, err
	}
	if p.AvgCost, err = average.Float64(); err != nil {
		return position{}, err
	}
	if p.cost, err = fifo.TotalCost.Float64(); err != nil {
		return position{}, err
	}
	if p.Priced = p.CurrentPrice > 0; p.Priced {
		p.MarketValue = float64(shares * p.CurrentPrice)
		p.UnrealizedPL = p.MarketValue - p.cost
	}
	return p, nil
}

func summarizePortfolio(positions []position) Portfolio {
	out := Portfolio{Holdings: []Holding{}}
	var total, cost float64
	var priced []position
	var currencies []string
	for _, p := range positions {
		currencies = append(currencies, p.Currency)
		if p.Priced {
			priced = append(priced, p)
			total += p.MarketValue
			cost += p.cost
		} else {
			out.UnpricedHoldingCount++
		}
		h := p.Holding
		h.AvgCost, h.MarketValue, h.UnrealizedPL = money.Round2(h.AvgCost), money.Round2(h.MarketValue), money.Round2(h.UnrealizedPL)
		out.Holdings = append(out.Holdings, h)
	}
	slices.Sort(currencies)
	currencies = slices.Compact(currencies)

	round := money.Round2
	health := &out.Health
	if len(currencies) == 1 {
		health.Currency = &currencies[0]
		if currencies[0] == "TWD" {
			round = money.JSRound
		}
	}
	out.MarketValue = round(total)
	health.MarketValue, health.TotalCost, health.UnrealizedGrossPL = out.MarketValue, round(cost), round(total-cost)
	health.PricedHoldingCount, health.HoldingCount = len(priced), len(positions)
	switch {
	case len(positions) == 0:
		health.UnavailableReason = new("noHoldings")
	case len(currencies) > 1:
		health.UnavailableReason = new("mixedCurrencies")
	case len(priced) == 0:
		health.UnavailableReason = new("missingPrices")
	default:
		health.Available = true
	}
	if cost > 0 {
		health.CostReturnRate = new(tenths((total - cost) / cost))
	}
	if len(priced) > 0 && total > 0 {
		largest := slices.MaxFunc(priced, func(a, b position) int { return cmp.Compare(a.MarketValue, b.MarketValue) })
		health.LargestHolding = &LargestHolding{largest.Name, largest.Symbol, round(largest.MarketValue), tenths(largest.MarketValue / total)}
	}
	return out
}

// tenths 把比例換成百分比，取一位小數。
func tenths(ratio float64) float64 { return money.JSRound(float64(ratio*1000)) / 10 }

func deref[T any](p *T) T {
	if p == nil {
		var zero T
		return zero
	}
	return *p
}
