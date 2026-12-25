package recurring_test

import "testing"

// 審查 75：第一次其實存好、也入帳了。使用者把入帳的那一筆改成實際扣的 95 元，再回到表單只改備註重送。
// 金額沒有要改，他自己改過的 95 元不能被蓋回 100 元。
func TestReview75ResendKeepsAmountUserCorrected(t *testing.T) {
	st := newStation(t)
	st.resend(1, `"amount":100`, "true/true")
	st.process("u", "2")
	st.exec("UPDATE transactions SET amount = 95, twd_amount = 95, original_amount = 95, updated_at = updated_at + 5 WHERE date = '2026-12-22'")
	st.resend(2, `"amount":100,"note":"影音訂閱"`, "false/true")
	if got := st.column("SELECT twd_amount::text FROM transactions WHERE date = '2026-12-22'"); len(got) != 1 || got[0] != "95" {
		t.Errorf("使用者改過的金額變成 %q，應為 95", got)
	}
}
