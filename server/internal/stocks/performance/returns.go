package performance

import (
	"math"
	"strconv"
	"time"

	"github.com/cockroachdb/apd/v3"
)

type TimeWeighted struct {
	Status     string   `json:"status"`
	TWR        *string  `json:"twr"`
	SubPeriods int      `json:"subPeriods"`
	Skipped    []string `json:"skippedPeriods"`
	Missing    []string `json:"missingDates"`
}

func (c *calc) timeWeighted(points []string, values map[string]*apd.Decimal, b cashBook) TimeWeighted {
	result := TimeWeighted{Status: "unavailable"}
	for _, date := range points {
		if values[date] == nil {
			result.Missing = append(result.Missing, date)
		}
	}
	if len(result.Missing) > 0 {
		result.Status = "incomplete"
		return result
	}
	one := apd.New(1, 0)
	growth := one
	for i, date := range points[1:] {
		prev := values[points[i]]
		current := values[date]
		contribution := new(apd.Decimal)
		if f := b.days[date]; f != nil {
			current = c.add(current, f.out)
			contribution = f.in
		}
		// 期末估值已含當日交易，先還原提款，再扣除投入。期初為零時以投入為分母。
		delta := c.sub(current, contribution)
		switch {
		case prev.Sign() > 0:
			growth = c.mul(growth, c.div(delta, prev))
		case contribution.Sign() > 0:
			growth = c.mul(growth, c.div(current, contribution))
		default:
			if !delta.IsZero() {
				result.Skipped = append(result.Skipped, date)
			}
			continue
		}
		result.SubPeriods++
	}
	if result.SubPeriods > 0 {
		rate := c.fixed(c.sub(growth, one), 8)
		result.Status = "ok"
		result.TWR = &rate
	}
	return result
}

type Annualized struct {
	Status     string `json:"status"`
	Reason     string `json:"reason,omitempty"`
	Rate       string `json:"rate,omitempty"`
	RootCount  *int   `json:"rootCount,omitzero"`
	Iterations *int   `json:"iterations,omitzero"`
}

type payment struct{ years, amount float64 }

func (c *calc) annualized(start, end string, values map[string]*apd.Decimal, b cashBook) Annualized {
	if values[start] == nil || values[end] == nil {
		return Annualized{Status: "unavailable", Reason: "missing-valuation"}
	}
	var payments []payment
	var first int64
	add := func(date string, d *apd.Decimal, sign float64) {
		amount, err := d.Float64()
		if err != nil || amount == 0 || math.IsInf(amount, 0) || math.IsNaN(amount) {
			return
		}
		day, _ := time.Parse(time.DateOnly, date)
		if len(payments) == 0 {
			first = day.Unix()
		}
		payments = append(payments, payment{float64(day.Unix()-first) / (86400 * 365), amount * sign})
	}
	add(start, values[start], -1)
	for _, date := range b.dates {
		f := b.days[date]
		add(date, c.sub(f.in, f.out), -1)
	}
	add(end, values[end], 1)
	return c.xirr(payments)
}

func (c *calc) xirr(payments []payment) Annualized {
	var positive, negative bool
	for _, p := range payments {
		positive = positive || p.amount > 0
		negative = negative || p.amount < 0
	}
	if !positive || !negative {
		return Annualized{Status: "unavailable", Reason: "insufficient-flows"}
	}
	if payments[len(payments)-1].years == 0 {
		return Annualized{Status: "unavailable", Reason: "zero-period"}
	}
	// 對應 Node 的 Actual/365 與 Math.pow，只有求根使用浮點數。
	npv := func(x float64) float64 {
		base := 1 + math.Expm1(x)
		total := 0.0
		for _, p := range payments {
			total += p.amount / math.Pow(base, p.years)
		}
		return total
	}
	success := func(x float64, n int) Annualized {
		d := dec(Number(strconv.FormatFloat(math.Expm1(x), 'g', -1, 64)))
		return Annualized{Status: "ok", Rate: c.fixed(d, 8), Iterations: &n}
	}
	unavailable := Annualized{Status: "unavailable", Reason: "non-convergence"}
	// 在 log(1+r) 空間取 401 點，若有多個根就不選其中任何一個。
	lo, hi := math.Log1p(-0.99), math.Log1p(100)
	step := (hi - lo) / 400
	var left, right, prevX, prevV float64
	roots, finite := 0, 0
	for i := 0; i <= 400; i++ {
		x := lo + float64(step*float64(i))
		v := npv(x)
		if math.IsNaN(v) || math.IsInf(v, 0) {
			prevV = 0
			continue
		}
		finite++
		if v == 0 {
			roots++
			left, right = x, x
		} else if prevV != 0 && math.Signbit(prevV) != math.Signbit(v) {
			roots++
			left, right = prevX, x
		}
		prevX, prevV = x, v
	}
	if finite == 0 {
		return unavailable
	}
	if roots != 1 {
		reason := "no-root"
		if roots > 1 {
			reason = "multiple-roots"
		}
		return Annualized{Status: "unavailable", Reason: reason, RootCount: &roots}
	}
	if left == right {
		return success(left, 0)
	}
	leftValue := npv(left)
	for i := 1; i <= 200; i++ {
		mid := (left + right) / 2
		value := npv(mid)
		if math.IsNaN(value) || math.IsInf(value, 0) {
			return unavailable
		}
		if value == 0 || math.Abs(math.Expm1(right)-math.Expm1(left)) < 1e-10 {
			return success(mid, i)
		}
		if math.Signbit(value) == math.Signbit(leftValue) {
			left, leftValue = mid, value
		} else {
			right = mid
		}
	}
	return unavailable
}
