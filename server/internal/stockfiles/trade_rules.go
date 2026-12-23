package stockfiles

import (
	"slices"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/jsin"
)

// 這個檔案對應 lib/stockTradeImport.ts，兩邊要一起改，共用的測試案例在 testdata/cases/import-*.mjs。

// 只列出「現股買進」與「現股賣出」的寫法，大小寫不拘。
// 融資、融券與「沖買／沖賣」的成本或稅率不同，不能當成一般買賣，所以刻意不列。
var (
	buyTypes = []string{
		"買進", "買入", "買", "現買", "現股買進", "現股買入", "普通買進", "整股買進", "零股買進", "盤後買進", "定期定額買進",
		"buy", "bought", "b",
	}
	sellTypes = []string{
		"賣出", "賣", "現賣", "現股賣出", "普通賣出", "整股賣出", "零股賣出", "盤後賣出",
		"sell", "sold", "s",
	}
)

// tradeType 對應 parseImportedTradeType。看不懂的類型是空字串，呼叫端要列入錯誤，不可以猜。
func tradeType(v any) string {
	kind := strings.ToLower(jsin.Trim(jsin.Text(v)))
	switch {
	case slices.Contains(buyTypes, kind):
		return "buy"
	case slices.Contains(sellTypes, kind):
		return "sell"
	}
	return ""
}
