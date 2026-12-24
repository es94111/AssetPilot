// Package textx 處理與 JavaScript 不同的字串規則。
package textx

import (
	"strings"
	"unicode/utf16"

	"golang.org/x/text/cases"
	"golang.org/x/text/language"
	"golang.org/x/text/unicode/norm"
)

// Len 對應 JavaScript 的 str.length（UTF-16 單位數）。
func Len(s string) int {
	n := 0
	for _, r := range s {
		n += utf16.RuneLen(r)
	}
	return n
}

// Slice 對應 str.slice(0, max)，但不切斷 emoji。
func Slice(s string, max int) string {
	n := 0
	for i, r := range s {
		if n += utf16.RuneLen(r); n > max {
			return s[:i]
		}
	}
	return s
}

// Storable 把外部來的文字（對方主機的錯誤、回應內容）改成資料庫存得下的樣子，再截短。
// PostgreSQL 的文字不能有空字元或無效的 UTF-8，寫不進去就會遺失整筆結果。
func Storable(s string, max int) string {
	return Slice(strings.ToValidUTF8(strings.ReplaceAll(s, "\x00", "\ufffd"), "\ufffd"), max)
}

// NFKC 對應 str.normalize("NFKC")。
func NFKC(s string) string { return norm.NFKC.String(s) }

// IsSpace 對應 JavaScript 的空白字元，包含 U+FEFF，不含 U+0085。
func IsSpace(r rune) bool {
	return strings.ContainsRune("\t\n\v\f\r \u00a0\u1680\u2028\u2029\u202f\u205f\u3000\ufeff", r) || (r >= 0x2000 && r <= 0x200a)
}

// Trim 對應 str.trim()。config 等底層套件不能匯入 jsin，所以放在這裡。
func Trim(s string) string { return strings.TrimFunc(s, IsSpace) }

// Upper 對應 str.toUpperCase()。strings.ToUpper 逐字轉換，不會把 ß 變成 SS。
func Upper(s string) string { return cases.Upper(language.Und).String(s) }
