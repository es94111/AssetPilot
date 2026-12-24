package userdata_test

import (
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/userdata"
)

// 從資料庫結構列出備份裡每一張表的 *_id 欄位。之後新增欄位時，要決定它指向什麼，
// 列進 references 或 otherIDs，否則還原時就不會核對，能用來接到別人的資料。
func TestEveryReferenceIsChecked(t *testing.T) {
	t.Parallel()
	fresh, old := testdb.NewFresh(t), testdb.NewLegacy(t, 5) // 有些欄位只有其中一種結構才有
	tables := append(userdata.BundleTables(), "transaction_attachments")
	known := userdata.KnownIDs()
	const all = `SELECT table_name || '.' || column_name FROM information_schema.columns
		WHERE table_schema = 'public' AND column_name LIKE '%\_id' AND column_name <> 'user_id' ORDER BY 1`
	columns := append(query(t, fresh, all), query(t, old, all)...)
	for _, column := range columns {
		if table, _, _ := strings.Cut(column, "."); slices.Contains(tables, table) && !slices.Contains(known, column) {
			t.Errorf("%s 沒有列進 references 或 otherIDs", column)
		}
	}
	for _, column := range known { // 改名或移除後，清單也要跟著改
		if !slices.Contains(columns, column) {
			t.Errorf("%s 已經不存在", column)
		}
	}
	if problem := userdata.CheckRestoreOrder(); problem != "" {
		t.Error(problem)
	}
}

// strangers 建立甲與乙，乙每張表都有一列。
func strangers(t *testing.T) (*store.Store, *testapp.App) {
	t.Helper()
	s := testdb.New(t)
	fill(t, s, "yi")
	testapp.User(t, s, "jia", "")
	return s, testapp.New(t, s, testapp.Options{})
}

// 每一個指向其他資料的欄位都填乙的識別碼。能清空的清空，不能清空的略過整列。
// 固定收支與定期定額指向已刪除的分類或帳戶時照原樣保留，到期才會停下來請使用者處理。
func TestReferencesToOthers(t *testing.T) {
	t.Parallel()
	s, a := strangers(t)
	before := contents(t, s)
	code, got := restore(t, a, "jia", "", makeZip(t, entry{"manifest.json", manifest},
		entry{"data/categories.json", `[{"id":"c1","name":"x","type":"expense","parent_id":"categories-id-yi"},{"id":"c2","name":"子","type":"expense","parent_id":"c3"},{"id":"c3","name":"父","type":"expense","parent_id":""}]`},
		entry{"data/accounts.json", `[{"id":"a1","name":"x","linked_bank_id":"accounts-id-yi"},{"id":"a2","name":"卡","linked_bank_id":"a3"},{"id":"a3","name":"銀行"}]`},
		entry{"data/credit_card_repayment_summaries.json", `[
			{"id":"r1","date":"2026-01-01","from_account_id":"accounts-id-yi","from_account_name":"x","from_currency":"TWD","total_amount":1,"created_at":1,"updated_at":1},
			{"id":"r2","date":"2026-01-01","from_account_id":"long-gone","from_account_name":"已刪除的帳戶","from_currency":"TWD","total_amount":1,"created_at":1,"updated_at":1}]`},
		entry{"data/recurring.json", `[{"id":"p1","type":"expense","amount":1,"frequency":"monthly","category_id":"categories-id-yi","account_id":"accounts-id-yi"},
			{"id":"p2","type":"expense","amount":1,"frequency":"monthly","category_id":"gone","account_id":"gone-too"}]`},
		entry{"data/transactions.json", `[
			{"id":"t1","type":"expense","amount":1,"date":"2026-01-01","category_id":"categories-id-yi","account_id":"accounts-id-yi","transfer_to_account_id":"accounts-id-yi",
				"linked_id":"transactions-id-yi","source_recurring_id":"recurring-id-yi","repayment_summary_id":"credit_card_repayment_summaries-id-yi"},
			{"id":"t2","type":"transfer_out","amount":1,"date":"2026-01-01","category_id":"c1","account_id":"a1","transfer_to_account_id":"a2","linked_id":"t3","source_recurring_id":"p2","repayment_summary_id":"r2"},
			{"id":"t3","type":"transfer_in","amount":1,"date":"2026-01-01","account_id":"a2","linked_id":"t2","CATEGORY_ID":"categories-id-yi","Account_Id":"accounts-id-yi","unknown":[[1]]},
			{"id":"transactions-id-yi","type":"expense","amount":1,"date":"2026-01-01"}]`},
		entry{"data/transaction_tags.json", `[{"id":"g1","name":"x","created_at":1,"updated_at":1}]`},
		entry{"data/transaction_tag_links.json", `[{"transaction_id":"t1","tag_id":"transaction_tags-id-yi","created_at":1},{"transaction_id":"transactions-id-yi","tag_id":"g1","created_at":1},{"transaction_id":"t1","tag_id":"g1","created_at":1}]`},
		entry{"data/budgets.json", `[{"id":"b1","amount":1,"category_id":"categories-id-yi"},{"id":"b2","amount":1,"category_id":null},{"id":"b3","amount":1,"category_id":"c1"}]`},
		entry{"data/stocks.json", `[{"id":"s1","symbol":"1","name":"x","account_id":"accounts-id-yi"}]`},
		entry{"data/stock_dividends.json", `[{"id":"d1","stock_id":"stocks-id-yi","date":"2026-01-01"},{"id":"d2","stock_id":"s1","date":"2026-01-01","account_id":"accounts-id-yi"},{"id":"d3","date":"2026-01-01"}]`},
		entry{"data/stock_recurring.json", `[{"id":"q1","stock_id":"stocks-id-yi","frequency":"monthly"},{"id":"q2","stock_id":"s1","frequency":"monthly","account_id":"gone"},{"id":"q3","stock_id":"s1","frequency":"monthly","account_id":"accounts-id-yi"}]`},
		entry{"data/stock_transactions.json", `[
			{"id":"k1","stock_id":"stocks-id-yi","type":"buy","shares":1,"price":1,"date":"2026-01-01"},
			{"id":"k2","stock_id":"s1","type":"buy","shares":1,"price":1,"date":"2026-01-01","account_id":"accounts-id-yi","linked_dividend_id":"stock_dividends-id-yi","recurring_plan_id":"stock_recurring-id-yi"},
			{"id":"k3","stock_id":"s1","type":"buy","shares":1,"price":1,"date":"2026-01-01","account_id":"a1","linked_dividend_id":"d2","recurring_plan_id":"q2"}]`},
		entry{"data/transaction_attachments.json", `[{"id":"` + photoID + `","transaction_id":"transactions-id-yi"},{"id":"11111111111111111111111111111111","transaction_id":"../../../x"}]`},
		entry{"attachments/" + photoID, string(photo)}, entry{"attachments/11111111111111111111111111111111", string(photo)},
	))
	if code != 200 {
		t.Fatal(code, got)
	}
	gone, added := diff(before, contents(t, s))
	if len(gone) > 0 {
		t.Errorf("乙的資料改變：%q", gone)
	}
	for _, row := range added {
		if strings.Contains(row, "yi") {
			t.Errorf("還原的資料指向乙：%s", row)
		}
	}
	if !testdb.Legacy() { // 舊結構的股票沒有這一欄
		if got := testdb.One[string](t, s, "SELECT string_agg(id || '=' || account_id, ' ' ORDER BY id) FROM stocks WHERE user_id = 'jia'"); got != "s1=" {
			t.Errorf("股票的帳戶是 %s", got)
		}
	}
	for sql, want := range map[string]string{
		"SELECT string_agg(id || '=' || parent_id, ' ' ORDER BY id) FROM categories WHERE user_id = 'jia'":                                                                                                                                    "c1= c2=c3 c3=",
		"SELECT string_agg(id || '=' || linked_bank_id, ' ' ORDER BY id) FROM accounts WHERE user_id = 'jia'":                                                                                                                                 "a1= a2=a3 a3=",
		"SELECT string_agg(id || '=' || from_account_id, ' ' ORDER BY id) FROM credit_card_repayment_summaries WHERE user_id = 'jia'":                                                                                                         "r2=long-gone",
		"SELECT string_agg(id || '=' || COALESCE(category_id, '-') || COALESCE(account_id, '-'), ' ' ORDER BY id) FROM recurring WHERE user_id = 'jia'":                                                                                       "p2=gonegone-too",
		"SELECT string_agg(concat_ws(',', id, COALESCE(category_id, '-'), COALESCE(account_id, '-'), transfer_to_account_id, linked_id, source_recurring_id, repayment_summary_id), ' ' ORDER BY id) FROM transactions WHERE user_id = 'jia'": "t1,-,-,,,, t2,c1,a1,a2,t3,p2,r2 t3,-,a2,,t2,,",
		"SELECT string_agg(transaction_id || tag_id, ' ') FROM transaction_tag_links WHERE user_id = 'jia'":                                                                                                                                   "t1g1",
		"SELECT string_agg(id || COALESCE(category_id, '-'), ' ' ORDER BY id) FROM budgets WHERE user_id = 'jia'":                                                                                                                             "b2- b3c1",
		"SELECT string_agg(id || '=' || account_id, ' ' ORDER BY id) FROM stock_dividends WHERE user_id = 'jia'":                                                                                                                              "d2=",
		"SELECT string_agg(id || '=' || account_id, ' ' ORDER BY id) FROM stock_recurring WHERE user_id = 'jia'":                                                                                                                              "q2=gone",
		"SELECT string_agg(concat_ws(',', id, account_id, linked_dividend_id, recurring_plan_id), ' ' ORDER BY id) FROM stock_transactions WHERE user_id = 'jia'":                                                                             "k2,,, k3,a1,d2,q2",
		"SELECT count(*)::text FROM transaction_attachments WHERE user_id = 'jia'":                                                                                                                                                            "0",
	} {
		if got := testdb.One[string](t, s, sql); got != want {
			t.Errorf("%s\n得到 %s\n應為 %s", sql, got, want)
		}
	}
	if p := got.PerTable; p["stock_transactions"]["skipped"] != 1 || p["stock_dividends"]["skipped"] != 2 || p["recurring"]["skipped"] != 1 || p["stock_recurring"]["skipped"] != 2 || p["budgets"]["skipped"] != 1 || p["transaction_tag_links"]["skipped"] != 2 || p["transaction_attachments"]["skipped"] != 2 {
		t.Errorf("略過的筆數 %+v", p)
	}
}

// 資料庫原本就有、指向已刪除資料的列不能更動。還原只補資料，不修改既有的。
func TestRestoreLeavesExistingRows(t *testing.T) {
	t.Parallel()
	s, a := strangers(t)
	testdb.Exec(t, s, "INSERT INTO transactions (id, user_id, type, amount, date, linked_id) VALUES ('old', 'jia', 'expense', 1, '2026-01-01', 'long-gone')")
	if code, got := restore(t, a, "jia", "", makeZip(t, entry{"manifest.json", manifest}, entry{"data/transactions.json", `[{"id":"old","type":"expense","amount":2,"date":"2026-01-01","linked_id":""},{"id":"new","type":"expense","amount":2,"date":"2026-01-01","linked_id":"long-gone"}]`})); code != 200 {
		t.Fatal(code, got)
	}
	if got := testdb.One[string](t, s, "SELECT string_agg(id || amount || linked_id, ' ' ORDER BY id) FROM transactions WHERE user_id = 'jia'"); got != "new2 old1long-gone" {
		t.Error(got)
	}
}

// 欄位名稱是使用者可以控制的內容，不認得的一律忽略，其餘照常還原。
func TestUnknownColumnsAreIgnored(t *testing.T) {
	t.Parallel()
	s, a := strangers(t)
	code, got := restore(t, a, "jia", "", makeZip(t, entry{"manifest.json", manifest},
		entry{"data/accounts.json", `[{"id":"a1","name":"x","NAME":"y","note) VALUES ('1','2','3'); --":"x","a b":1,"missing":{"a":[1]},"USER_ID":"yi"}]`}))
	if code != 200 || got.PerTable["accounts"]["inserted"] != 1 {
		t.Fatal(code, got)
	}
	if got := testdb.One[string](t, s, "SELECT name || user_id FROM accounts WHERE id = 'a1'"); got != "xjia" {
		t.Error(got)
	}
}

// 正式站的交易多了一個 to_account_id，而且帳戶不可以是 NULL。這一欄沒有人使用，但匯出的備份裡有，
// 一樣不能接到別人的帳戶。沒有帳戶的交易、帳戶屬於別人的交易都要還原得回來。
func TestRestoreIntoLegacyDatabase(t *testing.T) {
	t.Parallel()
	s := testdb.NewLegacy(t, 5)
	testapp.User(t, s, "jia", "")
	testapp.User(t, s, "yi", "")
	testdb.Exec(t, s, "INSERT INTO accounts (id, user_id, name) VALUES ('yi-cash', 'yi', '乙的現金')")
	a := testapp.New(t, s, testapp.Options{})
	row := func(id, more string) string {
		return `{"id":"` + id + `","type":"expense","amount":1,"date":"2026-01-01","updated_at":1` + more + `}`
	}
	file := makeZip(t, entry{"manifest.json", manifest}, entry{"data/accounts.json", `[{"id":"cash","name":"現金"}]`}, entry{"data/transactions.json", "[" + strings.Join([]string{
		row("absent", ""), row("null", `,"account_id":null,"to_account_id":null`), row("empty", `,"account_id":""`),
		row("stolen", `,"account_id":"yi-cash","to_account_id":"yi-cash"`), row("own", `,"account_id":"cash","to_account_id":"cash"`),
	}, ",") + "]"})
	if code, got := restore(t, a, "jia", "", file); code != 200 || got.PerTable["transactions"]["inserted"] != 5 {
		t.Fatal(code, got)
	}
	const rows = "SELECT string_agg(concat_ws(',', id, account_id, COALESCE(to_account_id, '-')), ' ' ORDER BY id) FROM transactions"
	if got, want := testdb.One[string](t, s, rows), "absent,,- empty,,- null,,- own,cash,cash stolen,,-"; got != want {
		t.Errorf("得到 %s\n應為 %s", got, want)
	}
	// 自己匯出的完整備份，刪除之後還原得回來。
	before := testdb.One[string](t, s, "SELECT string_agg(to_jsonb(t)::text, ' ' ORDER BY id) FROM transactions t")
	file = a.Do("jia", "GET", bundlePath, nil).Body.Bytes()
	testdb.Exec(t, s, "DELETE FROM transactions")
	if code, got := restore(t, a, "jia", "", file); code != 200 {
		t.Fatal(code, got)
	}
	if after := testdb.One[string](t, s, "SELECT string_agg(to_jsonb(t)::text, ' ' ORDER BY id) FROM transactions t"); after != before {
		t.Errorf("還原後 %s\n原本是 %s", after, before)
	}
}
