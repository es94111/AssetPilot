package reports

import (
	"errors"
	"slices"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/money"
)

// Decimal 對應 toReportDecimal。接受字串、float64 與 nil，看不懂、NaN 和無限大都是 0。
// 每次回傳新的值，呼叫端可以直接修改。
func Decimal(v any) *apd.Decimal {
	switch x := v.(type) {
	case float64:
		if d, err := new(apd.Decimal).SetFloat64(x); err == nil && d.Form == apd.Finite {
			return d
		}
	case string:
		if d, err := money.ParseDecimal(x); err == nil && d.Form == apd.Finite {
			return d
		}
	}
	return new(apd.Decimal)
}

// ConvertSummary 對應 convertReportSummaryToBase，把台幣彙總換成 base 幣別。
// rateToBase 是 1 單位基準幣別等於多少台幣，也就是 RateInfo.RateToBase。
//
// 每一組先各自捨入到最小單位，再把和總計的差額依捨入誤差由大到小分配，
// 所以分類、每日和每月加起來都等於總計。不會修改傳入的 s。
func ConvertSummary(s Summary, rateToBase, base string) (Summary, error) {
	if base == twd {
		return s, nil
	}
	c, err := newConverter(rateToBase, base, s.Total)
	if err != nil {
		return Summary{}, err
	}
	out := s
	if out.Total, err = number(c.total); err != nil {
		return Summary{}, err
	}
	if out.CatMap, err = convertBuckets(c, s.CatMap,
		func(v CategoryTotal) float64 { return v.Total },
		func(v CategoryTotal, total float64) CategoryTotal { return CategoryTotal{total, v.Color} }); err != nil {
		return Summary{}, err
	}
	same := func(v float64) float64 { return v }
	replace := func(_, total float64) float64 { return total }
	if out.DailyMap, err = convertBuckets(c, s.DailyMap, same, replace); err != nil {
		return Summary{}, err
	}
	if out.MonthlyMap, err = convertBuckets(c, s.MonthlyMap, same, replace); err != nil {
		return Summary{}, err
	}
	amounts := make([]float64, len(s.CategoryBreakdown))
	for i, node := range s.CategoryBreakdown {
		amounts[i] = node.Total
	}
	totals, err := c.reconcile(amounts)
	if err != nil {
		return Summary{}, err
	}
	out.CategoryBreakdown = slices.Clone(s.CategoryBreakdown)
	for i := range out.CategoryBreakdown {
		out.CategoryBreakdown[i].Total = totals[i]
	}
	return out, nil
}

func convertBuckets[V any](c *converter, in Buckets[V], amount func(V) float64, replace func(V, float64) V) (Buckets[V], error) {
	var out Buckets[V]
	var amounts []float64
	for _, v := range in.All() {
		amounts = append(amounts, amount(v))
	}
	totals, err := c.reconcile(amounts)
	if err != nil {
		return out, err
	}
	i := 0
	for name, v := range in.All() {
		out.Set(name, replace(v, totals[i]))
		i++
	}
	return out, nil
}

type converter struct {
	rate   *apd.Decimal
	places int32
	total  *apd.Decimal // 換算並捨入後的總計
}

func newConverter(rate, base string, total float64) (*converter, error) {
	c := &converter{rate: Decimal(rate), places: fractionDigits(base)}
	if c.rate.Sign() <= 0 {
		return nil, errors.New("rateToBase must be a positive number")
	}
	exact, err := c.convert(total)
	if err != nil {
		return nil, err
	}
	c.total, err = money.RoundPlaces(exact, c.places)
	return c, err
}

// fractionDigits 對應 reportFractionDigits。
func fractionDigits(currency string) int32 {
	places := int32(0)
	for unit := money.SmallestUnit(currency); unit >= 10; unit /= 10 {
		places++
	}
	return places
}

func (c *converter) convert(amount float64) (*apd.Decimal, error) {
	out := new(apd.Decimal)
	_, err := money.Default.Quo(out, Decimal(amount), c.rate)
	return out, err
}

// reconcile 對應 convertAndReconcileValues。
func (c *converter) reconcile(amounts []float64) ([]float64, error) {
	n := len(amounts)
	if n == 0 {
		return nil, nil
	}
	calc := apd.MakeErrDecimal(money.Default)
	rounded, roundingErrors := make([]*apd.Decimal, n), make([]apd.Decimal, n)
	var sum, residual apd.Decimal
	for i, amount := range amounts {
		exact, err := c.convert(amount)
		if err != nil {
			return nil, err
		}
		if rounded[i], err = money.RoundPlaces(exact, c.places); err != nil {
			return nil, err
		}
		calc.Sub(&roundingErrors[i], exact, rounded[i])
		calc.Add(&sum, &sum, rounded[i])
	}
	calc.Sub(&residual, c.total, &sum)
	calc.Quo(&residual, &residual, apd.New(1, -c.places))
	if err := calc.Err(); err != nil {
		return nil, err
	}
	whole, err := money.RoundPlaces(&residual, 0)
	if err != nil {
		return nil, err
	}
	units, err := whole.Int64()
	if err != nil {
		return nil, err
	}
	if err := spread(rounded, roundingErrors, units, c.places); err != nil {
		return nil, err
	}
	out := make([]float64, n)
	for i, d := range rounded {
		if out[i], err = number(d); err != nil {
			return nil, err
		}
	}
	return out, nil
}

// spread 把差額的最小單位逐一分給捨入誤差最大的組，分完一輪再從頭。
// Node 逐個單位跑迴圈，這裡直接算出每一組分到幾個，結果相同。
func spread(rounded []*apd.Decimal, roundingErrors []apd.Decimal, units int64, places int32) error {
	if units == 0 {
		return nil
	}
	order := make([]int, len(rounded))
	for i := range order {
		order[i] = i
	}
	slices.SortStableFunc(order, func(a, b int) int {
		if units > 0 {
			a, b = b, a
		}
		return roundingErrors[a].Cmp(&roundingErrors[b])
	})
	direction := int64(1)
	if units < 0 {
		direction = -1
	}
	n := int64(len(order))
	extra := units % n * direction
	calc := apd.MakeErrDecimal(money.Default)
	for position, i := range order {
		share := units / n
		if int64(position) < extra {
			share += direction
		}
		calc.Add(rounded[i], rounded[i], apd.New(share, -places))
	}
	return calc.Err()
}

// number 對應 toNumber()。負零輸出成 JSON 時要和 JavaScript 一樣是 0。
func number(d *apd.Decimal) (float64, error) {
	if d.IsZero() {
		return 0, nil
	}
	return d.Float64()
}
