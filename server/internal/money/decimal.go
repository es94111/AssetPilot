package money

import (
	"cmp"
	"errors"
	"math/big"
	"regexp"
	"strings"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/textx"
)

// ParseCurrency 對應 parseCurrencyCode：去除空白並轉大寫，不是三個英文字母時回傳空字串。
// 不檢查幣別是否存在，要檢查時用 ValidCurrency。
func ParseCurrency(code string) string {
	// 資料庫裡的幣別幾乎都已經整理過，直接沿用。帳戶餘額會對每一筆交易呼叫一次，轉大寫每次都要配置記憶體。
	if len(code) == 3 && isUpper(code[0]) && isUpper(code[1]) && isUpper(code[2]) {
		return code
	}
	code = textx.Upper(textx.Trim(code))
	if !currencyCode.MatchString(code) {
		return ""
	}
	return code
}

func isUpper(c byte) bool { return 'A' <= c && c <= 'Z' }

// NormalizeCurrency 對應 normalizeCurrency：看不懂的代碼一律當成 TWD。
func NormalizeCurrency(code string) string { return cmp.Or(ParseCurrency(code), "TWD") }

var (
	decimalText  = regexp.MustCompile(`(?i)^(\d+(\.\d*)?|\.\d+)(e[+-]?\d+)?$`)
	radixInteger = regexp.MustCompile(`(?i)^(0x[0-9a-f]+|0b[01]+|0o[0-7]+)$`)
)

// maxDecimalText 是數字的長度上限。解析時間隨長度的平方成長，400 萬位要 19 秒，
// 登入的人送幾個請求就能拖慢全站。正常的金額與匯率遠低於這個長度。
const maxDecimalText = 1000

// ParseDecimal 對應 new Decimal(字串)，接受的寫法與錯誤文字和 decimal.js 相同，
// 因為 Node 會把這段文字直接回給使用者。前後有空白視為無效。
// 超過 maxDecimalText 也視為無效，decimal.js 沒有這個限制。
//
// 結果可能是無限大或 NaN，請用 Form 判斷。帶小數或指數的十六進位寫法 decimal.js 收得下，
// 這裡當成無效。
func ParseDecimal(s string) (*apd.Decimal, error) {
	if len(s) > maxDecimalText {
		return nil, errors.New("[DecimalError] Invalid argument: 數字過長")
	}
	negative := strings.HasPrefix(s, "-")
	body := s
	if negative || strings.HasPrefix(s, "+") {
		body = s[1:]
	}
	d := new(apd.Decimal)
	switch {
	case strings.Contains(body, "_"):
		body = separated(body)
	case body == "Infinity":
		d.Form = apd.Infinite
		d.Negative = negative
		return d, nil
	case body == "NaN":
		d.Form = apd.NaN
		return d, nil
	}
	switch {
	case decimalText.MatchString(body):
		if _, _, err := d.SetString(strings.TrimSuffix(body, ".")); err != nil {
			return nil, errors.New("[DecimalError] Invalid argument: " + body)
		}
	case radixInteger.MatchString(body):
		n, _ := new(big.Int).SetString(strings.ToLower(body), 0)
		d.Coeff.SetMathBigInt(n)
	default:
		return nil, errors.New("[DecimalError] Invalid argument: " + body)
	}
	d.Negative = negative
	return d, nil
}

// separated 對應 str.replace(/(\d)_(?=\d)/g, "$1")，只拿掉兩個數字之間的底線。
func separated(s string) string {
	var b strings.Builder
	for i := range len(s) {
		if s[i] == '_' && i > 0 && i+1 < len(s) && isDigit(s[i-1]) && isDigit(s[i+1]) {
			continue
		}
		b.WriteByte(s[i])
	}
	return b.String()
}

func isDigit(c byte) bool { return c >= '0' && c <= '9' }

// Text 對應 decimal.js 的 toString()：去掉尾端的 0，很小或很大時用 1e-7、1e+21 的寫法。
func Text(d *apd.Decimal) string {
	if d.Form != apd.Finite {
		return d.String()
	}
	var r apd.Decimal
	r.Reduce(d)
	exponent := int64(r.Exponent) + r.NumDigits() - 1
	switch {
	case r.IsZero():
		return "0"
	case exponent <= -7 || exponent >= 21:
		return strings.ToLower(r.Text('E'))
	}
	return r.Text('f')
}
