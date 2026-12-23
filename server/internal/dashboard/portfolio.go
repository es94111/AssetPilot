// Package dashboard 提供儀表板，對應 lib/dashboardHelpers.ts 的 computeDashboardPayload、
// lib/dashboardForecast.ts、lib/dashboardInsights.ts 與 app/api/dashboard。
//
// 收支彙總在 reports，這裡只有儀表板才用到的部分。
package dashboard

import (
	"context"
	"errors"

	"github.com/es94111/AssetPilot/server/internal/dbq"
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
	return Portfolio{}, errors.New("尚未完成")
}
