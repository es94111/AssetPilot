package stocks

import (
	"errors"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

func TestSettingsMatchNode(t *testing.T) {
	for i, c := range golden.Load[struct {
		Body    jsin.Body
		Current Settings
		Out     *Settings
		Error   string
	}](t, "stock-settings") {
		got, err := NormalizeSettings(c.Body, c.Current)
		if c.Out == nil {
			if input, ok := errors.AsType[InputError](err); !ok || string(input) != c.Error {
				t.Errorf("第 %d 筆 %v 得到 %v，應為 %s", i, c.Body, err, c.Error)
			}
		} else if err != nil || got != *c.Out {
			t.Errorf("第 %d 筆 %v 得到 %+v %v，應為 %+v", i, c.Body, got, err, *c.Out)
		}
	}
}

func TestChargesMatchNode(t *testing.T) {
	type result struct {
		Out   *float64
		Error string
	}
	check := func(i int, what string, got float64, err error, want result) {
		if want.Out == nil {
			if err == nil {
				t.Errorf("第 %d 筆%s得到 %v，應該失敗：%s", i, what, got, want.Error)
			}
		} else if err != nil || got != *want.Out {
			t.Errorf("第 %d 筆%s得到 %v %v，應為 %v", i, what, got, err, *want.Out)
		}
	}
	for i, c := range golden.Load[struct {
		Settings       Settings
		Amount, Shares float64
		Type, Market   string
		DayTrade       bool
		Date           string
		Raw            [2]any
		Fee, Tax       float64
		TradeFee       result
		TradeTax       result
	}](t, "stock-charges") {
		if got := CalcFee(c.Amount, c.Shares, c.Settings, c.Market); got != c.Fee {
			t.Errorf("第 %d 筆手續費得到 %v，應為 %v", i, got, c.Fee)
		}
		if got := CalcTax(c.Amount, c.Type, c.Settings, c.Market, c.DayTrade, c.Date, ""); got != c.Tax {
			t.Errorf("第 %d 筆交易稅得到 %v，應為 %v", i, got, c.Tax)
		}
		fee, err := CalcFeeForTrade(c.Raw[0], c.Raw[1], c.Settings, c.Market)
		check(i, "原始文字的手續費", fee, err, c.TradeFee)
		tax, err := CalcTaxForTrade(c.Raw[0], c.Raw[1], c.Type, c.Settings, c.Market, c.DayTrade, c.Date, "")
		check(i, "原始文字的交易稅", tax, err, c.TradeTax)
	}
}

func TestMarksMatchNode(t *testing.T) {
	for i, c := range golden.Load[struct {
		Flag                     any
		Note, Type, Market, Date string
		On, Drip, Dividend       bool
		Protected                bool
		Markable                 bool
	}](t, "stock-marks") {
		got := []bool{Flag(c.Flag), IsDripTransaction(c.Note), IsStockDividendTransaction(c.Note), IsProtectedTransaction(c.Note), CanMarkDayTrade(c.Type, c.Market, c.Date)}
		want := []bool{c.On, c.Drip, c.Dividend, c.Protected, c.Markable}
		for j := range got {
			if got[j] != want[j] {
				t.Errorf("第 %d 筆 %+v 的第 %d 項得到 %v", i, c, j, got[j])
			}
		}
	}
	one, zero := int64(1), int64(0)
	if !Flag(one) || !Flag(&one) || Flag(zero) || Flag(&zero) || Flag((*int64)(nil)) {
		t.Error("資料庫的 0／1 判斷錯誤")
	}
}

func TestDripMatchesNode(t *testing.T) {
	for i, c := range golden.Load[struct {
		Reinvest                                    any
		CashDividend, ReinvestShares, ReinvestPrice float64
		Market                                      string
		Out                                         *Drip
		Error                                       string
	}](t, "stock-drip") {
		got, err := ValidateDrip(DripInput{c.Reinvest, c.CashDividend, c.ReinvestShares, c.ReinvestPrice, c.Market})
		if c.Out == nil {
			if input, ok := errors.AsType[InputError](err); !ok || string(input) != c.Error {
				t.Errorf("第 %d 筆 %+v 得到 %v，應為 %s", i, c, err, c.Error)
			}
		} else if err != nil || got != *c.Out {
			t.Errorf("第 %d 筆 %+v 得到 %+v %v，應為 %+v", i, c, got, err, *c.Out)
		}
	}
}

func TestHashesMatchNode(t *testing.T) {
	for i, c := range golden.Load[struct {
		Date, Symbol, Type, Account, Market string
		A, B                                float64
		Trade, Dividend                     string
	}](t, "stock-hash") {
		if got := TransactionHash(c.Date, c.Symbol, c.Type, c.A, c.B, c.Account, c.Market); got != c.Trade {
			t.Errorf("第 %d 筆交易雜湊得到 %q，應為 %q", i, got, c.Trade)
		}
		if got := DividendHash(c.Date, c.Symbol, c.A, c.B, c.Market); got != c.Dividend {
			t.Errorf("第 %d 筆股利雜湊得到 %q，應為 %q", i, got, c.Dividend)
		}
	}
}
