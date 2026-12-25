package stocks

import (
	"math"
	"regexp"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/textx"
)

// 目前支援的市場，對應 lib/stockMarket.ts 的 STOCK_MARKETS。
const (
	TW = "TW"
	US = "US"
)

// NormalizeMarket 對應 normalizeStockMarket，不是 US 的一律當成 TW。
func NormalizeMarket(value string) string {
	if textx.Upper(textx.Trim(value)) == US {
		return US
	}
	return TW
}

// Currency 對應 stockCurrency。
func Currency(market string) string {
	if NormalizeMarket(market) == US {
		return "USD"
	}
	return "TWD"
}

// CloseKey 是這檔股票在 stock_month_close_prices 的 symbol。美股加上市場，不會和台股的代號混在一起。
func CloseKey(market, symbol string) string {
	if NormalizeMarket(market) != TW {
		return market + ":" + symbol
	}
	return symbol
}

// AllowsFractionalShares 對應 allowsFractionalShares，只有美股可以買零點幾股。
func AllowsFractionalShares(market string) bool { return NormalizeMarket(market) == US }

// ValidShares 對應 isValidStockShareQuantity。
func ValidShares(shares float64, market string) bool {
	return shares > 0 && !math.IsInf(shares, 0) && (AllowsFractionalShares(market) || shares == math.Trunc(shares))
}

// SharesForAmount 對應 calculateStockSharesForAmount：這筆金額買得起的股數，台股只算整股。
func SharesForAmount(amount, price float64, market string) float64 {
	if math.IsNaN(amount) || math.IsInf(amount, 0) || math.IsInf(price, 0) || !(price > 0) {
		return 0
	}
	shares := amount / price
	if AllowsFractionalShares(market) {
		return shares
	}
	return math.Floor(shares)
}

// NormalizeSymbol 對應 normalizeStockSymbol。
func NormalizeSymbol(value, market string) string {
	symbol := textx.Upper(textx.Trim(value))
	if NormalizeMarket(market) != US {
		return symbol
	}
	return strings.Map(func(r rune) rune {
		if textx.IsSpace(r) {
			return -1
		}
		return r
	}, symbol)
}

var (
	usSymbol = regexp.MustCompile(`^[A-Z][A-Z0-9.-]{0,11}$`)
	twSymbol = regexp.MustCompile(`^[0-9A-Z]{1,8}$`)
)

// ValidSymbol 對應 isValidStockSymbol。
func ValidSymbol(value, market string) bool {
	symbol := NormalizeSymbol(value, market)
	if NormalizeMarket(market) == US {
		return usSymbol.MatchString(symbol)
	}
	return twSymbol.MatchString(symbol)
}

// YahooSymbol 對應 yahooSymbol。Yahoo 用連字號表示股別，例如 BRK.B 寫成 BRK-B。
func YahooSymbol(value string) string {
	return strings.ReplaceAll(NormalizeSymbol(value, US), ".", "-")
}

// MarketKey 對應 stockMarketKey，例如 TW:2330。
func MarketKey(market, symbol string) string {
	return NormalizeMarket(market) + ":" + NormalizeSymbol(symbol, market)
}
