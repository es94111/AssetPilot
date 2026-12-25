package recurring_test

import (
	"fmt"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func (st *station) cell(sql string) string {
	st.t.Helper()
	return testdb.One[string](st.t, st.s, sql)
}

// 9.99 美元存好、讀回、入帳都還是 9.99，台幣仍是整數。改備註再存一次也不變。
func TestOriginalAmountKept(t *testing.T) {
	t.Parallel()
	st := start(t, testdb.New(t), "")
	st.person("u", "Asia/Taipei")
	for i, c := range []struct{ amount, currency, rate, twd string }{
		{"9.99", "USD", "31", "310"},
		{"0.05", "USD", "32.123456", "2"},
		{"1234.56", "USD", "31.98765432", "39491"},
		{"1005.55", "JPY", "0.2134", "215"}, // 匯率小於 1 時，台幣只留兩位小數還是換不回來
		{"99999", "KRW", "0.02345678", "2346"},
		{"280", "TWD", "1", "280"},
	} {
		body := fmt.Sprintf(`"type":"expense","amount":%s,"currency":"%s","fxRate":%s,"accountId":"u-cash","frequency":"yearly","startDate":"2026-12-23"`, c.amount, c.currency, c.rate)
		id := created(t, st.send("u", "POST", api, "{"+body+"}"))
		st.want("u", "PUT", api+"/"+id, "{"+body+`,"note":"改過"}`, 200, `{"ok":true}`)
		list := st.send("u", "GET", api, "").Body.String()
		if want := fmt.Sprintf(`"amount":%s,"originalAmount":%s,`, c.twd, c.amount); !strings.Contains(list, want) {
			t.Errorf("清單沒有 %s：%s", want, list)
		}
		st.process("u", "1")
		if got := st.cell("SELECT concat_ws(' ', amount, twd_amount, original_amount, currency) FROM transactions WHERE is_fx_fee = 0 AND source_recurring_id = '" + id + "'"); got != fmt.Sprintf("%s %s %s %s", c.twd, c.twd, c.amount, c.currency) {
			t.Errorf("第 %d 筆入帳成 %s", i, got)
		}
		st.want("u", "DELETE", api+"/"+id, "", 200, `{"ok":true}`)
	}
}

// 以前存的台幣整數照舊，入帳過的交易不變，之後入帳的金額也和以前相同。
func TestStoredTWDUnchanged(t *testing.T) {
	t.Parallel()
	st := start(t, testdb.New(t), "")
	st.person("u", "Asia/Taipei")
	st.rule("u", "old", "daily", "2026-12-22", "amount = 310, currency = 'USD', fx_rate = '31', last_generated = '2026-12-22', account_id = 'u-card', category_id = 'u-food'")
	st.exec(`INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, currency, fx_rate, date, account_id, source_recurring_id, scheduled_date, created_at, updated_at)
		VALUES ('before', 'u', 'expense', 310, 310, 10, 'USD', '31', '2026-12-22', 'u-card', 'old', '2026-12-22', 1, 1)`)
	before := st.cell("SELECT to_jsonb(t)::text FROM transactions t WHERE id = 'before'")
	if list := st.send("u", "GET", api, "").Body.String(); !strings.Contains(list, `"amount":310,"originalAmount":10,`) {
		t.Error(list)
	}
	st.process("u", "1")
	if got := st.cell("SELECT concat_ws(' ', amount, twd_amount, original_amount, fx_rate) FROM transactions WHERE date = '2026-12-23'"); got != "310 310 10 31" {
		t.Errorf("入帳成 %s", got)
	}
	st.want("u", "PUT", api+"/old", `{"amount":9.99,"currency":"USD","fxRate":31,"accountId":"u-card","categoryId":"u-food","frequency":"daily","startDate":"2026-12-22"}`, 200, `{"ok":true}`)
	if got := st.cell("SELECT to_jsonb(t)::text FROM transactions t WHERE id = 'before'"); got != before {
		t.Errorf("改固定收支動到已經入帳的交易\n%s\n%s", before, got)
	}
	if got := st.cell("SELECT concat_ws(' ', amount, original_amount) FROM transactions WHERE date = '2026-12-23'"); got != "310 10" {
		t.Errorf("已經入帳的變成 %s", got)
	}
}
