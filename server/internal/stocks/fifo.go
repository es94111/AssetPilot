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

// Lot 保存尚未賣出的股數、原始單價與未分攤的買入手續費。
type Lot struct{ Shares, Price, Fee *apd.Decimal }

type SellEntry struct {
	// TradeIndex 是原始交易的位置，對應 Node 的 sellEntries[].tx。
	TradeIndex int

	SellRevenue, TotalCost, RealizedPL, CostPerShare, ReturnRate *apd.Decimal
}

type FIFO struct {
	Lots                               []Lot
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
	for i, t := range trades {
		if !t.Sell {
			r.Lots = append(r.Lots, Lot{
				Shares: new(apd.Decimal).Set(t.Shares),
				Price:  new(apd.Decimal).Set(t.Price),
				Fee:    new(apd.Decimal).Set(t.Fee),
			})
			r.TotalShares = c.add(r.TotalShares, t.Shares)
			continue
		}
		revenue := c.sub(c.sub(c.mul(t.Shares, t.Price), t.Fee), t.Tax)
		cost, remaining := zero, t.Shares
		for remaining.Sign() > 0 && len(r.Lots) > 0 {
			l := &r.Lots[0]
			used := remaining
			if l.Shares.Cmp(used) < 0 {
				used = l.Shares
			}
			fee := zero
			if l.Shares.Sign() > 0 {
				fee = c.div(c.mul(l.Fee, used), l.Shares)
			}
			cost = c.add(c.add(cost, c.mul(used, l.Price)), fee)
			l.Fee, l.Shares = c.sub(l.Fee, fee), c.sub(l.Shares, used)
			remaining = c.sub(remaining, used)
			if l.Shares.Sign() <= 0 {
				*l = Lot{} // 不在回傳切片的底層陣列保留已售批次。
				r.Lots = r.Lots[1:]
			}
			if c.err != nil {
				return FIFO{}, c.err
			}
		}
		pl := c.sub(revenue, cost)
		r.RealizedPL = c.add(r.RealizedPL, pl)
		r.TotalShares = c.sub(r.TotalShares, t.Shares)
		e := SellEntry{
			TradeIndex: i, SellRevenue: revenue, TotalCost: cost, RealizedPL: pl,
			CostPerShare: zero, ReturnRate: zero,
		}
		if t.Shares.Sign() > 0 {
			e.CostPerShare = c.div(cost, t.Shares)
		}
		if cost.Sign() > 0 {
			e.ReturnRate = c.mul(c.div(pl, cost), hundred)
		}
		r.Sells = append(r.Sells, e)
	}
	for _, l := range r.Lots {
		r.TotalCost = c.add(c.add(r.TotalCost, c.mul(l.Shares, l.Price)), l.Fee)
	}
	return r, c.err
}
