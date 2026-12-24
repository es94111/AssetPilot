package imports

import (
	"encoding/json"
	"fmt"
	"maps"
	"math/rand/v2"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 每一筆的內容都不同，檔案任意拆成兩份依序匯入空帳本。內容、筆數與餘額要和原本相同，轉帳兩半分開也要接起來，
// 手續費和消費分在兩個檔案、甚至手續費先匯入，也不能多一筆或少一筆。最後匯入完整的檔案是 0 筆。
func TestEveryRowSplitFiles(t *testing.T) {
	t.Parallel()
	v := newTrip(t, testdb.New(t))
	r := rand.New(rand.NewPCG(632, 1))
	failed, early := 0, 0
	for n := range 120 {
		user, to := fmt.Sprint("s", n), fmt.Sprint("s", n, "-to")
		trickyLedger(v, r, user)
		testdb.Exec(t, v.s, "UPDATE transactions SET note = COALESCE((SELECT least(t.id, o.id) FROM transactions o WHERE o.id = t.linked_id), t.id) FROM transactions t WHERE t.id = transactions.id AND t.is_fx_fee = 0 AND t.user_id = $1", user)
		testdb.Exec(t, v.s, `UPDATE transactions SET amount = x.n, twd_amount = x.n, original_amount = x.n FROM (SELECT id, 1000 + row_number() OVER (ORDER BY id) AS n FROM transactions WHERE is_fx_fee = 1 AND user_id = $1) x WHERE x.id = transactions.id`, user)
		testdb.User(t, v.s, to)
		v.move(user, to, "accounts", "categories")
		rows := v.exportedRows(user)
		var files [2][]map[string]string
		for _, row := range rows {
			i := r.IntN(2)
			files[i] = append(files[i], row)
		}
		var problems []string
		before := map[string]storedRow{}
		for _, file := range files {
			v.importRows(to, file)
			after := storedRows(v, to)
			problems = append(problems, brokenRules(before, after)...)
			before = after
		}
		if !maps.Equal(withoutFeeLink(rows), withoutFeeLink(v.exportedRows(to))) || v.balances(user) != v.balances(to) {
			problems = append(problems, fmt.Sprintf("內容或餘額不同：%s → %s", v.balances(user), v.balances(to)))
		}
		const alone = "SELECT count(*) FROM transactions WHERE user_id = $1 AND type LIKE 'transfer%' AND linked_id = ''"
		if got := testdb.One[int](t, v.s, alone, to); got != 0 {
			problems = append(problems, fmt.Sprintf("%d 筆轉帳沒有接起來", got))
		}
		if again := v.importRows(to, rows); again != 0 || !maps.Equal(before, storedRows(v, to)) {
			problems = append(problems, fmt.Sprintf("再匯入完整的檔案多出 %d 筆，或改了帳本", again))
		}
		fees := "SELECT count(*) FROM transactions WHERE user_id = $1 AND is_fx_fee = 1"
		early += testdb.One[int](t, v.s, fees, user) - testdb.One[int](t, v.s, fees, to)
		if len(problems) > 0 {
			if failed++; failed <= 3 {
				t.Errorf("第 %d 本：\n%s", n, firstLines(problems))
			}
		}
	}
	t.Logf("120 本裡有 %d 本不同。手續費比消費早匯入、所以成為一般支出的有 %d 筆（已經決定的規則）", failed, early)
}

// 沒有開啟自動建立、帳戶名稱對不到時，照樣匯入但沒有帳戶。重複匯入是 0 筆，不會配到別的帳戶，也不改原有的交易。
// 沒有類型的檔案全部列為錯誤，一筆都不寫入。
func TestEveryRowUnknownNames(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	fill(t, v, `INSERT INTO accounts (id, user_id, name) VALUES ('a', 'to', '銀行')`,
		`INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, currency, fx_rate, date, category_id, account_id, transfer_to_account_id, linked_id) VALUES
			('lone', 'to', 'transfer_in', 100, 100, 100, 'TWD', '1', '2026-01-01', '', 'a', '', ''), ('buy', 'to', 'expense', 100, 100, 100, 'TWD', '1', '2026-01-01', '', 'a', '', '')`)
	row := func(kind, account, to string) map[string]string {
		return map[string]string{"日期": "2026-01-01", "類型": kind, "金額": "100", "帳戶": account, "轉入帳戶": to}
	}
	importAll := func(rows ...map[string]string) response {
		b, err := json.Marshal(map[string]any{"rows": rows, "autoCreate": false})
		if err != nil {
			t.Fatal(err)
		}
		return send(t, newDeps(v.s), "transactions", "to", string(b))
	}
	before := storedRows(v, "to")
	rows := []map[string]string{row("支出", "沒有這個", ""), row("轉出", "沒有甲", "沒有乙"), row("轉入", "沒有乙", "沒有甲"), row("轉出", "沒有丙", "沒有丁")}
	for i, want := range []float64{4, 0} {
		if got := importAll(rows...); got.Body["imported"] != want {
			t.Errorf("第 %d 次匯入 %v 筆，應為 %v", i+1, got.Body["imported"], want)
		}
	}
	after := storedRows(v, "to")
	if bad := brokenRules(before, after); len(bad) > 0 || after["lone"].Linked != "" {
		t.Errorf("%v；帳本原有的轉入連到 %q", bad, after["lone"].Linked)
	}
	if got := importAll(map[string]string{"日期": "2026-01-01", "金額": "100"}); got.Body["imported"] != 0.0 || len(got.Body["errors"].([]any)) != 1 {
		t.Errorf("沒有類型：%v", got.Body)
	}
}
