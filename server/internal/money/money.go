// Package money 集中所有金額與捨入規則。其他套件不得自行四捨五入。
package money

import (
	"errors"
	"fmt"
	"math"
	"math/big"
	"strconv"

	"github.com/cockroachdb/apd/v3"
)

func newContext(precision uint32, r apd.Rounder) *apd.Context {
	c := apd.BaseContext.WithPrecision(precision)
	c.Rounding = r
	return c
}

var (
	Default     = newContext(20, apd.RoundHalfUp)   // decimal.js 預設值
	Invoice     = newContext(48, apd.RoundHalfUp)   // lib/invoiceCore.ts
	Performance = newContext(34, apd.RoundHalfEven) // lib/portfolioPerformance.ts
)

// RoundPlaces 對應 toDecimalPlaces(places, ROUND_HALF_UP)。
func RoundPlaces(d *apd.Decimal, places int32) (*apd.Decimal, error) {
	return round(d, places, apd.RoundHalfUp)
}

// RoundHalfCeil 對應 lib/moneyDecimal.ts 的 roundHalfCeil：剛好一半時往正的方向，和 Math.round 相同，
// 但不會因為先轉成浮點數而少 1 分。
func RoundHalfCeil(d *apd.Decimal, places int32) (*apd.Decimal, error) {
	if d.Negative {
		return round(d, places, apd.RoundHalfDown)
	}
	return round(d, places, apd.RoundHalfUp)
}

func round(d *apd.Decimal, places int32, mode apd.Rounder) (*apd.Decimal, error) {
	out := new(apd.Decimal)
	c := newContext(100, mode)
	if _, err := c.Quantize(out, d, -places); err != nil {
		if d.Form == apd.Finite && d.Exponent >= -places {
			return out.Set(d), nil // 數字太大，補不滿小數位，但本來就不需要捨入
		}
		return nil, err
	}
	return out, nil
}

// ProportionalHalfUp 將 total × part ÷ sum 四捨五入到整數。與 Node 的 BigInt
// 一樣，中間的乘積和欠款總和可超過 int64，且不先捨入成有限位數的小數。
func ProportionalHalfUp(total, part int64, sum *big.Int) (int64, error) {
	if total < 0 || part < 0 || sum == nil || sum.Sign() <= 0 || sum.Cmp(big.NewInt(part)) < 0 {
		return 0, errors.New("invalid allocation ratio")
	}
	var product, quotient, remainder big.Int
	product.Mul(big.NewInt(total), big.NewInt(part))
	quotient.QuoRem(&product, sum, &remainder)
	if remainder.Lsh(&remainder, 1).Cmp(sum) >= 0 {
		quotient.Add(&quotient, big.NewInt(1))
	}
	// 0 <= part <= sum，結果不會超過 total。
	return quotient.Int64(), nil
}

// FloorInt64 對應 decimal.js 的 floor()。超過整數範圍時回傳錯誤。
func FloorInt64(d *apd.Decimal) (int64, error) {
	var whole apd.Decimal
	if _, err := Default.Floor(&whole, d); err != nil {
		return 0, err
	}
	return whole.Int64()
}

// CeilInt64 對應 decimal.js 的 ceil()。預估達標的剩餘天數不足一天時算一天。
func CeilInt64(d *apd.Decimal) (int64, error) {
	var whole apd.Decimal
	if _, err := Default.Ceil(&whole, d); err != nil {
		return 0, err
	}
	return whole.Int64()
}

// JSRound 對應 Math.round：剛好一半時往正無限大進位（-2.5 變 -2）。
// Go 的 math.Round 會得到 -3，不能直接用。
func JSRound(x float64) float64 {
	f := math.Floor(x)
	if x-f >= 0.5 {
		return f + 1
	}
	return f
}

// Fixed2 對應有限非負金額的 Number.toFixed(2)。從二進位實值取最近值，
// 剛好一半時向上。因此 0.125 得到 0.13，1.005 得到 1.00。
func Fixed2(x float64) string {
	if x >= 1e21 {
		return strconv.FormatFloat(x, 'e', -1, 64)
	}
	return new(big.Rat).SetFloat64(x).FloatString(2)
}

// Round2 對應程式裡常見的 Math.round(x * 100) / 100。
// float64(...) 不能省略：Go 在 arm64 會把相鄰的乘法與減法合併成一次運算，
// 中間結果少捨入一次，算出來會和 Node、也和 amd64 不同。
func Round2(x float64) float64 { return JSRound(float64(x*100)) / 100 }

// TWD 把原幣金額換成台幣，四捨五入到整數，和 ToTWD 相同。
func TWD(original float64, rate string) (float64, error) {
	amount, err := new(apd.Decimal).SetFloat64(original)
	if err != nil {
		return 0, err
	}
	parsed, err := ParseDecimal(rate)
	if err != nil {
		return 0, err
	}
	total, err := ToTWD(amount, parsed, new(apd.Decimal))
	if err != nil {
		return 0, err
	}
	return total.Float64()
}

// Product 是原幣金額乘上匯率，不取整。只用在要能換回原幣的地方，見 recurring.stored。
func Product(original float64, rate string) (float64, error) {
	amount, err := new(apd.Decimal).SetFloat64(original)
	if err != nil {
		return 0, err
	}
	parsed, err := ParseDecimal(rate)
	if err != nil {
		return 0, err
	}
	if _, err := Default.Mul(amount, amount, parsed); err != nil {
		return 0, err
	}
	return amount.Float64()
}

// FromTWD 用這筆交易自己的匯率，把台幣金額換回原幣，四捨五入到小數第 2 位。
func FromTWD(twd float64, rate string) (float64, error) {
	divisor, err := ParseDecimal(rate)
	if err != nil {
		return 0, err
	}
	amount, err := new(apd.Decimal).SetFloat64(twd)
	if err != nil {
		return 0, err
	}
	if _, err := Default.Quo(amount, amount, divisor); err != nil {
		return 0, fmt.Errorf("匯率 %s 無法換算: %w", rate, err)
	}
	if amount, err = RoundPlaces(amount, 2); err != nil {
		return 0, err
	}
	return amount.Float64()
}

// ToTWD 對應 computeTwdAmount：原幣 × 匯率 ＋ 手續費，四捨五入到整數。
func ToTWD(amount, rate, fee *apd.Decimal) (*apd.Decimal, error) {
	// Node 在缺少匯率時使用 1，明確給定的 0 仍是 0。
	if rate == nil {
		rate = apd.New(1, 0)
	}
	var product, sum apd.Decimal
	if _, err := Default.Mul(&product, amount, rate); err != nil {
		return nil, err
	}
	if _, err := Default.Add(&sum, &product, fee); err != nil {
		return nil, err
	}
	return RoundPlaces(&sum, 0)
}
