package golden

import (
	"encoding/json/jsontext"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

func TestCurrencyCode(t *testing.T) {
	for _, c := range Load[struct{ Text, Parsed, Normalized string }](t, "currency-code") {
		if got := money.ParseCurrency(c.Text); got != c.Parsed {
			t.Errorf("ParseCurrency(%q) = %q，應為 %q", c.Text, got, c.Parsed)
		}
		if got := money.NormalizeCurrency(c.Text); got != c.Normalized {
			t.Errorf("NormalizeCurrency(%q) = %q，應為 %q", c.Text, got, c.Normalized)
		}
	}
}

func TestDateInput(t *testing.T) {
	for _, c := range Load[struct{ Text, Out string }](t, "date-input") {
		if got := usertime.NormalizeDate(c.Text); got != c.Out {
			t.Errorf("NormalizeDate(%q) = %q，應為 %q", c.Text, got, c.Out)
		}
	}
}

func TestConvertTWD(t *testing.T) {
	for i, c := range Load[struct {
		Amount         float64
		Rate, Currency string
		Out            jsontext.Value
		Error          string
	}](t, "convert-twd") {
		// 有指定匯率時不查資料庫，傳入 nil 一碰就會當掉。
		got, err := rates.Convert(t.Context(), nil, "nobody", c.Amount, c.Currency, c.Rate)
		if c.Error != "" || err != nil {
			if err == nil || err.Error() != c.Error {
				t.Errorf("第 %d 組 %v %q %s 得到 %v %v，應為錯誤 %q", i, c.Amount, c.Rate, c.Currency, got, err, c.Error)
			}
			continue
		}
		checkJSON(t, i, c.Rate, struct {
			Currency       string  `json:"currency"`
			OriginalAmount float64 `json:"originalAmount"`
			FxRate         string  `json:"fxRate"`
			TWD            float64 `json:"twdAmount"`
		}(got), c.Out)
	}
}

func TestStockMarket(t *testing.T) {
	type answer struct {
		Normalized  string  `json:"normalized"`
		Currency    string  `json:"currency"`
		Valid       bool    `json:"valid"`
		Affordable  float64 `json:"affordable"`
		Clean       string  `json:"clean"`
		ValidSymbol bool    `json:"validSymbol"`
		Yahoo       string  `json:"yahoo"`
		Key         string  `json:"key"`
	}
	for _, c := range Load[struct {
		Market string  `json:"market"`
		Symbol string  `json:"symbol"`
		Shares float64 `json:"shares"`
		Amount float64 `json:"amount"`
		Price  float64 `json:"price"`
		answer
	}](t, "stock-market") {
		got := answer{
			stocks.NormalizeMarket(c.Market), stocks.Currency(c.Market), stocks.ValidShares(c.Shares, c.Market),
			stocks.SharesForAmount(c.Amount, c.Price, c.Market), stocks.NormalizeSymbol(c.Symbol, c.Market),
			stocks.ValidSymbol(c.Symbol, c.Market), stocks.YahooSymbol(c.Symbol), stocks.MarketKey(c.Market, c.Symbol),
		}
		if got != c.answer {
			t.Errorf("%q %q 得到 %+v，應為 %+v", c.Market, c.Symbol, got, c.answer)
		}
	}
}

func TestPlainSecret(t *testing.T) {
	for _, c := range Load[struct {
		Master  string `json:"master"`
		Plain   string `json:"plain"`
		Payload string `json:"$payload"`
	}](t, "plain-secret") {
		if got, err := keyring.DecryptSecret(c.Payload, c.Master); err != nil || got != c.Plain {
			t.Fatalf("解開 Node 的密文得到 %q %v，應為 %q", got, err, c.Plain)
		}
		if _, err := keyring.DecryptSecret(c.Payload, c.Master+"x"); err == nil {
			t.Fatal("金鑰不同仍解得開")
		}
	}
	payload, err := keyring.EncryptSecret("內容", "master")
	if err != nil {
		t.Fatal(err)
	}
	if got, err := keyring.DecryptSecret(payload, "master"); err != nil || got != "內容" {
		t.Errorf("%q %v", got, err)
	}
	for _, bad := range []string{"", "a.b", "a.b.c", payload + ".x", payload[1:], "v1." + payload} {
		if _, err := keyring.DecryptSecret(bad, "master"); err == nil {
			t.Errorf("%q 應該解不開", bad)
		}
	}
}
