package money

import (
	"strings"
	"testing"
)

// 數字由使用者送來，請求內容上限是 10 MiB。解析時間隨長度的平方成長，所以要限制長度。
func TestParseDecimalLength(t *testing.T) {
	if _, err := ParseDecimal("0." + strings.Repeat("7", maxDecimalText-2)); err != nil {
		t.Errorf("上限內應該有效：%v", err)
	}
	_, err := ParseDecimal(strings.Repeat("7", maxDecimalText+1))
	if err == nil || strings.Contains(err.Error(), "77") {
		t.Errorf("超過上限應該無效，錯誤文字也不能帶著原文：%v", err)
	}
}
