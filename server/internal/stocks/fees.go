package stocks

import (
	"errors"
	"strings"
	"time"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/money"
)

// TradeInput 保留原始股數和單價，避免取整前先轉成浮點數。
type TradeInput struct {
	Shares, Price      *apd.Decimal
	Market, Type, Date string
	Symbol             string // 只用來分辨債券 ETF，可以留空
	DayTrade           bool
}

type CostSettings struct {
	FeeRate, FeeDiscount                                 *apd.Decimal
	FeeMinLot, FeeMinOdd                                 int64
	SellTaxRateStock, SellTaxRateETF, SellTaxRateWarrant *apd.Decimal
	SellTaxMin                                           int64
}

type TradeCosts struct{ Fee, Tax int64 }

// dayTradeTaxEffective 對應 isDayTradeTaxEffective，日期要真實存在，而且在優惠期間內。
func dayTradeTaxEffective(date string) bool { return within(date, "2017-04-28", "2027-12-31") }

func within(date, from, until string) bool {
	_, err := time.Parse(time.DateOnly, date)
	return err == nil && date >= from && date <= until
}

// 債券 ETF 停徵證券交易稅的期間：證券交易稅條例第 2 條之 1 第 2 項。
//
// 現行條文是民國 106 年 1 月 1 日至 115 年 12 月 31 日（2026-12-31）。立法院在 2026-12-22 三讀，
// 延長 10 年到民國 125 年 12 月 31 日（2036-12-31），寫這段時還在等總統公布。
// 來源：https://www.cna.com.tw/news/afe/202612220034.aspx、https://udn.com/news/story/7243/9954673
// 和 lib/twStockTaxRules.ts 的常數要一起改。
const (
	bondETFExemptFrom  = "2017-01-01"
	bondETFExemptUntil = "2036-12-31"
)

// bondETFExempt 對應 isBondEtfTaxExempt。債券 ETF 的代號結尾是 B，例如 00679B。
// 槓桿型與反向型不適用停徵，代號結尾是 L 與 R，不會被算進來。
func (t TradeInput) bondETFExempt() bool {
	return t.Type == "etf" && strings.HasSuffix(t.Symbol, "B") && within(t.Date, bondETFExemptFrom, bondETFExemptUntil)
}

// 對應 lib/twStockTaxRules.ts。當沖採固定稅率，不受自訂一般稅率影響。
func (s CostSettings) sellTaxRate(t TradeInput) *apd.Decimal {
	switch t.Type {
	case "etf":
		return s.SellTaxRateETF
	case "warrant":
		return s.SellTaxRateWarrant
	case "", "stock":
		if t.DayTrade && dayTradeTaxEffective(t.Date) {
			return apd.New(15, -4)
		}
	}
	return s.SellTaxRateStock
}

// charge 是 amount 乘上各費率後無條件捨去，再套用最低金額。美股與不大於 0 的金額是 0。
func charge(amount *apd.Decimal, market string, minimum int64, rates ...*apd.Decimal) (*apd.Decimal, error) {
	if NormalizeMarket(market) == US || amount.Sign() <= 0 {
		return new(apd.Decimal), nil
	}
	var c calc
	for _, r := range rates {
		if r == nil || r.Form != apd.Finite {
			return nil, errors.New("手續費率、折扣及交易稅率必須是有限數值")
		}
		amount = c.mul(amount, r)
	}
	whole := new(apd.Decimal)
	if c.err == nil {
		_, c.err = money.Default.Floor(whole, amount)
	}
	if low := apd.New(minimum, 0); whole.Cmp(low) < 0 {
		return low, c.err
	}
	return whole, c.err
}

func (s CostSettings) fee(amount, shares *apd.Decimal, market string) (*apd.Decimal, error) {
	minimum := s.FeeMinLot
	if shares.Cmp(apd.New(1000, 0)) < 0 {
		minimum = s.FeeMinOdd
	}
	return charge(amount, market, minimum, s.FeeRate, s.FeeDiscount)
}

func (s CostSettings) tax(amount *apd.Decimal, t TradeInput) (*apd.Decimal, error) {
	if t.bondETFExempt() {
		return new(apd.Decimal), nil // 停徵時也沒有最低稅額
	}
	return charge(amount, t.Market, s.SellTaxMin, s.sellTaxRate(t))
}

// CalcTradeCosts 對應 stockHelpers 的交易手續費和賣出交易稅。
// 買進時只取 Fee。當沖資格和庫存檢查由交易流程負責。
func CalcTradeCosts(t TradeInput, s CostSettings) (TradeCosts, error) {
	if NormalizeMarket(t.Market) == US {
		return TradeCosts{}, nil
	}
	if t.Shares == nil || t.Price == nil || t.Shares.Form != apd.Finite || t.Price.Form != apd.Finite {
		return TradeCosts{}, errors.New("股數與單價必須是有限數值")
	}
	var c calc
	amount := c.mul(t.Shares, t.Price)
	if c.err != nil {
		return TradeCosts{}, c.err
	}
	fee, err := s.fee(amount, t.Shares, t.Market)
	if err != nil {
		return TradeCosts{}, err
	}
	tax, err := s.tax(amount, t)
	if err != nil {
		return TradeCosts{}, err
	}
	var costs TradeCosts
	if costs.Fee, err = fee.Int64(); err != nil {
		return TradeCosts{}, err
	}
	if costs.Tax, err = tax.Int64(); err != nil {
		return TradeCosts{}, err
	}
	return costs, nil
}
