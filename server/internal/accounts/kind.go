package accounts

import (
	"math"
	"regexp"
	"slices"
	"strings"

	"golang.org/x/text/cases"
	"golang.org/x/text/language"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

// 帳戶類別（accounts.category），對應 AccountCategory。
const (
	Bank          = "bank"
	CreditCard    = "credit_card"
	Cash          = "cash"
	VirtualWallet = "virtual_wallet"
	Securities    = "securities"
)

// creditCardType 是信用卡在 accounts.account_type 的寫法。舊資料的 category 可能是空的。
const creditCardType = "信用卡"

var categories = []string{Bank, CreditCard, Cash, VirtualWallet, Securities}

var iconName = regexp.MustCompile(`^fa-[a-z0-9-]{1,40}$`)

// NormalizeIcon 對應 normalizeAccountIcon，看不懂的圖示一律用 fa-wallet。
//
// 不用 strings.ToLower：它把土耳其文的 İ 變成 i，JavaScript 則保留多出來的點，圖示因此無效。
func NormalizeIcon(icon string) string {
	if icon = cases.Lower(language.Und).String(textx.Trim(icon)); iconName.MatchString(icon) {
		return icon
	}
	return "fa-wallet"
}

// CategoryFromType 對應 categoryFromAccountType，把「銀行」「信用卡」等中文類型轉成類別。
func CategoryFromType(accountType string) string {
	switch accountType {
	case "證券帳戶":
		return Securities
	case "銀行":
		return Bank
	case creditCardType:
		return CreditCard
	case "虛擬錢包", "虛擬":
		return VirtualWallet
	}
	return Cash
}

// TypeFromCategory 對應 accountTypeFromCategory。
func TypeFromCategory(category string) string {
	switch category {
	case Securities:
		return "證券帳戶"
	case Bank:
		return "銀行"
	case CreditCard:
		return creditCardType
	case VirtualWallet:
		return "虛擬錢包"
	}
	return "現金"
}

// CategoryOf 對應 toAccountCategory。category 不是五種類別之一時，改由 accountType 判斷。
func CategoryOf(category any, accountType string) string {
	if s, ok := category.(string); ok && slices.Contains(categories, s) {
		return s
	}
	return CategoryFromType(accountType)
}

// storedCategory 對應 row.category || categoryFromAccountType(row.account_type)。
// 和 CategoryOf 不同，資料庫裡不認得的類別會原樣保留。
func storedCategory(category, accountType *string) string {
	if c := deref(category); c != "" {
		return c
	}
	return CategoryFromType(deref(accountType))
}

// ParseClosingDay 對應 normalizeStatementClosingDay，用於請求內容。
// 每月結帳日必須是 1 到 31，小數無條件捨去，其餘回傳 nil。
func ParseClosingDay(v any) *int64 {
	if v == nil || v == "" {
		return nil
	}
	n := math.Floor(jsin.Number(v))
	if !(n >= 1 && n <= 31) {
		return nil
	}
	return new(int64(n))
}

// ClosingDay 對應 normalizeStatementClosingDay，用於資料庫讀出的值。
func ClosingDay(day *int64) *int64 {
	if day == nil || *day < 1 || *day > 31 {
		return nil
	}
	return day
}

func deref[T any](p *T) T {
	if p == nil {
		var zero T
		return zero
	}
	return *p
}

// presence 對應 value || null：空字串也輸出 null。
func presence(p *string) *string {
	if deref(p) == "" {
		return nil
	}
	return p
}

// text 對應 String(v)。jsin.String 對應的是 String(v || "")，會把 0、false 與 null 變成空字串。
func text(v any) string {
	switch x := v.(type) {
	case nil:
		return "null"
	case bool:
		if x {
			return "true"
		}
		return "false"
	case float64:
		return string(store.JSNumber(x))
	case string:
		return x
	case []any:
		parts := make([]string, len(x))
		for i, item := range x {
			if item != nil {
				parts[i] = text(item)
			}
		}
		return strings.Join(parts, ",")
	}
	return "[object Object]"
}

// truthyText 對應 v ? String(v) : ""。
func truthyText(v any) string {
	if !jsin.Truthy(v) {
		return ""
	}
	return text(v)
}
