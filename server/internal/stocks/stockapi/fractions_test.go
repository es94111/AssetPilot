package stockapi

import (
	"math"
	"math/big"
	"math/rand/v2"
	"strconv"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/store"
)

func rat(x float64) *big.Rat {
	r, _ := new(big.Rat).SetString(strconv.FormatFloat(x, 'f', -1, 64))
	return r
}

func float(x *big.Rat) float64 { f, _ := x.Float64(); return f }

// 用分數重算 3,000 檔持股的成本、市值、預估費稅、未實現損益與報酬率。
func TestPortfolioAgainstFractions(t *testing.T) {
	r := rand.New(rand.NewPCG(46, 3))
	mul := func(a, b *big.Rat) *big.Rat { return new(big.Rat).Mul(a, b) }
	settings := stocks.DefaultSettings()
	settings.FeeDiscount = 0.6
	differ := map[string]int{}
	worst := map[string]float64{}
	const samples = 3000
	for range samples {
		market, kind, rate := pick(r, "TW", "TW", "US"), "stock", 0.003
		if r.IntN(3) == 0 {
			kind, rate = "etf", 0.001
		}
		type lot struct{ shares, unit *big.Rat }
		var lots []lot
		var trades []dbq.StockAPITradesRow
		for range 1 + r.IntN(8) {
			held := new(big.Rat)
			for _, l := range lots {
				held.Add(held, l.shares)
			}
			shares, price, fee := float64(pick(r, 1, 33, 999, 1000, 3000)), float64(1+r.IntN(150000))/100, float64(r.IntN(200))
			if market == "US" {
				shares, fee = pick(r, 0.1, 0.25, 1.23456, 10), 0
			}
			kind := "buy"
			if n := rat(shares); held.Cmp(n) >= 0 && r.IntN(2) == 0 {
				kind = "sell"
				for n.Sign() > 0 {
					used := n
					if lots[0].shares.Cmp(n) < 0 {
						used = lots[0].shares
					}
					n, lots[0].shares = new(big.Rat).Sub(n, used), new(big.Rat).Sub(lots[0].shares, used)
					if lots[0].shares.Sign() == 0 {
						lots = lots[1:]
					}
				}
			} else {
				if r.IntN(6) == 0 {
					price, fee = 0, 0 // 配股
				}
				lots = append(lots, lot{n, new(big.Rat).Add(rat(price), new(big.Rat).Quo(rat(fee), n))})
			}
			trades = append(trades, dbq.StockAPITradesRow{Type: kind, Shares: shares, Price: price, Fee: &fee})
		}
		shares, cost := new(big.Rat), new(big.Rat)
		for _, l := range lots {
			shares.Add(shares, l.shares)
			cost.Add(cost, mul(l.shares, l.unit))
		}
		current := float64(1+r.IntN(150000)) / 100
		s := object{values: map[string]any{"current_price": store.JSNumber(current), "stock_type": kind, "symbol": "2330"}}
		if _, err := evaluate(&s, market, 31.5, "2026-12-23", settings, trades, nil, dayQuote{}); err != nil {
			t.Fatal(err)
		}
		value := mul(shares, rat(current))
		fee, tax := 0.0, 0.0
		if market == "TW" && value.Sign() > 0 {
			floor := func(x *big.Rat) float64 {
				return float(new(big.Rat).SetInt(new(big.Int).Div(x.Num(), x.Denom())))
			}
			low := 20.0
			if shares.Cmp(big.NewRat(1000, 1)) < 0 {
				low = 1
			}
			fee = max(low, floor(mul(mul(value, rat(0.001425)), rat(0.6))))
			tax = max(1, floor(mul(value, rat(rate))))
		}
		profit := new(big.Rat).Sub(new(big.Rat).Sub(new(big.Rat).Sub(value, rat(fee)), rat(tax)), cost)
		want := map[string]float64{
			"totalShares": float(shares), "totalCost": float(cost), "marketValue": float(value),
			"estSellFee": fee, "estSellTax": tax, "estimatedProfit": float(profit),
		}
		if cost.Sign() > 0 {
			want["returnRate"] = float(mul(new(big.Rat).Quo(profit, cost), big.NewRat(100, 1)))
		}
		for name, exact := range want {
			got := number(s.values[name])
			if gap := math.Abs(got - exact); gap > 0.005000001 { // 顯示取兩位小數，最多差半分
				differ[name]++
				worst[name] = max(worst[name], gap)
			}
		}
	}
	if len(differ) > 0 {
		t.Errorf("%d 檔裡和精確值不同的欄位 %v，最大差距 %v", samples, differ, worst)
	}
}
