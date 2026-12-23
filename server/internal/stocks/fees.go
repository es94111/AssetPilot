package stocks

import (
	"errors"
	"regexp"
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

// 債券 ETF 停徵證券交易稅：證券交易稅條例第 2 條之 1。
//
// 依代號第六碼分辨（證交所與櫃買中心的取號規則）：
//
//	B  被動式債券 ETF，例如 00679B。
//	C  被動式債券 ETF 加掛的外幣受益憑證，例如 00687C 是 00687B 的美元版，是同一檔基金。
//	D  主動式債券 ETF，例如 00980D。
//	https://www.twse.com.tw/zh/products/securities/etf/products/bfIncome.html（B、C）
//	https://www.twse.com.tw/zh/products/securities/etf/products/active-list.html（A、D）
//	https://www.tpex.org.tw/zh-tw/product/etf/product/serial_active_etf.html（A、D）
//
// 槓桿型 L、反向型 R 不適用停徵。平衡型 T、股票型的外幣加掛 K 不是債券 ETF。
//
// 期間：現行條文到民國 115 年 12 月 31 日（2026-12-31），只有被動式。立法院 2026-12-22 三讀，
// 延長到 2036-12-31，並從 2027-01-01 起納入主動式，在那之前主動式照 ETF 稅率課徵。
//
//	https://www.cna.com.tw/news/afe/202612220034.aspx、https://udn.com/news/story/7243/9954673
//
// 2026-12-24 查詢時總統還沒有公布，公布後要再確認日期與適用範圍。
//
// 和 lib/twStockTaxRules.ts 的常數要一起改。
const (
	bondETFExemptFrom       = "2017-01-01"
	activeBondETFExemptFrom = "2027-01-01"
	bondETFExemptUntil      = "2036-12-31"
)

var bondETF = regexp.MustCompile(`^00[0-9]{2,4}[BCD]$`)

// bondETFExempt 對應 isBondEtfTaxExempt。只看 ETF 類型，因為其他證券的代號也會用 B、C 結尾，
// 例如特別股 2881C 與牛熊證。
func (t TradeInput) bondETFExempt() bool {
	if t.Type != "etf" || !bondETF.MatchString(t.Symbol) {
		return false
	}
	from := bondETFExemptFrom
	if strings.HasSuffix(t.Symbol, "D") {
		from = activeBondETFExemptFrom
	}
	return within(t.Date, from, bondETFExemptUntil)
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
