// Package stocks 是投資計算；fifo.go 對應 lib/moneyDecimal.ts 的 calcFifoLots。
package stocks

import (
	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/money"
)

type Trade struct {
	Date                    string // 只用來分辨同一天的交易，留空時不調整先後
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

// SettleOrder 對應 settleSameDayBuysFirst，回傳計算時的先後（trades 的位置）。
//
// 同一天持股不足時先算買進，再算賣出：賣出的股數超過當時的持股時，把同一天後面的買進移到這筆賣出之前。
// 只看每天結束時的持股，所以同一天先賣後買是合法的紀錄。照輸入先後計算會找不到成本，獲利就多算了整筆成本。
// 持股足夠時順序完全不變。輸入要已經依日期排序。
func SettleOrder(trades []Trade) ([]int, error) {
	var c calc
	order, moved, held := make([]int, 0, len(trades)), make([]bool, len(trades)), new(apd.Decimal)
	for i, t := range trades {
		switch {
		case moved[i]:
			continue
		case t.Sell:
			for j := i + 1; t.Shares.Cmp(held) > 0 && t.Date != "" && j < len(trades) && trades[j].Date == t.Date; j++ {
				if !trades[j].Sell && !moved[j] {
					moved[j], order = true, append(order, j)
					held = c.add(held, trades[j].Shares)
				}
			}
			if held = c.sub(held, t.Shares); held.Sign() < 0 {
				held = new(apd.Decimal)
			}
		default:
			held = c.add(held, t.Shares)
		}
		order = append(order, i)
	}
	return order, c.err
}

// CalcFIFO 的輸入依日期、建立時間、識別碼排序。同一天持股不足時先算買進，見 SettleOrder。
func CalcFIFO(trades []Trade) (FIFO, error) {
	var c calc
	zero, hundred := apd.New(0, 0), apd.New(100, 0)
	r := FIFO{TotalShares: zero, TotalCost: zero, RealizedPL: zero}
	order, err := SettleOrder(trades)
	if err != nil {
		return FIFO{}, err
	}
	for _, i := range order {
		t := trades[i]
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
