// Package stocks 是投資計算；fifo.go 對應 lib/moneyDecimal.ts 的 calcFifoLots。
package stocks

import (
	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/money"
)

type Trade struct {
	Sell                    bool
	Shares, Price, Fee, Tax *apd.Decimal
}

type lot struct{ shares, price, fee *apd.Decimal }

type SellEntry struct{ TotalCost, CostPerShare, ReturnRate *apd.Decimal }

type FIFO struct {
	TotalShares, TotalCost, RealizedPL *apd.Decimal
	Sells                              []SellEntry
}

// calc 把錯誤累積起來，讓公式讀起來像原本的 TypeScript。
type calc struct{ err error }

func (c *calc) do(f func(d, x, y *apd.Decimal) (apd.Condition, error), x, y *apd.Decimal) *apd.Decimal {
	d := new(apd.Decimal)
	if c.err == nil {
		_, c.err = f(d, x, y)
	}
	return d
}
func (c *calc) add(x, y *apd.Decimal) *apd.Decimal { return c.do(money.Default.Add, x, y) }
func (c *calc) sub(x, y *apd.Decimal) *apd.Decimal { return c.do(money.Default.Sub, x, y) }
func (c *calc) mul(x, y *apd.Decimal) *apd.Decimal { return c.do(money.Default.Mul, x, y) }
func (c *calc) div(x, y *apd.Decimal) *apd.Decimal { return c.do(money.Default.Quo, x, y) }

func CalcFIFO(trades []Trade) (FIFO, error) {
	var c calc
	zero, hundred := apd.New(0, 0), apd.New(100, 0)
	r := FIFO{TotalShares: zero, TotalCost: zero, RealizedPL: zero}
	var lots []*lot
	for _, t := range trades {
		if !t.Sell {
			lots = append(lots, &lot{t.Shares, t.Price, t.Fee})
			r.TotalShares = c.add(r.TotalShares, t.Shares)
			continue
		}
		revenue := c.sub(c.sub(c.mul(t.Shares, t.Price), t.Fee), t.Tax)
		cost, remaining := zero, t.Shares
		for remaining.Sign() > 0 && len(lots) > 0 {
			l := lots[0]
			used := remaining
			if l.shares.Cmp(used) < 0 {
				used = l.shares
			}
			fee := zero
			if l.shares.Sign() > 0 {
				fee = c.div(c.mul(l.fee, used), l.shares)
			}
			cost = c.add(c.add(cost, c.mul(used, l.price)), fee)
			l.fee, l.shares = c.sub(l.fee, fee), c.sub(l.shares, used)
			remaining = c.sub(remaining, used)
			if l.shares.Sign() <= 0 {
				lots = lots[1:]
			}
			if c.err != nil {
				return FIFO{}, c.err
			}
		}
		pl := c.sub(revenue, cost)
		r.RealizedPL = c.add(r.RealizedPL, pl)
		r.TotalShares = c.sub(r.TotalShares, t.Shares)
		e := SellEntry{TotalCost: cost, CostPerShare: zero, ReturnRate: zero}
		if t.Shares.Sign() > 0 {
			e.CostPerShare = c.div(cost, t.Shares)
		}
		if cost.Sign() > 0 {
			e.ReturnRate = c.mul(c.div(pl, cost), hundred)
		}
		r.Sells = append(r.Sells, e)
	}
	for _, l := range lots {
		r.TotalCost = c.add(c.add(r.TotalCost, c.mul(l.shares, l.price)), l.fee)
	}
	return r, c.err
}
