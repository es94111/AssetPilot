package stocks

import (
	"testing"

	"github.com/cockroachdb/apd/v3"
)

func TestFIFOSaleDetails(t *testing.T) {
	// The second sale spans both lots. Half of the second fee stays with the open lot.
	trade := func(sell bool, shares, price, fee, tax int64) Trade {
		return Trade{Sell: sell, Shares: apd.New(shares, 0), Price: apd.New(price, 0),
			Fee: apd.New(fee, 0), Tax: apd.New(tax, 0)}
	}
	trades := []Trade{
		trade(false, 4, 10, 2, 0),
		trade(true, 2, 15, 1, 1),
		trade(false, 6, 20, 6, 0),
		trade(true, 5, 16, 2, 1),
	}
	got, err := CalcFIFO(trades)
	if err != nil {
		t.Fatal(err)
	}
	if len(got.Sells) != 2 || len(got.Lots) != 1 {
		t.Fatalf("got %d sells, %d open lots", len(got.Sells), len(got.Lots))
	}
	check := func(field string, value *apd.Decimal, want int64) {
		t.Helper()
		if value == nil || value.Cmp(apd.New(want, 0)) != 0 {
			t.Errorf("%s = %v, want %d", field, value, want)
		}
	}
	first, second := got.Sells[0], got.Sells[1]
	if first.TradeIndex != 1 || second.TradeIndex != 3 {
		t.Fatalf("wrong source trades %d, %d", first.TradeIndex, second.TradeIndex)
	}
	check("first net revenue", first.SellRevenue, 28)
	check("first gain", first.RealizedPL, 7)
	check("second net revenue", second.SellRevenue, 77)
	check("second cost", second.TotalCost, 84)
	check("second loss", second.RealizedPL, -7)
	check("net gain", got.RealizedPL, 0)
	check("open shares", got.Lots[0].Shares, 3)
	check("open price", got.Lots[0].Price, 20)
	check("open fee", got.Lots[0].Fee, 3)
	check("open cost", got.TotalCost, 63)
	// apd values are mutable. The returned lots must not expose the input trades.
	got.Lots[0].Shares.SetInt64(0)
	got.Lots[0].Price.SetInt64(0)
	got.Lots[0].Fee.SetInt64(0)
	check("original price", trades[2].Price, 20)
	check("original shares", trades[2].Shares, 6)
	check("original fee", trades[2].Fee, 6)
}
