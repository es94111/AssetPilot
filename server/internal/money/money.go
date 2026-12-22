// Package money 集中所有金額與捨入規則。其他套件不得自行四捨五入。
package money

import (
	"math"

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
	out := new(apd.Decimal)
	c := newContext(100, apd.RoundHalfUp)
	_, err := c.Quantize(out, d, -places)
	return out, err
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

// Round2 對應程式裡常見的 Math.round(x * 100) / 100。
// float64(...) 不能省略：Go 在 arm64 會把相鄰的乘法與減法合併成一次運算，
// 中間結果少捨入一次，算出來會和 Node、也和 amd64 不同。
func Round2(x float64) float64 { return JSRound(float64(x*100)) / 100 }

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
