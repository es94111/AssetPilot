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

// importedTrade 是一筆交易的識別碼（沒有時是空字串）與內容。
type importedTrade struct{ id, hash string }

// tradeDuplicates 對應 createTradeDuplicateCheck，判斷一列是不是已經有的交易。
//
//   - 有識別碼：識別碼與內容都相同才是同一筆。識別碼沒有人用過，就是新的交易，即使內容和別筆相同。
//   - 沒有識別碼，或識別碼已被別的資料用掉（匯入時會換成新的，之後認不出來）：依筆數比對。
//     檔案有 2 筆、資料庫有 1 筆，就補 1 筆；重複匯入同一份檔案不會再寫入。
type tradeDuplicates struct {
	taken     sourceIDs
	known     map[importedTrade]bool
	unclaimed map[string]int // 內容 → 還沒有對應到檔案的筆數
}

// newTradeDuplicates 的 taken 是檔案裡已經有人用的識別碼，不限使用者。
func newTradeDuplicates(existing []importedTrade, taken sourceIDs) tradeDuplicates {
	d := tradeDuplicates{taken, map[importedTrade]bool{}, map[string]int{}}
	for _, t := range existing {
		if taken[t.id] {
			d.known[t] = true
		} else {
			d.unclaimed[t.hash]++
		}
	}
	return d
}

func (d tradeDuplicates) duplicate(t importedTrade) bool {
	switch {
	case t.id != "" && d.known[t]:
		return true
	case t.id != "" && !d.taken[t.id], d.unclaimed[t.hash] == 0:
		return false
	}
	d.unclaimed[t.hash]--
	if t.id != "" {
		d.known[t] = true
	}
	return true
}

// accept 在這一列確定要寫入時呼叫。回傳可以沿用的識別碼，不能沿用時是空字串。
func (d tradeDuplicates) accept(t importedTrade) string {
	if t.id == "" {
		return ""
	}
	d.known[t] = true
	if d.taken[t.id] {
		return ""
	}
	d.taken[t.id] = true
	return t.id
}
