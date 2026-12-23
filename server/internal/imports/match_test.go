package imports

import (
	"encoding/json"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func fileBody(t *testing.T, rows ...map[string]string) string {
	t.Helper()
	b, err := json.Marshal(map[string]any{"rows": rows, "autoCreate": true})
	if err != nil {
		t.Fatal(err)
	}
	return string(b)
}

// 清單上全選再批次改分類時，轉帳也會寫入 category_id。匯出檔有分類，匯入時轉帳卻不看分類，
// 判斷重複就對不上。同一份檔案匯入原本的帳本是 0 筆，餘額不變。
func TestTransferWithCategoryIsNotDoubled(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	fill(t, v,
		`INSERT INTO accounts (id, user_id, name, initial_balance) VALUES ('a', 'from', '銀行', 1000), ('b', 'from', '現金', 0)`,
		`INSERT INTO categories (id, user_id, name, type, parent_id) VALUES ('c', 'from', '餐飲', 'expense', ''), ('c1', 'from', '午餐', 'expense', 'c')`,
		`INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, currency, fx_rate, date, category_id, account_id, transfer_to_account_id, linked_id) VALUES
			('o', 'from', 'transfer_out', 100, 100, 100, 'TWD', '1', '2026-01-01', 'c1', 'a', 'b', 'i'),
			('i', 'from', 'transfer_in', 100, 100, 100, 'TWD', '1', '2026-01-01', 'c1', 'b', 'a', 'o')`)
	got := v.move("from", "from", "transactions")[0]
	if got.Body["imported"] != 0.0 {
		t.Errorf("匯入自己的匯出檔多出 %v 筆", got.Body["imported"])
	}
}

// 帳本有一筆 100 元台幣的咖啡，檔案有一筆 100 美元（沒有台幣金額，匯率 32）的咖啡。
// 兩筆的幣別不同，是不同的交易。匯入 1 筆 3,200 元。
func TestForeignRowIsNotSkippedByTWD(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	fill(t, v,
		`INSERT INTO accounts (id, user_id, name) VALUES ('a', 'to', '銀行')`,
		`INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, currency, fx_rate, date, category_id, account_id, note)
			VALUES ('x', 'to', 'expense', 100, 100, 100, 'TWD', '1', '2026-01-01', '', 'a', '咖啡')`)
	got := send(t, newDeps(v.s), "transactions", "to", fileBody(t, map[string]string{
		"日期": "2026-01-01", "類型": "支出", "金額": "100", "幣別": "USD", "匯率": "32", "帳戶": "銀行", "備註": "咖啡"}))
	if got.Body["imported"] != 1.0 {
		t.Errorf("100 美元被當成 100 台幣的重複而略過：%v", got.Body)
	}
}

// 帳戶或分類名稱在帳本裡前後有空白（舊資料）時，網頁解析會去掉空白。
// 仍認得同一個帳戶，不建立第二個，也不重複匯入。
func TestSpacesInAccountName(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	fill(t, v,
		`INSERT INTO accounts (id, user_id, name) VALUES ('a', 'from', '銀行 ')`,
		`INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, currency, fx_rate, date, category_id, account_id)
			VALUES ('x', 'from', 'expense', 100, 100, 100, 'TWD', '1', '2026-01-01', '', 'a')`)
	got := v.move("from", "from", "transactions")[0]
	if got.Body["imported"] != 0.0 {
		t.Errorf("匯入自己的匯出檔多出 %v 筆，另外建立 %v", got.Body["imported"], got.Body["created"])
	}
}

// 只匯入過轉出那一筆，帳本有兩個同名帳戶。第二份檔案的轉入接上帳本裡的轉出。
func TestSplitTransferWithTwinAccounts(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	fill(t, v,
		`INSERT INTO accounts (id, user_id, name) VALUES ('a1', 'to', '現金'), ('b', 'to', '銀行')`,
		`INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, currency, fx_rate, date, category_id, account_id, transfer_to_account_id)
			VALUES ('o', 'to', 'transfer_out', 100, 100, 100, 'TWD', '1', '2026-01-01', '', 'a1', 'b')`,
		`INSERT INTO accounts (id, user_id, name) VALUES ('a2', 'to', '現金')`)
	got := send(t, newDeps(v.s), "transactions", "to", fileBody(t, map[string]string{
		"日期": "2026-01-01", "類型": "轉入", "金額": "100", "台幣金額": "100", "帳戶": "銀行", "轉入帳戶": "現金"}))
	if w, _ := got.Body["warnings"].([]any); len(w) != 0 {
		t.Errorf("同名帳戶的另一半沒有接上：%v", w)
	}
}

// 匯出 Excel 之後另存成 CSV，金額會照儲存格格式寫成「1,234.00」，負數以外不滿一千的沒有逗號。
// 認得千分位，或整份檔案都說明原因。目前只有滿一千的金額被拒絕，其餘照樣匯入，帳本只剩一部分。
func TestThousandsSeparatorInFile(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	testdb.User(t, v.s, "to")
	row := func(amount string) map[string]string {
		return map[string]string{"日期": "2026/1/2", "類型": "支出", "金額": amount, "原始金額": amount, "匯率": "1.000000", "台幣金額": amount, "匯兌手續費": "0.00"}
	}
	got := send(t, newDeps(v.s), "transactions", "to", fileBody(t, row("999.00"), row("1,234.00")))
	if got.Body["imported"] != 2.0 {
		t.Errorf("匯入 %v 筆，錯誤 %v", got.Body["imported"], got.Body["errors"])
	}
}

// 帳本已經有「銀行→現金 500」，檔案是同一天的「銀行→券商 500」，備註相同。轉入帳戶不同，是另一次轉帳。
// 匯入 2 筆，銀行少 500、券商多 500。目前轉出被當成重複而略過，只寫入轉入，總資產憑空多 500。
func TestTransferToOtherAccountIsNotDuplicate(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	testdb.User(t, v.s, "to")
	pair := func(to string) string {
		return fileBody(t,
			map[string]string{"日期": "2026-01-01", "類型": "轉出", "金額": "500", "台幣金額": "500", "帳戶": "銀行", "轉入帳戶": to, "備註": "轉帳"},
			map[string]string{"日期": "2026-01-01", "類型": "轉入", "金額": "500", "台幣金額": "500", "帳戶": to, "轉入帳戶": "銀行", "備註": "轉帳"})
	}
	send(t, newDeps(v.s), "transactions", "to", pair("現金"))
	got := send(t, newDeps(v.s), "transactions", "to", pair("券商"))
	total := testdb.One[string](t, v.s, "SELECT trim_scale(sum(CASE type WHEN 'transfer_in' THEN amount ELSE -amount END))::text FROM transactions WHERE user_id = 'to'")
	if got.Body["imported"] != 2.0 || total != "0" {
		t.Errorf("匯入 %v 筆、略過 %v 筆，轉帳合計 %s 元（應為 0），警告 %v", got.Body["imported"], got.Body["skipped"], total, got.Body["warnings"])
	}
}

// 帳本已經有 10 美元消費的手續費 5 元，檔案是同一天 20 美元消費與它的手續費 5 元。
// 「手續費原交易」不同，是另一筆手續費。匯入 2 筆。
func TestFeeOfOtherPurchaseIsNotDuplicate(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	testdb.User(t, v.s, "to")
	file := func(original, twd string) string {
		return fileBody(t,
			map[string]string{"日期": "2026-01-01", "類型": "支出", "金額": twd, "台幣金額": twd, "幣別": "USD", "原始金額": original, "匯率": "32", "帳戶": "卡"},
			map[string]string{"日期": "2026-01-01", "類型": "支出", "金額": "5", "台幣金額": "5", "帳戶": "卡", "備註": "國外刷卡手續費", "手續費原交易": "USD " + original})
	}
	send(t, newDeps(v.s), "transactions", "to", file("10", "320"))
	got := send(t, newDeps(v.s), "transactions", "to", file("20", "640"))
	if got.Body["imported"] != 2.0 {
		t.Errorf("匯入 %v 筆、略過 %v 筆", got.Body["imported"], got.Body["skipped"])
	}
}

const feePurchase = `SELECT COALESCE((SELECT m.note FROM transactions f JOIN transactions m ON m.id = f.linked_id WHERE f.user_id = $1 AND f.is_fx_fee = 1), '（沒有連結）')`

// 同一天同一張卡有兩筆 100 美元，只有「有手續費」那一筆有手續費，兩筆分類不同。
// 手續費的分類和原交易相同，匯入時可以分辨。手續費接回同分類的那一筆，
// 否則之後刪除「沒有手續費」會連帶刪掉別筆的手續費。
func TestFeeFollowsItsCategory(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	fill(t, v,
		`INSERT INTO accounts (id, user_id, name, category, account_type) VALUES ('card', 'from', '卡', 'credit_card', '信用卡')`,
		`INSERT INTO categories (id, user_id, name, type, parent_id) VALUES ('p', 'from', '生活', 'expense', ''), ('c1', 'from', '餐飲', 'expense', 'p'), ('c2', 'from', '交通', 'expense', 'p')`,
		`INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, currency, fx_rate, date, category_id, account_id, note, linked_id, is_fx_fee, created_at) VALUES
			('m1', 'from', 'expense', 3200, 3200, 100, 'USD', '32', '2026-01-01', 'c1', 'card', '有手續費', 'f1', 0, 1),
			('f1', 'from', 'expense', 48, 48, 48, 'TWD', '1', '2026-01-01', 'c1', 'card', '國外刷卡手續費', 'm1', 1, 2),
			('m2', 'from', 'expense', 3200, 3200, 100, 'USD', '32', '2026-01-01', 'c2', 'card', '沒有手續費', '', 0, 3)`)
	v.move("from", "to", "accounts", "categories", "transactions")
	if got := testdb.One[string](t, v.s, feePurchase, "to"); got != "有手續費" {
		t.Errorf("手續費接到「%s」", got)
	}
}

// 舊檔案沒有「轉入帳戶」，但有「帳戶」。同一天 銀行→現金 與 現金→銀行 各 100 元。
// 不會把同一個帳戶的轉出與轉入連成一組，那不可能是一次轉帳。
func TestLegacyPairIsNeverSameAccount(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	testdb.User(t, v.s, "to")
	row := func(kind, account string) map[string]string {
		return map[string]string{"日期": "2026-01-01", "類型": kind, "金額": "100", "帳戶": account}
	}
	send(t, newDeps(v.s), "transactions", "to", fileBody(t, row("轉出", "銀行"), row("轉出", "現金"), row("轉入", "銀行"), row("轉入", "現金")))
	if n := testdb.One[int](t, v.s, `SELECT count(*) FROM transactions o JOIN transactions i ON i.id = o.linked_id WHERE o.user_id = 'to' AND o.type = 'transfer_out' AND o.account_id = i.account_id`); n != 0 {
		t.Errorf("%d 組轉帳的轉出與轉入是同一個帳戶", n)
	}
}

// 沒有寫清楚的一列不能搶走別人唯一的對象。轉出甲沒寫轉入帳戶，轉出乙寫明轉到「乙」。
// 兩組都連得起來。
func TestVagueRowDoesNotStealPartner(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	testdb.User(t, v.s, "to")
	row := func(kind, account, to string) map[string]string {
		return map[string]string{"日期": "2026-01-01", "類型": kind, "金額": "100", "帳戶": account, "轉入帳戶": to}
	}
	got := send(t, newDeps(v.s), "transactions", "to", fileBody(t,
		row("轉出", "銀行", ""), row("轉出", "銀行", "乙"), row("轉入", "乙", ""), row("轉入", "丙", "銀行")))
	if w, _ := got.Body["warnings"].([]any); len(w) != 0 {
		t.Errorf("可以全部連結，卻剩下 %v", w)
	}
}

// 台幣銀行還美元信用卡時，兩筆的台幣金額會因為換算的捨入差幾分錢（3,210 元 → 100.31 美元 → 3,209.92 元）。
// 兩筆都寫明了帳戶與轉入帳戶。匯出再匯入仍是同一組還款，不出現警告。
func TestCrossCurrencyRepaymentStaysLinked(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	fill(t, v,
		`INSERT INTO accounts (id, user_id, name, currency) VALUES ('a', 'from', '銀行', 'TWD'), ('b', 'from', '美元卡', 'USD')`,
		`INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, currency, fx_rate, date, category_id, account_id, transfer_to_account_id, linked_id, note) VALUES
			('o', 'from', 'transfer_out', 3210, 3210, 3210, 'TWD', '1', '2026-01-01', '', 'a', 'b', 'i', '信用卡還款'),
			('i', 'from', 'transfer_in', 3209.92, 3209.92, 100.31, 'USD', '32', '2026-01-01', '', 'b', 'a', 'o', '信用卡還款')`)
	got := v.move("from", "to", "accounts", "transactions")[1]
	if w, _ := got.Body["warnings"].([]any); len(w) != 0 {
		t.Errorf("還款的兩筆沒有連結：%v", w)
	}
}
