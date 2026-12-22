package stocks

import (
	"errors"
	"strings"
	"time"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
)

// TradeInput 保留原始股數和單價，避免取整前先轉成浮點數。
type TradeInput struct {
	Shares, Price      *apd.Decimal
	Market, Type, Date string
	DayTrade           bool
}

type CostSettings struct {
	FeeRate, FeeDiscount                                 *apd.Decimal
	FeeMinLot, FeeMinOdd                                 int64
	SellTaxRateStock, SellTaxRateETF, SellTaxRateWarrant *apd.Decimal
	SellTaxMin                                           int64
}

type TradeCosts struct{ Fee, Tax int64 }

// 對應 lib/twStockTaxRules.ts。當沖採固定稅率，不受自訂一般稅率影響。
func (s CostSettings) sellTaxRate(t TradeInput) *apd.Decimal {
	switch t.Type {
	case "etf":
		return s.SellTaxRateETF
	case "warrant":
		return s.SellTaxRateWarrant
	case "", "stock":
		if t.DayTrade && t.Date >= "2017-04-28" && t.Date <= "2027-12-31" {
			if _, err := time.Parse(time.DateOnly, t.Date); err == nil {
				return apd.New(15, -4)
			}
		}
	}
	return s.SellTaxRateStock
}

// CalcTradeCosts 對應 stockHelpers 的交易手續費和賣出交易稅。
// 買進時只取 Fee。當沖資格和庫存檢查由交易流程負責。
func CalcTradeCosts(t TradeInput, s CostSettings) (TradeCosts, error) {
	if strings.ToUpper(jsin.Trim(t.Market)) == "US" {
		return TradeCosts{}, nil
	}
	if t.Shares == nil || t.Price == nil || t.Shares.Form != apd.Finite || t.Price.Form != apd.Finite {
		return TradeCosts{}, errors.New("股數與單價必須是有限數值")
	}
	var c calc
	amount := c.mul(t.Shares, t.Price)
	if c.err != nil || amount.Sign() <= 0 {
		return TradeCosts{}, c.err
	}
	rate := s.sellTaxRate(t)
	for _, r := range []*apd.Decimal{s.FeeRate, s.FeeDiscount, rate} {
		if r == nil || r.Form != apd.Finite {
			return TradeCosts{}, errors.New("手續費率、折扣及交易稅率必須是有限數值")
		}
	}
	discounted := c.mul(c.mul(amount, s.FeeRate), s.FeeDiscount)
	taxAmount := c.mul(amount, rate)
	if c.err != nil {
		return TradeCosts{}, c.err
	}
	fee, err := money.FloorInt64(discounted)
	if err != nil {
		return TradeCosts{}, err
	}
	tax, err := money.FloorInt64(taxAmount)
	if err != nil {
		return TradeCosts{}, err
	}
	minimum := s.FeeMinLot
	if t.Shares.Cmp(apd.New(1000, 0)) < 0 {
		minimum = s.FeeMinOdd
	}
	return TradeCosts{Fee: max(minimum, fee), Tax: max(s.SellTaxMin, tax)}, nil
}
