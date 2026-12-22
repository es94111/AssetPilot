package stocks

import (
	"testing"

	"github.com/cockroachdb/apd/v3"
)

func TestTradeCosts(t *testing.T) {
	s := CostSettings{
		FeeRate: apd.New(2, -3), FeeDiscount: apd.New(5, -1),
		FeeMinLot: 9, FeeMinOdd: 2,
		SellTaxRateStock: apd.New(4, -3), SellTaxMin: 3,
	}
	trade := TradeInput{Shares: apd.New(1000, 0), Price: apd.New(100, 0), DayTrade: true, Date: "2026-12-22"}
	for _, tc := range []struct {
		market, kind string
		want         TradeCosts
	}{
		{"\ufeff us \t", "stock", TradeCosts{}},
		{"\u0085US", "stock", TradeCosts{Fee: 100, Tax: 150}},
		{"TW", "", TradeCosts{Fee: 100, Tax: 150}},
		{"TW", "other", TradeCosts{Fee: 100, Tax: 400}},
	} {
		trade.Market, trade.Type = tc.market, tc.kind
		if got, err := CalcTradeCosts(trade, s); err != nil || got != tc.want {
			t.Errorf("%q %q = %+v (%v), want %+v", tc.market, tc.kind, got, err, tc.want)
		}
	}

	// 折扣後再取整，零折扣仍保留最低手續費。
	trade = TradeInput{Shares: apd.New(1, 0), Price: apd.New(39999, -1)}
	if got, err := CalcTradeCosts(trade, s); err != nil || got != (TradeCosts{Fee: 3, Tax: 15}) {
		t.Fatalf("discounted costs = %+v (%v)", got, err)
	}
	s.FeeDiscount = apd.New(0, 0)
	if got, err := CalcTradeCosts(trade, s); err != nil || got != (TradeCosts{Fee: 2, Tax: 15}) {
		t.Fatalf("zero discount costs = %+v (%v)", got, err)
	}
}

func TestTradeCostsErrors(t *testing.T) {
	one := apd.New(1, 0)
	s := CostSettings{FeeRate: one, FeeDiscount: one, SellTaxRateStock: one}
	for _, trade := range []TradeInput{
		{Shares: one},
		{Shares: one, Price: &apd.Decimal{Form: apd.NaN}},
		{Shares: one, Price: one, Type: "etf"},
		{Shares: one, Price: apd.New(1, 20)},
	} {
		if got, err := CalcTradeCosts(trade, s); err == nil || got != (TradeCosts{}) {
			t.Errorf("invalid trade %+v returned %+v (%v)", trade, got, err)
		}
	}
}
