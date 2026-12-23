package imports

import (
	"fmt"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 這個檔案把資料匯出成 CSV，再照網頁的方式匯入空帳本，內容要和原本相同。

// 各種備註的內容都不變。開頭與結尾的空白由網頁去掉，不在這裡。
func TestNotesSurvive(t *testing.T) {
	notes := map[string]string{
		"負數": "-5", "小數負數": "-1.50", "科學記號": "-1e5", "加號": "+886", "公式": `=HYPERLINK("http://x","y")`, "帳號": "@evan", "減號文字": "-- 備註",
		"逗號": "a,b", "引號": `他說 "好"`, "只有引號": `"`, "引號逗號": `",",`, "換行": "第一行\n第二行", "空行": "a\n\nb", "表情": "👨‍👩‍👧 🇹🇼", "全形": "（全形）＝１２３，", "零": "0",
		"像陣列": "[]", "單引號": "'70s", "單引號結尾": "it's", "超長": strings.Repeat("長😀\"", 9000), "反斜線": `\n \t C:\`, "分隔線": "a|b;c\tb",
		"單引號公式": "'=1+1", "單引號減號": "'-5", "兩個單引號": "''=1+1",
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
