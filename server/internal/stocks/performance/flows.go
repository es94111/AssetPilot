package performance

import (
	"cmp"
	"slices"

	"github.com/cockroachdb/apd/v3"
)

type flow struct {
	date, kind   string
	stockID      string
	contribution bool
	amount       *apd.Decimal
}
type dayFlow struct {
	in, out *apd.Decimal
}
type cashBook struct {
	days                     map[string]*dayFlow
	dates                    []string
	in, out, fees, dividends *apd.Decimal
}

func (c *calc) cashFlows(in Input) cashBook {
	zero := new(apd.Decimal)
	b := cashBook{days: make(map[string]*dayFlow), in: zero, out: zero, fees: zero, dividends: zero}
	for _, t := range in.Transactions {
		if t.Synthetic || t.Date < in.From || t.Date > in.To {
			continue
		}
		b.fees = c.add(c.add(b.fees, dec(t.Fee)), dec(t.Tax))
	}
	for _, d := range in.Dividends {
		if cash := dec(d.Cash); d.Date >= in.From && d.Date <= in.To && cash.Sign() > 0 {
			b.dividends = c.add(b.dividends, cash)
		}
	}
	for _, f := range c.flows(in) {
		day := b.days[f.date]
		if day == nil {
			day = &dayFlow{zero, zero}
			b.days[f.date] = day
			b.dates = append(b.dates, f.date)
		}
		if f.contribution {
			day.in = c.add(day.in, f.amount)
		} else {
			day.out = c.add(day.out, f.amount)
		}
	}
	for _, date := range b.dates {
		day := b.days[date]
		b.in = c.add(b.in, day.in)
		b.out = c.add(b.out, day.out)
	}
	return b
}

// flows 對應 buildExternalFlows：期間內每一筆進出投資組合的現金，依日期與種類排序。
func (c *calc) flows(in Input) []flow {
	var flows []flow
	for _, t := range in.Transactions {
		if t.Synthetic || t.Date < in.From || t.Date > in.To {
			continue
		}
		fee, tax := dec(t.Fee), dec(t.Tax)
		gross := c.mul(dec(t.Shares), dec(t.Price))
		if t.Type == "buy" {
			amount := c.add(gross, fee)
			if !amount.IsZero() {
				flows = append(flows, flow{t.Date, "buy", t.StockID, true, amount})
			}
		} else {
			// 賣出淨額為負時，差額是投資人另外投入的費稅。
			net := c.sub(c.sub(gross, fee), tax)
			if !net.IsZero() {
				flows = append(flows, flow{t.Date, "sell", t.StockID, net.Sign() < 0, new(apd.Decimal).Abs(net)})
			}
		}
	}
	for _, d := range in.Dividends {
		if d.Date < in.From || d.Date > in.To {
			continue
		}
		cash := dec(d.Cash)
		if cash.Sign() <= 0 {
			continue
		}
		kind := "dividend"
		if d.Reinvest {
			// 再投入交易增加持股，只有剩餘現金離開組合。
			cash = c.sub(cash, c.mul(dec(d.Shares), dec(d.Price)))
			kind = "drip-residual"
		}
		if cash.Sign() > 0 {
			flows = append(flows, flow{d.Date, kind, d.StockID, false, cash})
		}
	}
	slices.SortStableFunc(flows, func(a, b flow) int { return cmp.Or(cmp.Compare(a.date, b.date), cmp.Compare(a.kind, b.kind)) })
	return flows
}

type Summary struct {
	StartValue       *string `json:"startValue"`
	EndValue         *string `json:"endValue"`
	Contributions    string  `json:"contributions"`
	Withdrawals      string  `json:"withdrawals"`
	NetFlow          string  `json:"netFlow"`
	TotalGain        *string `json:"totalGain"`
	Realized         string  `json:"realizedPl"`
	UnrealizedChange *string `json:"unrealizedChange"`
	Dividends        string  `json:"dividends"`
	FeesAndTaxes     string  `json:"feesAndTaxes"`
}

func (c *calc) summary(start, end, realized *apd.Decimal, b cashBook) Summary {
	net := c.sub(b.in, b.out)
	var gain, unrealized *apd.Decimal
	if start != nil && end != nil {
		gain = c.sub(c.sub(end, start), net)
		unrealized = c.sub(c.sub(gain, realized), b.dividends)
	}
	return Summary{
		StartValue: c.amount(start), EndValue: c.amount(end),
		Contributions: c.fixed(b.in, 2), Withdrawals: c.fixed(b.out, 2), NetFlow: c.fixed(net, 2),
		TotalGain: c.amount(gain), Realized: c.fixed(realized, 2), UnrealizedChange: c.amount(unrealized),
		Dividends: c.fixed(b.dividends, 2), FeesAndTaxes: c.fixed(b.fees, 2),
	}
}

type FXInput struct {
	BaseCurrency    string  `json:"baseCurrency"`
	BaseRate        Number  `json:"baseRateToTwd"`
	NativeRate      Number  `json:"nativeRateToTwd"`
	BaseSource      *string `json:"baseSource"`
	BaseFetchedAt   *string `json:"baseFetchedAt"`
	NativeSource    *string `json:"nativeSource"`
	NativeFetchedAt *string `json:"nativeFetchedAt"`
}

type FXView struct {
	Status          string   `json:"status"`
	BaseCurrency    string   `json:"baseCurrency"`
	NativeCurrency  string   `json:"nativeCurrency"`
	Rate            *string  `json:"rate"`
	BaseSource      *string  `json:"baseSource"`
	BaseFetchedAt   *string  `json:"baseFetchedAt"`
	NativeSource    *string  `json:"nativeSource"`
	NativeFetchedAt *string  `json:"nativeFetchedAt"`
	Summary         *Summary `json:"summary"`
}

func (c *calc) convert(s Summary, native string, fx *FXInput) *FXView {
	if fx == nil {
		return nil
	}
	v := &FXView{BaseCurrency: fx.BaseCurrency, NativeCurrency: native, BaseSource: fx.BaseSource, BaseFetchedAt: fx.BaseFetchedAt,
		NativeSource: fx.NativeSource, NativeFetchedAt: fx.NativeFetchedAt}
	rate := apd.New(1, 0)
	baseRate, nativeRate := dec(fx.BaseRate), dec(fx.NativeRate)
	switch {
	case native == fx.BaseCurrency:
		v.Status = "identity"
	case baseRate.Sign() <= 0 || nativeRate.Sign() <= 0:
		v.Status = "unavailable"
		return v
	default:
		v.Status = "ok"
		rate = c.div(nativeRate, baseRate)
	}
	v.Rate = decimalText(rate)
	// Node 在原幣摘要捨入後才換匯。只改副本，缺少估值的欄位保留 null。
	convert := func(s string) string { return c.fixed(c.mul(dec(Number(s)), rate), 2) }
	for _, f := range []*string{&s.Contributions, &s.Withdrawals, &s.NetFlow, &s.Realized, &s.Dividends, &s.FeesAndTaxes} {
		*f = convert(*f)
	}
	for _, f := range []**string{&s.StartValue, &s.EndValue, &s.TotalGain, &s.UnrealizedChange} {
		if *f != nil {
			converted := convert(**f)
			*f = &converted
		}
	}
	v.Summary = &s
	return v
}
