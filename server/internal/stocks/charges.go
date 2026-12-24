package stocks

import (
	"cmp"
	"errors"
	"math"
	"strconv"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
)

func (s Settings) costs() CostSettings {
	return CostSettings{
		FeeRate: decimal(s.FeeRate), FeeDiscount: decimal(s.FeeDiscount),
		FeeMinLot: int64(s.FeeMinLot), FeeMinOdd: int64(s.FeeMinOdd),
		SellTaxRateStock: decimal(s.SellTaxRateStock), SellTaxRateETF: decimal(s.SellTaxRateETF),
		SellTaxRateWarrant: decimal(s.SellTaxRateWarrant), SellTaxMin: int64(s.SellTaxMin),
	}
}

// decimal 對應 new Decimal(x || 0)，採用最短的十進位寫法。
//
// 資料庫的 NaN 與無限大經過 Node 的 JSON 會變成 null，所以也當成 0。
func decimal(x float64) *apd.Decimal {
	d := new(apd.Decimal)
	if math.IsNaN(x) || math.IsInf(x, 0) {
		return d
	}
	_, _ = d.SetFloat64(x) // 有限的浮點數一定能轉換
	return d
}

// number 對應 decimal.js 的 toNumber()，超過浮點數上限時是無限大。
func number(d *apd.Decimal) float64 {
	f, err := d.Float64()
	if err != nil && !errors.Is(err, strconv.ErrRange) {
		return math.NaN()
	}
	return f
}

// inputDecimal 對應 new Decimal(x || 0)，x 是請求內容的原始值。Node 會拒絕前後有空白的文字。
func inputDecimal(v any) (*apd.Decimal, error) {
	if !jsin.Truthy(v) {
		return new(apd.Decimal), nil
	}
	switch x := v.(type) {
	case float64:
		return decimal(x), nil
	case string:
		d, err := money.ParseDecimal(x)
		if err == nil && d.Form != apd.Finite {
			err = errors.New("股數與單價必須是有限數值")
		}
		return d, err
	}
	return nil, errors.New("[DecimalError] Invalid argument: " + jsin.String(v))
}

// CalcFee 對應 calcStockFee。amount 是成交金額，shares 只用來判斷整股或零股。美股是 0。
func CalcFee(amount, shares float64, s Settings, market string) float64 {
	fee, err := s.costs().fee(decimal(amount), decimal(shares), market)
	if err != nil {
		return 0 // 有限的浮點數不會發生
	}
	return number(fee)
}

// CalcTax 對應 calcStockTax，也就是賣出的證券交易稅。date 與 symbol 用來判斷當沖優惠和債券 ETF 停徵。
func CalcTax(amount float64, stockType string, s Settings, market string, dayTrade bool, date, symbol string) float64 {
	tax, err := s.costs().tax(decimal(amount), TradeInput{Market: market, Type: stockType, Date: date, DayTrade: dayTrade, Symbol: symbol})
	if err != nil {
		return 0
	}
	return number(tax)
}

// CalcFeeForTrade 對應 calcStockFeeForTrade。shares 與 price 傳入請求內容的原始值（數字或文字），
// 才不會因為先轉成浮點數而跨越取整的門檻。decimal.js 看不懂的文字會回傳錯誤，Node 當成 500。
func CalcFeeForTrade(shares, price any, s Settings, market string) (float64, error) {
	quantity, amount, err := tradeAmount(shares, price)
	if err != nil {
		return 0, err
	}
	fee, err := s.costs().fee(amount, quantity, market)
	if err != nil {
		return 0, err
	}
	return number(fee), nil
}

// CalcTaxForTrade 對應 calcStockTaxForTrade，參數規則同 CalcFeeForTrade。
func CalcTaxForTrade(shares, price any, stockType string, s Settings, market string, dayTrade bool, date, symbol string) (float64, error) {
	_, amount, err := tradeAmount(shares, price)
	if err != nil {
		return 0, err
	}
	tax, err := s.costs().tax(amount, TradeInput{Market: market, Type: stockType, Date: date, DayTrade: dayTrade, Symbol: symbol})
	if err != nil {
		return 0, err
	}
	return number(tax), nil
}

func tradeAmount(shares, price any) (quantity, amount *apd.Decimal, err error) {
	if quantity, err = inputDecimal(shares); err != nil {
		return nil, nil, err
	}
	unit, err := inputDecimal(price)
	if err != nil {
		return nil, nil, err
	}
	var c calc
	return quantity, c.mul(quantity, unit), c.err
}

// CanMarkDayTrade 對應 canMarkDayTrade：只有優惠期間內的台股一般股票可以標記現股當沖。
func CanMarkDayTrade(stockType, market, date string) bool {
	return NormalizeMarket(market) == TW && cmp.Or(stockType, "stock") == "stock" && dayTradeTaxEffective(date)
}
