package money

import (
	"math"
	"regexp"
	"strings"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/textx"
)

// grouped 對應 toLocaleString("zh-TW") 固定小數位數的結果，x 不可為負數。
//
// 和 toFixed 不同，Intl 是把最短的十進位寫法四捨五入，所以 1.005 會變成 1.01。
func grouped(x float64, places int32) string {
	var d apd.Decimal
	if _, err := d.SetFloat64(x); err != nil {
		return "0"
	}
	// float64 最多 309 位整數，精確度要留足。
	if _, err := newContext(400, apd.RoundHalfUp).Quantize(&d, &d, -places); err != nil {
		return "0"
	}
	whole, fraction, _ := strings.Cut(d.Text('f'), ".")
	var b strings.Builder
	for i, digit := range whole {
		if i > 0 && (len(whole)-i)%3 == 0 {
			b.WriteByte(',')
		}
		b.WriteRune(digit)
	}
	if fraction != "" {
		b.WriteString("." + fraction)
	}
	return b.String()
}

func finite(x float64) float64 {
	if math.IsNaN(x) || math.IsInf(x, 0) {
		return 0
	}
	return x
}

// FormatLedger 對應 formatLedgerAmount，例如 "-NT$ 1,200"、"USD 12.34"。
// 幣別留空代表 TWD。目前唯一的語系是 zh-TW，所以沒有語系參數。
func FormatLedger(value float64, currency string) string {
	value = finite(value)
	code := textx.Upper(textx.Trim(currency))
	symbol, places := code, int32(2)
	if currency == "" || code == "TWD" {
		symbol, places = "NT$", 0
	}
	sign := ""
	if math.Signbit(value) {
		sign = "-"
	}
	return sign + symbol + " " + grouped(math.Abs(value), places)
}

// LedgerEntry 是一筆交易要顯示的台幣與原幣金額。
type LedgerEntry struct {
	Amount   string  `json:"amount"`
	Original *string `json:"original"`
}

// FormatLedgerEntry 對應 formatLedgerEntry。正負號只看 incoming，不看金額本身。
// 外幣且原幣金額大於 0 時才有 Original。
func FormatLedgerEntry(amount, original float64, currency string, incoming bool) LedgerEntry {
	signed := func(value float64, code string) string {
		value = math.Abs(value)
		if incoming {
			return "+" + FormatLedger(value, code)
		}
		return FormatLedger(-value, code)
	}
	entry := LedgerEntry{Amount: signed(amount, "TWD")}
	if code := textx.Upper(textx.Trim(currency)); code != "" && code != "TWD" && original > 0 {
		text := signed(original, code)
		entry.Original = &text
	}
	return entry
}

// Node 的 zh-TW 貨幣符號，沒有列出的幣別顯示代碼。代碼與部分符號後面是不換行空白。
var symbols = map[string]string{
	"AUD": "AU$", "BRL": "R$", "CAD": "CA$", "CNY": "CN¥", "EUR": "€", "GBP": "£", "HKD": "HK$",
	"ILS": "₪", "INR": "₹", "JPY": "¥", "KRW": "￦", "MXN": "MX$", "NZD": "NZ$", "TWD": "$",
	"USD": "US$", "VND": "₫", "XCD": "EC$",
	"XAF": "FCFA\u00a0", "XCG": "Cg.\u00a0", "XOF": "F\u202fCFA\u00a0", "XPF": "CFPF\u00a0",
}

var currencyCode = regexp.MustCompile(`^[A-Z]{3}$`)

// FormatDisplay 對應 formatForDisplay，把最小單位的整數寫成 "US$12.34"。幣別留空代表 TWD，
// 但小數位數仍以空白幣別判斷，所以會顯示兩位。
func FormatDisplay(amount float64, currency string) string {
	unit := SmallestUnit(currency)
	places := int32(2)
	switch unit {
	case 1:
		places = 0
	case 1000:
		places = 3
	}
	value := finite(amount) / float64(unit)
	if currency == "" {
		currency = "TWD"
	}
	code := textx.Upper(currency)
	symbol, ok := symbols[code]
	if !ok {
		symbol = code + "\u00a0"
	}
	sign, text := "", grouped(math.Abs(value), places)
	if math.Signbit(value) {
		sign = "-"
	}
	if !currencyCode.MatchString(code) {
		return code + " " + sign + text // Intl 不接受的代碼
	}
	return sign + symbol + text
}
