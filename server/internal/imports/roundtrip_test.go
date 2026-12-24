package imports

import (
	"fmt"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/transactions"
)

// 這個檔案把資料匯出成 CSV，再照網頁的方式匯入空帳本，內容要和原本相同。

// 各種備註的內容都不變。開頭與結尾的空白由網頁去掉，不在這裡。
func TestNotesSurvive(t *testing.T) {
	notes := map[string]string{
		"負數": "-5", "小數負數": "-1.50", "科學記號": "-1e5", "加號": "+886", "公式": `=HYPERLINK("http://x","y")`, "帳號": "@evan", "減號文字": "-- 備註",
		"逗號": "a,b", "引號": `他說 "好"`, "只有引號": `"`, "引號逗號": `",",`, "換行": "第一行\n第二行", "空行": "a\n\nb", "表情": "👨‍👩‍👧 🇹🇼", "全形": "（全形）＝１２３，", "零": "0",
		"像陣列": "[]", "單引號": "'70s", "單引號結尾": "it's", "超長": strings.Repeat("長😀\"", 9000), "反斜線": `\n \t C:\`, "分隔線": "a|b;c\tb",
		"單引號公式": "'=1+1", "單引號減號": "'-5", "兩個單引號": "''=1+1", "Tab 公式": "\t=1+1", "換行公式": "\n=1+1", "單引號 Tab 公式": "'\t@x",
	}
	s := testdb.New(t)
	testdb.User(t, s, "from")
	testdb.User(t, s, "to")
	i := 0
	for _, note := range notes {
		i++
		testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, currency, fx_rate, date, category_id, account_id, note)
			VALUES ($1, 'from', 'expense', $2, $2, $2, 'TWD', '1', '2026-01-01', '', '', $3)`, fmt.Sprint("n", i), i, note)
	}
	newTrip(t, s).move("from", "to", "transactions")
	for name, note := range notes {
		t.Run(name, func(t *testing.T) {
			got := testdb.One[string](t, s, `SELECT COALESCE((SELECT n.note FROM transactions n JOIN transactions o ON o.amount = n.amount AND o.user_id = 'from'
				WHERE n.user_id = 'to' AND o.note = $1), '（沒有匯入）')`, note)
			if got != note {
				t.Errorf("原本 %.60q，匯入後 %.60q", note, got)
			}
		})
	}
}

// 信用卡排在連結的銀行前面時，連結仍要保留，否則這張卡不會出現在還款清單。
func TestLinkedBankSurvives(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	fill(t, v, `INSERT INTO accounts (id, user_id, name, category, account_type, currency, initial_balance, linked_bank_id, overseas_fee_rate, created_at, sort_order) VALUES
		('c', 'from', 'A 信用卡', 'credit_card', '信用卡', 'TWD', -12.5, 'b', 1.5, '2026-01-01', 0), ('b', 'from', 'B 銀行', 'bank', '銀行', 'TWD', 100, NULL, NULL, '2026-01-01', 0)`)
	v.move("from", "to", "accounts")
	v.same("帳戶", `SELECT string_agg(concat_ws('|', a.name, a.category, trim_scale(a.initial_balance), trim_scale(a.overseas_fee_rate), '連結', b.name), ', ' ORDER BY a.name)
		FROM accounts a LEFT JOIN accounts b ON b.id = a.linked_bank_id WHERE a.user_id = $1`)
}

// 停用的帳戶仍然停用，結帳日不變。
func TestAccountStateSurvives(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	fill(t, v, `INSERT INTO accounts (id, user_id, name, category, account_type, currency, is_active, statement_closing_day, created_at) VALUES
		('c', 'from', '舊卡', 'credit_card', '信用卡', 'TWD', 0, 15, '2026-01-01')`)
	v.move("from", "to", "accounts")
	v.same("啟用與結帳日", "SELECT string_agg(concat_ws('|', name, is_active, statement_closing_day), ', ') FROM accounts WHERE user_id = $1")
}

// 舊檔案沒有「停用」與「結帳日」，照樣匯入。看不懂的結帳日算錯誤。
func TestAccountColumnsAreOptional(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	got := send(t, newDeps(s), "accounts", "u", `{"rows":[{"帳戶名稱":"舊檔案"},{"帳戶名稱":"卡","停用":"是","結帳日":"31"},{"帳戶名稱":"壞","結帳日":"32"},{"name":"英文","inactive":"否","statementClosingDay":5}]}`)
	if want := `[{"reason":"結帳日須為 1~31","row":4}]`; text(got.Body["errors"]) != want {
		t.Errorf("錯誤是 %s，應為 %s", text(got.Body["errors"]), want)
	}
	if rows := testdb.One[string](t, s, "SELECT string_agg(concat_ws(' ', name, is_active, statement_closing_day), ', ' ORDER BY name COLLATE \"C\") FROM accounts"); rows != "卡 0 31, 舊檔案 1, 英文 1 5" {
		t.Errorf("帳戶是 %s", rows)
	}
}

const categoryTree = `SELECT string_agg(concat_ws('>', c.type, p.name, c.name), ', ' ORDER BY c.type, COALESCE(p.name, ''), c.name) FROM categories c LEFT JOIN categories p ON p.id = c.parent_id WHERE c.user_id = $1`

// 不同父分類底下可以有同名的子分類，子分類也可以和父分類同名。交易要掛回原本的那一個。
func TestSameNameCategoriesSurvive(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	fill(t, v, `INSERT INTO categories (id, user_id, name, type, color, parent_id, sort_order) VALUES
		('p1', 'from', '餐飲', 'expense', '#111111', '', 1), ('p2', 'from', '交通', 'expense', '#222222', '', 2),
		('c1', 'from', '其他', 'expense', '#333333', 'p1', 3), ('c2', 'from', '其他', 'expense', '#444444', 'p2', 4), ('c3', 'from', '餐飲', 'expense', '#555555', 'p1', 5)`,
		`INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, date, category_id, account_id, note) VALUES
		('a', 'from', 'expense', 1, 1, 1, '2026-01-01', 'c1', '', ''), ('b', 'from', 'expense', 2, 2, 2, '2026-01-01', 'c2', '', ''), ('c', 'from', 'expense', 3, 3, 3, '2026-01-01', 'c3', '', '')`)
	v.move("from", "to", "categories")
	v.same("只匯入分類", categoryTree)
	v.move("from", "to", "transactions")
	v.same("交易的分類", `SELECT string_agg(concat_ws('|', trim_scale(t.amount), p.name, c.name), ', ' ORDER BY t.amount) FROM transactions t LEFT JOIN categories c ON c.id = t.category_id LEFT JOIN categories p ON p.id = c.parent_id WHERE t.user_id = $1`)
}

// 收入與支出可以有同名的父分類與子分類，交易只能掛在類型相同的分類。
func TestCategoryTypeIsRespected(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	fill(t, v, `INSERT INTO categories (id, user_id, name, type, color, parent_id, sort_order) VALUES
		('p1', 'from', '其他', 'expense', '#111111', '', 1), ('c1', 'from', '雜項', 'expense', '#111111', 'p1', 2),
		('p2', 'from', '其他', 'income', '#111111', '', 3), ('c2', 'from', '雜項', 'income', '#111111', 'p2', 4)`,
		`INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, date, category_id, account_id, note) VALUES
		('e', 'from', 'expense', 1, 1, 1, '2026-01-01', 'c1', '', ''), ('i', 'from', 'income', 2, 2, 2, '2026-01-01', 'c2', '', '')`)
	v.move("from", "to", "categories", "transactions")
	v.same("交易與分類的類型", `SELECT string_agg(concat_ws('|', t.type, c.type, c.name), ', ' ORDER BY t.amount) FROM transactions t LEFT JOIN categories c ON c.id = t.category_id WHERE t.user_id = $1`)
}

// 舊版匯入不看收支類型，帳本裡可能有收入掛在支出的分類。匯入原本的帳本時仍要認得，不能再寫一次，也不多建立分類。
func TestMismatchedCategoryIsNotImportedAgain(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	fill(t, v, `INSERT INTO categories (id, user_id, name, type, color, parent_id) VALUES ('c', 'from', '其他', 'expense', '#111111', '')`,
		`INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, date, category_id, account_id, note) VALUES ('i', 'from', 'income', 2, 2, 2, '2026-01-01', 'c', '', '')`)
	if got := v.move("from", "from", "transactions"); got[0].Body["imported"] != 0.0 || text(got[0].Body["created"]) != `{"accounts":[],"categories":[]}` {
		t.Errorf("得到 %v", got[0].Body)
	}
}

// 只匯入交易時，「餐飲 > 午餐」要建立兩層。只建立一層的話，之後編輯這筆交易會因為不能直接掛在父分類底下而存不了。
func TestAutoCreatedCategoryLevels(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	fill(t, v, `INSERT INTO categories (id, user_id, name, type, color, parent_id) VALUES ('p', 'from', '餐飲', 'expense', '#111111', ''), ('c', 'from', '午餐', 'expense', '#111111', 'p')`,
		`INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, date, category_id, account_id, note) VALUES ('a', 'from', 'expense', 1, 1, 1, '2026-01-01', 'c', '', '')`)
	v.move("from", "to", "transactions")
	v.same("分類", categoryTree)
}

const fourAccounts = `INSERT INTO accounts (id, user_id, name, category, account_type, currency, created_at, sort_order) VALUES
	('a', 'from', '甲', 'bank', '銀行', 'TWD', '2026-01-01', 1), ('b', 'from', '乙', 'bank', '銀行', 'TWD', '2026-01-01', 2),
	('c', 'from', '丙', 'bank', '銀行', 'TWD', '2026-01-01', 3), ('d', 'from', '丁', 'bank', '銀行', 'TWD', '2026-01-01', 4)`

const countAndSum = `SELECT count(*) || ' 筆 ' || COALESCE(trim_scale(sum(amount)), 0) || ' 元' FROM transactions WHERE user_id = $1`

// 同一天買了兩杯一樣的咖啡，兩筆都要匯入。
func TestIdenticalTransactionsSurvive(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	fill(t, v, `INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, date, category_id, account_id, note)
		SELECT 'c' || n, 'from', 'expense', 60, 60, 60, '2026-01-01', '', '', '咖啡' FROM generate_series(1, 2) n`)
	v.move("from", "to", "transactions")
	v.same("咖啡", countAndSum)
}

// 同一天兩筆國外消費的手續費相同時，兩筆手續費都要匯入，帳戶餘額才會正確。
func TestEqualFeesSurvive(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	fill(t, v, fourAccounts, `INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, currency, fx_rate, date, category_id, account_id, linked_id, is_fx_fee, note) VALUES
		('m1', 'from', 'expense', 320, 320, 10, 'USD', '32', '2026-01-01', '', 'a', 'f1', 0, '訂閱一'), ('f1', 'from', 'expense', 5, 5, 5, 'TWD', '1', '2026-01-01', '', 'a', 'm1', 1, '國外刷卡手續費'),
		('m2', 'from', 'expense', 330, 330, 10.31, 'USD', '32', '2026-01-01', '', 'a', 'f2', 0, '訂閱二'), ('f2', 'from', 'expense', 5, 5, 5, 'TWD', '1', '2026-01-01', '', 'a', 'm2', 1, '國外刷卡手續費')`)
	v.move("from", "to", "accounts", "transactions")
	v.same("總額", countAndSum)
}

// 檔案裡的次數要扣掉帳本已經有的，重複匯入同一份檔案是 0 筆。
func TestImportCountsDuplicates(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	rows := func(n int, note string) string {
		return `{"rows":[` + strings.TrimSuffix(strings.Repeat(`{"date":"2026-01-01","type":"支出","amount":60,"note":"`+note+`"},`, n), ",") + `]}`
	}
	for i, c := range []struct {
		body              string
		imported, skipped float64
	}{{rows(1, "咖啡"), 1, 0}, {rows(3, "咖啡"), 2, 1}, {rows(3, "咖啡"), 0, 3}, {rows(2, "  咖啡 "), 0, 2}, {rows(2, "茶"), 2, 0}} {
		if got := send(t, newDeps(s), "transactions", "u", c.body); got.Body["imported"] != c.imported || got.Body["skipped"] != c.skipped {
			t.Errorf("第 %d 次匯入得到 %v，應新增 %v、略過 %v", i+1, got.Body, c.imported, c.skipped)
		}
	}
}

// 匯入原本的帳本是 0 筆，即使有同名的帳戶與分類、已經刪除的分類與帳戶，或備註前後有空白。
func TestImportIntoSameLedgerAddsNothing(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	fill(t, v, fourAccounts, `INSERT INTO accounts (id, user_id, name) VALUES ('a2', 'from', '甲')`,
		`INSERT INTO categories (id, user_id, name, type, parent_id) VALUES ('p', 'from', '餐飲', 'expense', ''), ('x1', 'from', '午餐', 'expense', 'p'), ('x2', 'from', '午餐', 'expense', 'p')`,
		`INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, date, category_id, account_id, note)
			SELECT 't' || n, 'from', 'expense', 60, 60, 60, '2026-01-01', (ARRAY['x1', 'x2', 'gone', NULL])[n % 4 + 1], (ARRAY['a', 'a2', 'gone'])[n % 3 + 1], (ARRAY[' 咖啡 ', E'一\r\n二', '咖啡'])[n % 3 + 1] FROM generate_series(1, 24) n`)
	for range 2 {
		if got := v.move("from", "from", "transactions"); got[0].Body["imported"] != 0.0 || got[0].Body["skipped"] != 24.0 {
			t.Errorf("得到 %v", got[0].Body)
		}
	}
}

// 帳本裡已經有甲轉乙，檔案有同一天同金額的甲轉丙與甲轉乙：略過甲轉乙，寫入甲轉丙。
func TestExistingTransferIsRecognizedByAccount(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	fill(t, v, fourAccounts, `INSERT INTO transactions (id, user_id, type, amount, twd_amount, date, account_id, transfer_to_account_id, note) VALUES ('o', 'from', 'transfer_out', 100, 100, '2026-01-01', 'a', 'b', '')`)
	send(t, newDeps(v.s), "transactions", "from", `{"rows":[{"date":"2026-01-01","type":"轉出","amount":100,"account":"甲","transferToAccount":"丙"},{"date":"2026-01-01","type":"轉出","amount":100,"account":"甲","transferToAccount":"乙"}]}`)
	if got := testdb.One[string](t, v.s, `SELECT string_agg(transfer_to_account_id, ',' ORDER BY transfer_to_account_id) FROM transactions`); got != "b,c" {
		t.Errorf("轉到 %s，應為 b,c", got)
	}
}

// 同一天、同金額的兩組轉帳要依帳戶配對。配錯之後刪除其中一筆，會刪掉另一組轉帳的一半，兩個帳戶的餘額都會錯。
func TestTransferPairsByAccount(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	const columns = `INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, date, category_id, account_id, transfer_to_account_id, linked_id, note, created_at) VALUES`
	fill(t, v, fourAccounts,
		columns+`('o1', 'from', 'transfer_out', 100, 100, 100, '2026-01-01', '', 'a', 'b', 'i1', '轉帳', 1), ('i1', 'from', 'transfer_in', 100, 100, 100, '2026-01-01', '', 'b', 'a', 'o1', '轉帳', 4),
			('o2', 'from', 'transfer_out', 100, 100, 100, '2026-01-01', '', 'c', 'd', 'i2', '轉帳', 2), ('i2', 'from', 'transfer_in', 100, 100, 100, '2026-01-01', '', 'd', 'c', 'o2', '轉帳', 3)`)
	v.move("from", "to", "accounts", "transactions")
	v.same("轉帳的兩端", `SELECT string_agg(a.name || '→' || b.name, ', ' ORDER BY a.name) FROM transactions o JOIN transactions i ON i.id = o.linked_id
		JOIN accounts a ON a.id = o.account_id JOIN accounts b ON b.id = i.account_id WHERE o.user_id = $1 AND o.type = 'transfer_out'`)
}

// 轉帳的配對。每一列是「類型 帳戶 轉入帳戶」，- 代表檔案沒有寫。old 是已經在帳本裡、還沒連結的，寫法相同。
func TestTransferPairs(t *testing.T) {
	d := newDeps(testdb.New(t))
	for i, c := range []struct {
		name       string
		old, rows  []string
		want       string // 轉出→轉入的備註，備註是列的順序，o 開頭的在帳本裡
		unpaired   int
		autoCreate bool
	}{
		{"舊檔案沒有帳戶，依先後", nil, []string{"轉出 - -", "轉入 - -", "轉入 - -", "轉出 - -"}, "0→1, 3→2", 0, false},
		{"只寫其中一個帳戶", nil, []string{"轉出 甲 乙", "轉入 丙 -", "轉入 乙 -"}, "0→2", 1, false},
		{"帳戶不同就不配對", nil, []string{"轉出 甲 乙", "轉入 丙 甲"}, "", 2, false},
		{"寫清楚的先配", nil, []string{"轉出 甲 -", "轉出 甲 乙", "轉入 乙 甲", "轉入 丙 甲"}, "0→3, 1→2", 0, false},
		{"找不到的帳戶用名稱比對", nil, []string{"轉出 甲 新的", "轉出 甲 另一個", "轉入 另一個 甲", "轉入 新的 甲"}, "0→3, 1→2", 0, false},
		{"自動建立帳戶", nil, []string{"轉出 甲 新的", "轉出 甲 另一個", "轉入 另一個 甲", "轉入 新的 甲"}, "0→3, 1→2", 0, true},
		{"轉入已經在帳本裡", []string{"轉入 丙 甲", "轉入 乙 甲"}, []string{"轉出 甲 乙"}, "0→o1", 0, false},
		{"轉出已經在帳本裡，檔案有完整的一組", []string{"轉出 甲 乙"}, []string{"轉出 甲 乙", "轉入 乙 甲"}, "o0→1", 0, false},
		{"帳本裡的帳戶不同", []string{"轉入 丙 甲"}, []string{"轉出 甲 乙"}, "", 1, false},
		{"不動帳本裡原本沒有連結的兩筆", []string{"轉出 甲 乙", "轉入 乙 甲"}, []string{"轉出 丙 丁"}, "", 1, false},
	} {
		t.Run(c.name, func(t *testing.T) {
			user := fmt.Sprint("u", i)
			testdb.User(t, d.Store, user)
			testdb.Exec(t, d.Store, `INSERT INTO accounts (id, user_id, name) SELECT $1 || n, $1, n FROM unnest(ARRAY['甲', '乙', '丙', '丁']) n`, user)
			parse := func(row string) (kind, from, to string) {
				f := strings.Split(strings.ReplaceAll(row, "-", ""), " ")
				return f[0], f[1], f[2]
			}
			for n, row := range c.old {
				kind, from, to := parse(row)
				testdb.Exec(t, d.Store, `INSERT INTO transactions (id, user_id, type, amount, date, account_id, transfer_to_account_id, note, linked_id, created_at) VALUES ($1 || $2, $1, $3, 100, '2026-01-01', $1 || $4, $1 || $5, 'o' || $2, '', $6)`,
					user, fmt.Sprint(n), map[string]string{"轉出": "transfer_out", "轉入": "transfer_in"}[kind], from, to, n)
			}
			var rows []map[string]any
			for n, row := range c.rows {
				kind, from, to := parse(row)
				note := fmt.Sprint(n)
				if len(c.old) > 0 && c.old[0] == row {
					note = "o0" // 內容相同，會略過
				}
				rows = append(rows, map[string]any{"date": "2026-01-01", "type": kind, "amount": 100, "account": from, "transferToAccount": to, "note": note})
			}
			got := send(t, d, "transactions", user, text(map[string]any{"rows": rows, "autoCreate": c.autoCreate}))
			warnings, _ := got.Body["warnings"].([]any)
			pairs := testdb.One[string](t, d.Store, `SELECT COALESCE(string_agg(o.note || '→' || i.note, ', ' ORDER BY o.note), '') FROM transactions o JOIN transactions i ON i.id = o.linked_id AND i.linked_id = o.id WHERE o.user_id = $1 AND o.type = 'transfer_out'`, user)
			if pairs != c.want || len(warnings) != c.unpaired {
				t.Errorf("配對成 %q、%d 筆沒有配對，應為 %q、%d 筆", pairs, len(warnings), c.want, c.unpaired)
			}
		})
	}
}

// 國外刷卡手續費匯入後仍然和原交易連結，否則改日期、刪除原交易時手續費會留下，標籤統計也會把它算進去。
func TestFeeLinkSurvives(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	fill(t, v, fourAccounts, `INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, currency, fx_rate, date, category_id, account_id, linked_id, is_fx_fee, note, created_at) VALUES
		('m', 'from', 'expense', 3200, 3200, 100, 'USD', '32', '2026-01-01', '', 'a', 'f', 0, '書', 1), ('f', 'from', 'expense', 48, 48, 48, 'TWD', '1', '2026-01-01', '', 'a', 'm', 1, '國外刷卡手續費', 2)`)
	v.move("from", "to", "accounts", "transactions")
	v.same("金額", countAndSum)
	v.same("手續費", `SELECT string_agg(concat_ws('|', trim_scale(t.amount), t.is_fx_fee, trim_scale(o.amount)), ', ' ORDER BY t.amount) FROM transactions t LEFT JOIN transactions o ON o.id = t.linked_id WHERE t.user_id = $1`)
	if got := v.move("from", "to", "transactions"); got[0].Body["imported"] != 0.0 {
		t.Errorf("再匯入一次得到 %v", got[0].Body)
	}
}

// 匯入之後修改原交易，手續費跟著改，不會變成兩筆。刪除原交易時手續費也一起刪除。
func TestImportedFeeFollowsPurchase(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	fill(t, v, fourAccounts, `UPDATE accounts SET category = 'credit_card', account_type = '信用卡', overseas_fee_rate = 1.5 WHERE id = 'a'`,
		`INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, currency, fx_rate, date, category_id, account_id, linked_id, is_fx_fee, note, created_at) VALUES
		('m', 'from', 'expense', 3200, 3200, 100, 'USD', '32', '2026-01-01', '', 'a', 'f', 0, '書', 1), ('f', 'from', 'expense', 48, 48, 48, 'TWD', '1', '2026-01-01', '', 'a', 'm', 1, '國外刷卡手續費', 2)`)
	v.move("from", "to", "accounts", "transactions")
	id := testdb.One[string](t, v.s, "SELECT id FROM transactions WHERE user_id = 'to' AND note = '書'")
	card := testdb.One[string](t, v.s, "SELECT id FROM accounts WHERE user_id = 'to' AND name = '甲'")
	a := testapi.New(t, v.s, transactions.Register)
	updated := testdb.One[int64](t, v.s, "SELECT updated_at FROM transactions WHERE id = $1", id)
	body := fmt.Sprintf(`{"type":"expense","accountId":%q,"currency":"USD","amount":200,"fxRate":32,"fxFee":96,"date":"2026-01-02","note":"書","expectedUpdatedAt":%d}`, card, updated)
	if w := a.Do("to", "PUT", "/api/transactions/"+id, body); w.Code != 200 {
		t.Fatal(w.Code, w.Body)
	}
	const all = `SELECT COALESCE(string_agg(concat_ws(' ', date, trim_scale(amount), is_fx_fee), ', ' ORDER BY is_fx_fee), '') FROM transactions WHERE user_id = 'to'`
	if got := testdb.One[string](t, v.s, all); got != "2026-01-02 6400 0, 2026-01-02 96 1" {
		t.Errorf("修改後是 %s", got)
	}
	if w := a.Do("to", "DELETE", "/api/transactions/"+id, ""); w.Code != 200 {
		t.Fatal(w.Code, w.Body)
	}
	if got := testdb.One[string](t, v.s, all); got != "" {
		t.Errorf("刪除後還留下 %s", got)
	}
}

// 手續費接回哪一筆。接不上的照舊當成一般支出，金額不變。
func TestFeeMatching(t *testing.T) {
	d := newDeps(testdb.New(t))
	const buy = `{"date":"2026-01-01","type":"支出","amount":%d,"currency":"USD","originalAmount":%d,"fxRate":"32","account":"卡","note":"%s"%s}`
	const fee = `{"date":"%s","type":"支出","amount":%d,"account":"%s","note":"手續費%d","手續費原交易":"%s","標籤":"旅行"}`
	for i, c := range []struct {
		name string
		rows []string
		want string // 手續費→原交易
	}{
		{"依原幣金額", []string{fmt.Sprintf(buy, 320, 10, "甲", ""), fmt.Sprintf(buy, 640, 20, "乙", ""), fmt.Sprintf(fee, "2026-01-01", 5, "卡", 1, "usd 20.00")}, "手續費1→乙"},
		{"只寫是，而且只有一筆國外消費", []string{fmt.Sprintf(fee, "2026-01-01", 5, "卡", 1, "是"), fmt.Sprintf(buy, 320, 10, "甲", "")}, "手續費1→甲"},
		{"只寫是，有兩筆就不猜", []string{fmt.Sprintf(buy, 320, 10, "甲", ""), fmt.Sprintf(buy, 640, 20, "乙", ""), fmt.Sprintf(fee, "2026-01-01", 5, "卡", 1, "是")}, ""},
		{"只寫是，匯兌手續費相符", []string{fmt.Sprintf(buy, 320, 10, "甲", ""), fmt.Sprintf(buy, 640, 20, "乙", `,"fxFee":5`), fmt.Sprintf(fee, "2026-01-01", 5, "卡", 1, "是")}, "手續費1→乙"},
		{"金額不符", []string{fmt.Sprintf(buy, 320, 10, "甲", `,"fxFee":6`), fmt.Sprintf(fee, "2026-01-01", 5, "卡", 1, "USD 10")}, ""},
		{"日期不同", []string{fmt.Sprintf(buy, 320, 10, "甲", ""), fmt.Sprintf(fee, "2026-01-02", 5, "卡", 1, "USD 10")}, ""},
		{"帳戶不同", []string{fmt.Sprintf(buy, 320, 10, "甲", ""), fmt.Sprintf(fee, "2026-01-01", 5, "錢包", 1, "USD 10")}, ""},
		{"看不懂的內容", []string{fmt.Sprintf(buy, 320, 10, "甲", ""), fmt.Sprintf(fee, "2026-01-01", 5, "卡", 1, "亂寫 abc")}, ""},
		{"一筆消費只能有一筆手續費", []string{fmt.Sprintf(buy, 320, 10, "甲", ""), fmt.Sprintf(fee, "2026-01-01", 5, "卡", 1, "USD 10"), fmt.Sprintf(fee, "2026-01-01", 5, "卡", 2, "USD 10")}, "手續費1→甲"},
	} {
		t.Run(c.name, func(t *testing.T) {
			// 分兩次匯入時，原交易已經在帳本裡，結果要相同。
			for _, parts := range [][]string{{strings.Join(c.rows, ",")}, c.rows} {
				user := fmt.Sprint("u", i, "-", len(parts))
				testdb.User(t, d.Store, user)
				if len(parts) > 1 && strings.Contains(parts[0], "手續費") {
					parts = []string{parts[1], parts[0]}
				}
				for _, rows := range parts {
					if got := send(t, d, "transactions", user, `{"autoCreate":true,"rows":[`+rows+`]}`); got.Body["imported"] == 0.0 {
						t.Fatal(got)
					}
				}
				got := testdb.One[string](t, d.Store, `SELECT COALESCE(string_agg(f.note || '→' || m.note, ', ' ORDER BY f.note), '') FROM transactions f JOIN transactions m ON m.id = f.linked_id AND m.linked_id = f.id WHERE f.user_id = $1 AND f.is_fx_fee = 1`, user)
				if got != c.want {
					t.Errorf("分 %d 次匯入，接成 %q，應為 %q", len(parts), got, c.want)
				}
				if n := testdb.One[int](t, d.Store, "SELECT count(*) FROM transactions f JOIN transaction_tag_links l ON l.transaction_id = f.id WHERE f.user_id = $1 AND f.is_fx_fee = 1", user); n != 0 {
					t.Error("手續費不能有標籤")
				}
			}
		})
	}
}
