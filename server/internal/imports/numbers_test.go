package imports

import (
	"math"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 千分位逗號要每三位一個，位置不對的不猜。沒有逗號的寫法和以前相同。
func TestParseNumber(t *testing.T) {
	for text, want := range map[string]float64{
		"1,234.00": 1234, "1,234": 1234, " 12,345,678.9 ": 12345678.9, "-1,234.5": -1234.5, "+1,000": 1000, "999.00": 999, "1e3": 1000, "0x1F": 31, "": 0,
	} {
		if got, ok := parseNumber(text); !ok || got != want {
			t.Errorf("%q 得到 %v %v，應為 %v", text, got, ok, want)
		}
	}
	for _, text := range []string{"1,23", "12,34.5", "1234,567", "1,2345", ",123", "1,,234", "1,234,", "(1,234)", "1,234e3", "１，２３４", "1.234,56"} {
		if got, ok := parseNumber(text); ok && !math.IsNaN(got) {
			t.Errorf("%q 應該拒絕，得到 %v", text, got)
		}
	}
}

// 每個數字欄位都認得千分位，匯率存成一般數字。位置不對時說明是哪個內容。
func TestThousandsInEveryColumn(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	row := map[string]string{"日期": "2026-01-02", "類型": "支出", "金額": "3,250,000.00", "幣別": "BTC", "原始金額": "1,000.00", "匯率": "3,250.0", "台幣金額": "3,250,000.00", "匯兌手續費": "1,234.00"}
	bad := map[string]string{"日期": "2026-01-02", "類型": "支出", "金額": "1,23"}
	got := send(t, newDeps(s), "transactions", "u", fileBody(t, row, bad))
	if message := text(got.Body["errors"]); got.Body["imported"] != 1.0 || !strings.Contains(message, "「1,23」不是有效的數字，千分位逗號要每三位一個") {
		t.Errorf("得到 %v", got.Body)
	}
	if saved := testdb.One[string](t, s, "SELECT concat_ws(' ', trim_scale(amount), trim_scale(original_amount), fx_rate, trim_scale(fx_fee)) FROM transactions"); saved != "3250000 1000 3250 1234" {
		t.Errorf("存成 %s", saved)
	}
	got = send(t, newDeps(s), "accounts", "u", fileBody(t, map[string]string{"帳戶名稱": "甲", "初始餘額": "-1,234.50"}, map[string]string{"帳戶名稱": "乙", "初始餘額": "1,2"}))
	if balance := testdb.One[string](t, s, "SELECT string_agg(name || trim_scale(initial_balance), ',') FROM accounts"); balance != "甲-1234.5" || !strings.Contains(text(got.Body), "「1,2」") {
		t.Errorf("帳戶存成 %s，回應 %v", balance, got.Body)
	}
}
