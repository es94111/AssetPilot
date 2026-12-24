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

// 帳戶餘額會對每一筆交易整理一次幣別，已經整理過的代碼不能再配置記憶體。
func TestNormalizeCurrencyKeepsCanonicalCode(t *testing.T) {
	if n := testing.AllocsPerRun(100, func() {
		if NormalizeCurrency("USD") != "USD" {
			t.Fatal("大寫代碼應該原樣回傳")
		}
	}); n != 0 {
		t.Errorf("配置了 %v 次記憶體，應為 0", n)
	}
	for in, want := range map[string]string{"usd": "USD", " Jpy ": "JPY", "US": "TWD", "US1": "TWD", "USDT": "TWD", "ＵＳＤ": "TWD", "": "TWD"} {
		if got := NormalizeCurrency(in); got != want {
			t.Errorf("NormalizeCurrency(%q) = %q，應為 %q", in, got, want)
		}
	}
}
