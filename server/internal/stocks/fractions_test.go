package stocks

import (
	"fmt"
	"math/big"
	"math/rand/v2"
	"strconv"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/dbq"
)

// 這個檔案用分數（big.Rat，沒有捨入誤差）另外寫一份先進先出與費稅，和正式程式比對。

func exact(x float64) *big.Rat {
	r, _ := new(big.Rat).SetString(strconv.FormatFloat(x, 'f', -1, 64))
	return r
}

func ratMul(a ...*big.Rat) *big.Rat {
	out := big.NewRat(1, 1)
	for _, x := range a {
		out.Mul(out, x)
	}
	return out
}
func ratAdd(a, b *big.Rat) *big.Rat { return new(big.Rat).Add(a, b) }
func ratSub(a, b *big.Rat) *big.Rat { return new(big.Rat).Sub(a, b) }

func ratFloor(x *big.Rat) *big.Rat {
	return new(big.Rat).SetInt(new(big.Int).Div(x.Num(), x.Denom())) // Div 對正的分母是往下取整
}

// ratRound 取到小數 places 位，剛好一半時往正的方向，和 Math.round 相同。
func ratRound(x *big.Rat, places int64) float64 {
	scale := new(big.Rat).SetInt(new(big.Int).Exp(big.NewInt(10), big.NewInt(places), nil))
	f, _ := new(big.Rat).Quo(ratFloor(ratAdd(ratMul(x, scale), big.NewRat(1, 2))), scale).Float64()
	return f
}

type ratSale struct{ revenue, cost, gain *big.Rat }

func ratFIFO(trades []dbq.StockTradesHistoryRow) (sales []ratSale, shares, cost *big.Rat) {
	type lot struct{ shares, unit *big.Rat } // unit 已含每股分攤的手續費
	var lots []lot
	for _, t := range trades {
		n, price := exact(t.Shares), exact(t.Price)
		if t.Type == "buy" {
			unit := ratAdd(price, new(big.Rat).Quo(exact(*t.Fee), n))
			lots = append(lots, lot{n, unit})
			continue
		}
		s := ratSale{revenue: ratSub(ratSub(ratMul(n, price), exact(*t.Fee)), exact(*t.Tax)), cost: new(big.Rat)}
		for n.Sign() > 0 && len(lots) > 0 {
			used := n
			if lots[0].shares.Cmp(n) < 0 {
				used = lots[0].shares
			}
			s.cost = ratAdd(s.cost, ratMul(used, lots[0].unit))
			n, lots[0].shares = ratSub(n, used), ratSub(lots[0].shares, used)
			if lots[0].shares.Sign() == 0 {
				lots = lots[1:]
			}
		}
		s.gain = ratSub(s.revenue, s.cost)
		sales = append(sales, s)
	}
	shares, cost = new(big.Rat), new(big.Rat)
	for _, l := range lots {
		shares, cost = ratAdd(shares, l.shares), ratAdd(cost, ratMul(l.shares, l.unit))
	}
	return sales, shares, cost
}

func ratFee(shares, price float64, s Settings, market string) float64 {
	if market == US {
		return 0
	}
	low := s.FeeMinLot
	if shares < 1000 {
		low = s.FeeMinOdd
	}
	f, _ := ratFloor(ratMul(exact(shares), exact(price), exact(s.FeeRate), exact(s.FeeDiscount))).Float64()
	return max(low, f)
}

func ratTax(shares, price, rate float64, s Settings, market string) float64 {
	if market == US {
		return 0
	}
	f, _ := ratFloor(ratMul(exact(shares), exact(price), exact(rate))).Float64()
	return max(s.SellTaxMin, f)
}

// 5,000 檔隨機股票，含零股、美股小數股、減資或配股後的畸零股、零成本配股、同日買賣、賣光再買。
func TestFIFOAgainstFractions(t *testing.T) {
	r := rand.New(rand.NewPCG(46, 1))
	sales, soldOut := 0, 0
	for n := range 5000 {
		market := pick(r, TW, TW, US)
		s := Settings{FeeRate: pick(r, 0.001425, 0.001, 0.0004), FeeDiscount: pick(r, 1, 0.28, 0.6, 0.65), FeeMinLot: 20, FeeMinOdd: 1,
			SellTaxRateStock: 0.003, SellTaxRateETF: 0.001, SellTaxRateWarrant: 0.001, SellTaxMin: 1}
		kind, rate := "stock", 0.003
		if r.IntN(3) == 0 {
			kind, rate = "etf", 0.001
		}
		h := holding{StockTradesStocksRow: dbq.StockTradesStocksRow{ID: "s", Market: &market}}
		held, date := new(big.Rat), 1
		for i := range 2 + r.IntN(14) {
			date += r.IntN(3) // 常常同一天
			row := dbq.StockTradesHistoryRow{ID: fmt.Sprint(i), Date: fmt.Sprintf("2026-01-%02d", date), Type: "buy"}
			row.Shares = pick(r, 1.0, 7, 333, 999, 1000, 1001, 5000)
			if market == US {
				row.Shares = pick(r, 0.1, 0.2, 0.3, 1.00001, 2.5, 33.333333)
			}
			row.Price = float64(1+r.IntN(200000)) / 100
			fee, tax := 0.0, 0.0
			switch available, _ := held.Float64(); {
			case held.Sign() > 0 && r.IntN(2) == 0:
				row.Type = "sell"
				if r.IntN(3) == 0 || row.Shares > available {
					row.Shares = available
					soldOut++
				}
				held = ratSub(held, exact(row.Shares))
				tax = ratTax(row.Shares, row.Price, rate, s, market)
				day := row.Date
				trade := kind == "stock" && r.IntN(4) == 0
				if trade {
					tax = ratTax(row.Shares, row.Price, 0.0015, s, market)
				}
				if got, err := CalcTaxForTrade(row.Shares, row.Price, kind, s, market, trade, day, ""); err != nil || got != tax {
					t.Fatalf("%v 股 @%v %s 當沖=%v 的稅是 %v，應為 %v（%v）", row.Shares, row.Price, kind, trade, got, tax, err)
				}
			case r.IntN(5) == 0: // 配股，台股可能是畸零股
				row.Price, row.Shares = 0, pick(r, 0.5, 33.33, 100)
			}
			if row.Type == "buy" {
				held = ratAdd(held, exact(row.Shares))
			}
			if row.Price > 0 {
				fee = ratFee(row.Shares, row.Price, s, market)
				if got, err := CalcFeeForTrade(row.Shares, fmt.Sprint(row.Price), s, market); err != nil || got != fee {
					t.Fatalf("%v 股 @%v 的手續費是 %v，應為 %v（%v）", row.Shares, row.Price, got, fee, err)
				}
			}
			row.Fee, row.Tax = &fee, &tax
			h.trades = append(h.trades, row)
		}
		want, _, _ := ratFIFO(h.trades)
		got, err := h.sales()
		if err != nil || len(got) != len(want) {
			t.Fatal(err, len(got), len(want))
		}
		currency, places := Currency(market), int64(0)
		if market == US {
			places = 2
		}
		for i, w := range want {
			sales++
			g := got[i]
			for _, v := range []struct {
				name string
				got  float64
				want float64
			}{
				{"收入", roundMoney(g.SellRevenue, currency), ratRound(w.revenue, places)},
				{"成本", roundMoney(g.TotalCost, currency), ratRound(w.cost, places)},
				{"損益", roundMoney(g.RealizedPL, currency), ratRound(w.gain, places)},
			} {
				if v.got != v.want {
					t.Errorf("第 %d 檔第 %d 筆賣出的%s是 %v，精確值是 %v", n, i, v.name, v.got, v.want)
				}
			}
		}
	}
	t.Logf("比對 %d 筆賣出，其中 %d 次賣光", sales, soldOut)
}
