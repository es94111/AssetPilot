// Package textx 處理與 JavaScript 不同的字串規則。
package textx

import (
	"unicode/utf16"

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

// NFKC 對應 str.normalize("NFKC")。
func NFKC(s string) string { return norm.NFKC.String(s) }
