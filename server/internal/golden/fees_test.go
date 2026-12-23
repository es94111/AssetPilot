package golden

import (
	"encoding/json/jsontext"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/stocks"
)

func TestStockTradeCosts(t *testing.T) {
	cases := load[struct {
		Scenario, Type, Market, Date string
		Shares, Price                jsontext.Value
		DayTrade                     bool
		Settings                     struct {
			FeeRate, FeeDiscount                                 jsontext.Value
			FeeMinLot, FeeMinOdd, SellTaxMin                     int64
			SellTaxRateStock, SellTaxRateEtf, SellTaxRateWarrant jsontext.Value
		}
		Out struct{ Fee, Tax *int64 }
	}](t, "fees-tax")
	if len(cases) != 2020 {
		t.Fatalf("fees-tax 有 %d 筆，應有 2,000 筆加 20 筆具名案例", len(cases))
	}
	for i, c := range cases {
		if c.Out.Fee == nil || c.Out.Tax == nil {
			t.Fatalf("第 %d 組 %s 缺少手續費或交易稅", i, c.Scenario)
		}
		s := c.Settings
		got, err := stocks.CalcTradeCosts(stocks.TradeInput{
			Shares: fixtureDecimal(t, c.Shares), Price: fixtureDecimal(t, c.Price),
			Type: c.Type, Market: c.Market, DayTrade: c.DayTrade, Date: c.Date,
		}, stocks.CostSettings{
			FeeRate: fixtureDecimal(t, s.FeeRate), FeeDiscount: fixtureDecimal(t, s.FeeDiscount),
			FeeMinLot: s.FeeMinLot, FeeMinOdd: s.FeeMinOdd, SellTaxMin: s.SellTaxMin,
			SellTaxRateStock:   fixtureDecimal(t, s.SellTaxRateStock),
			SellTaxRateETF:     fixtureDecimal(t, s.SellTaxRateEtf),
			SellTaxRateWarrant: fixtureDecimal(t, s.SellTaxRateWarrant),
		})
		want := stocks.TradeCosts{Fee: *c.Out.Fee, Tax: *c.Out.Tax}
		if err != nil || got != want {
			t.Errorf("第 %d 組 %s 得到 %+v，應為 %+v (%v)", i, c.Scenario, got, want, err)
		}
	}
}
