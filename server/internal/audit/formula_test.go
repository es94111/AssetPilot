package audit

import (
	"math/rand/v2"
	"strings"
	"testing"
)

// 公式防護：不論前面有幾個單引號，寫進檔案的內容都不能以公式符號開頭，除非是一般數字。
func TestQuotesDoNotOpenFormula(t *testing.T) {
	r := rand.New(rand.NewPCG(61, 1))
	parts := []string{"=", "+", "-", "@", "'", "\"", "\t", "\r", "\n", " ", "1", "5", ".", "e", "cmd|' /C calc'!A0", ",", "SUM(A1)"}
	for range 200_000 {
		var b strings.Builder
		for range 1 + r.IntN(5) {
			b.WriteString(parts[r.IntN(len(parts))])
		}
		if cell := openedCell(b.String()); cell != "" && strings.IndexByte("=+-@", cell[0]) >= 0 && !plainNumber.MatchString(cell) {
			t.Fatalf("%q 寫成 %q", b.String(), cell)
		}
	}
}

// OWASP 建議 Tab 與換行開頭的也要防護，有些試算表會先去掉它們再判斷公式。備註可以從 API 或匯入寫入這種內容。負數與一般文字不變。
func TestTabBeforeFormula(t *testing.T) {
	for _, s := range []string{"\t=1+1", "\r=1+1", "\n=1+1"} {
		if cell := openedCell(s); !strings.HasPrefix(cell, "'") {
			t.Errorf("%q 沒有加單引號", cell)
		}
	}
	for _, s := range []string{"-5", "-1.5e+21", "\t一般", "\n第二行", "'70s"} {
		if cell := openedCell(s); cell != s {
			t.Errorf("%q 變成 %q", s, cell)
		}
	}
}

// openedCell 是試算表讀到的內容。
func openedCell(s string) string {
	cell := csvCell(s)
	if strings.HasPrefix(cell, `"`) {
		cell = strings.ReplaceAll(cell[1:len(cell)-1], `""`, `"`)
	}
	return cell
}
