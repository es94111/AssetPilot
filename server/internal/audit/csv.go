package audit

import (
	"bytes"
	"fmt"
	"math"
	"reflect"
	"regexp"
	"strconv"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/store"
)

// BuildCSV 對應 buildCsv：開頭有 BOM，每列以 CRLF 結尾。
// 儲存格接受字串、布林、數字，以及它們的指標；nil 是空白。
func BuildCSV(headers []string, rows [][]any) string {
	b := NewCSV(headers)
	for _, row := range rows {
		b.Row(row)
	}
	return b.text.String()
}

// CSV 一列一列寫出和 BuildCSV 相同的內容。資料很多時不必先把每一列都留在記憶體裡。
type CSV struct{ text bytes.Buffer }

// NewCSV 寫好 BOM 與標題列。
func NewCSV(headers []string) *CSV {
	b := &CSV{}
	b.text.WriteString("\ufeff")
	for i, h := range headers {
		if i > 0 {
			b.text.WriteByte(',')
		}
		b.text.WriteString(csvCell(h))
	}
	b.text.WriteString("\r\n")
	return b
}

// Row 加上一列。
func (b *CSV) Row(row []any) {
	for i, v := range row {
		if i > 0 {
			b.text.WriteByte(',')
		}
		b.text.WriteString(csvCell(v))
	}
	b.text.WriteString("\r\n")
}

// Bytes 回傳目前的內容，之後不能再呼叫 Row。
func (b *CSV) Bytes() []byte { return b.text.Bytes() }

// plainNumber 是一般的數字。負數不是公式，加上單引號會讓試算表當成文字，不能加總，也匯不回來。
var plainNumber = regexp.MustCompile(`^-?\d+(?:\.\d+)?(?:e[+-]\d+)?$`)

// csvCell 在 = + - @ 開頭的內容前加上單引號，試算表才不會當成公式執行。
// Formula 判斷試算表會不會把這段文字當成公式，要的話匯出時在前面加一個單引號。
// 本來就是單引號接公式符號的也要加，匯入時拿掉一個才會和原本相同。
func Formula(s string) bool {
	s = strings.TrimLeft(strings.TrimLeft(s, "'"), "\t\r\n") // 有些試算表會先去掉開頭的 Tab 與換行再判斷
	return s != "" && strings.IndexByte("=+-@", s[0]) >= 0
}

func csvCell(v any) string {
	s := jsText(v)
	if Formula(s) && !plainNumber.MatchString(s) {
		s = "'" + s
	}
	if strings.ContainsAny(s, "\",\n\r") {
		s = `"` + strings.ReplaceAll(s, `"`, `""`) + `"`
	}
	return s
}

// jsText 對應 String(value)，null 與 undefined 是空字串。
func jsText(v any) string {
	rv := reflect.ValueOf(v)
	for rv.Kind() == reflect.Pointer {
		rv = rv.Elem() // nil 指標會得到無效值
	}
	switch {
	case !rv.IsValid():
		return ""
	case rv.Kind() == reflect.String:
		return rv.String()
	case rv.CanInt():
		return strconv.FormatInt(rv.Int(), 10)
	case rv.CanFloat():
		return jsNumber(rv.Float())
	}
	return fmt.Sprint(rv.Interface())
}

func jsNumber(f float64) string {
	switch {
	case math.IsNaN(f):
		return "NaN"
	case math.IsInf(f, 1):
		return "Infinity"
	case math.IsInf(f, -1):
		return "-Infinity"
	}
	return string(store.JSNumber(f))
}

// TxHash 對應 makeTxHash，匯入交易時用來判斷重複。金額為 0 時和 Node 一樣視為空白。
func TxHash(date, typ, categoryID string, amount float64, accountID, note string) string {
	text := ""
	if amount != 0 && !math.IsNaN(amount) {
		text = jsNumber(amount)
	}
	return strings.Join([]string{date, typ, categoryID, text, accountID, note}, "\x01")
}

var isoDate = regexp.MustCompile(`^[0-9]{4}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])$`)

// IsValidISO8601Date 對應 isValidIso8601Date。
// 只檢查月份與 1～31 日，2 月 31 日也會通過，因為 Node 的 Date.parse 接受它。
func IsValidISO8601Date(s string) bool { return isoDate.MatchString(s) }
