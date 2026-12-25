package accounts

import (
	"fmt"
	"reflect"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func validation(field, message string) string {
	return fmt.Sprintf(`{"error":%q,"code":"ValidationError","field":%q}`, message, field)
}

const (
	noSuchAccount = `{"error":"資源不存在或無權限","code":"NotFound"}`
	noSuchBank    = `{"error":"指定的銀行帳戶不存在"}`
)

func TestCreateAccount(t *testing.T) {
	a := newSite(t)
	a.account("jia", "bank", "銀行", 0, "2026-01-01")
	a.account("jia", "cash", "現金", 0, "2026-01-01")
	a.account("yi", "yi-bank", "銀行", 0, "2026-01-01")
	created := func(input, want string) {
		t.Helper()
		got := a.ok(201, "POST", "/api/accounts", input)
		id, _ := got["id"].(string)
		if a.count("accounts WHERE id = $1 AND user_id = 'jia'", id) != 1 {
			t.Fatalf("%s 沒有存進資料庫", input)
		}
		delete(got, "id")
		same(t, input, got, want)
	}
	created(`{"name":" 旅遊基金 "}`, `{"name":"旅遊基金","category":"cash","accountType":"現金","initialBalance":0,"currency":"TWD",
		"icon":"fa-wallet","excludeFromTotal":false,"linkedBankId":null,"overseasFeeRate":null,"statementClosingDay":null,"isActive":true,"updatedAt":1786766400000}`)
	created(`{"name":"卡","category":"credit_card","accountType":"銀行","currency":"usd","icon":"FA-Star","excludeFromTotal":1,"linkedBankId":"bank",
		"overseasFeeRate":"1.555","statementClosingDay":"15.9","isActive":false,"initialBalance":"-10.5"}`,
		`{"name":"卡","category":"credit_card","accountType":"信用卡","initialBalance":-10.5,"currency":"USD","icon":"fa-star",
		"excludeFromTotal":true,"linkedBankId":"bank","overseasFeeRate":1.56,"statementClosingDay":15,"isActive":false,"updatedAt":1786766400000}`)
	created(`{"name":"不是信用卡","accountType":"銀行","linkedBankId":"nope","overseasFeeRate":999,"statementClosingDay":99,"isActive":false,"initialBalance":-0.4}`,
		`{"name":"不是信用卡","category":"bank","accountType":"銀行","initialBalance":0,"currency":"TWD","icon":"fa-wallet",
		"excludeFromTotal":false,"linkedBankId":null,"overseasFeeRate":null,"statementClosingDay":null,"isActive":true,"updatedAt":1786766400000}`)
	if got := testdb.One[string](t, a.s, `SELECT concat_ws('|', created_at, type, balance, color, sort_order, note, exclude_from_total, is_active, updated_at)
		FROM accounts WHERE name = '旅遊基金'`); got != "2026-08-15|checking|0|#6366f1|0||0|1|1786766400000" {
		t.Errorf("沒有出現在回應的欄位存成 %s", got)
	}

	// 每次修好一個錯誤，下一個檢查才會出現，順序要和 Node 相同。
	before := a.count("accounts")
	for _, c := range [][2]string{
		{`{"name":"  ","overseasFeeRate":101,"statementClosingDay":32,"linkedBankId":"x","initialBalance":"x"`, validation("name", "名稱必須為 1~64 字元")},
		{`{"name":"` + strings.Repeat("🌕", 33) + `"`, validation("name", "名稱必須為 1~64 字元")},
		{`{"name":"卡","overseasFeeRate":101,"statementClosingDay":32,"linkedBankId":"x","initialBalance":"x"`, validation("overseasFeeRate", "海外手續費率須為 0~100（百分比）")},
		{`{"name":"卡","overseasFeeRate":0,"statementClosingDay":32,"linkedBankId":"x","initialBalance":"x"`, validation("statementClosingDay", "結帳日須為 1~31")},
		{`{"name":"卡","statementClosingDay":31,"linkedBankId":"x","initialBalance":"x"`, noSuchBank},
		{`{"name":"卡","linkedBankId":"cash"`, noSuchBank},
		{`{"name":"卡","linkedBankId":"yi-bank"`, noSuchBank},
		{`{"name":"卡","linkedBankId":"bank","initialBalance":"x"`, validation("initialBalance", "初始餘額必須為有限數值")},
	} {
		a.want(400, c[1], "POST", "/api/accounts", c[0]+`,"category":"credit_card"}`)
	}
	if got := a.count("accounts"); got != before {
		t.Errorf("被拒絕的請求新增了 %d 個帳戶", got-before)
	}
}

func TestUpdateAccount(t *testing.T) {
	a := newSite(t)
	a.account("jia", "bank", "銀行", 100, "2026-01-01")
	a.account("jia", "card", "信用卡", 5, "2026-01-01", "linked_bank_id = 'bank'", "overseas_fee_rate = 1.5", "statement_closing_day = 10", "icon = 'fa-star'", "is_active = 0")
	a.account("jia", "used", "現金", 0, "2026-01-01")
	a.account("jia", "broker", "證券帳戶", 0, "2026-01-01")
	a.account("yi", "other", "現金", 0, "2026-01-01")
	a.entry("jia", "t1", "income", 10, "2026-01-01", "used")
	a.entry("jia", "t2", "transfer_out", 10, "2026-01-01", "bank", "transfer_to_account_id = 'used'")
	a.dayTrade("jia", "s1", "broker")
	const card = "/api/accounts/card"

	// 版本檢查排在輸入檢查前面，沒送版本時不檢查。
	for body, want := range map[string]string{
		`{"name":"","expectedUpdatedAt":0}`:     `{"error":"請帶 expected_updated_at","code":"MissingExpectedUpdatedAt"}`,
		`{"name":"","expected_updated_at":"x"}`: `{"error":"請帶 expected_updated_at","code":"MissingExpectedUpdatedAt"}`,
	} {
		a.want(400, want, "PUT", card, body)
	}
	a.want(409, `{"error":"此筆已被其他裝置修改，請重新整理後再操作","code":"OptimisticLockConflict","serverUpdatedAt":1000}`,
		"PUT", card, `{"name":"","expectedUpdatedAt":999,"expected_updated_at":1000}`)
	a.want(404, noSuchAccount, "PUT", "/api/accounts/other", `{"name":"改別人的"}`)
	a.want(404, noSuchAccount, "PATCH", "/api/accounts/nope", `{}`)
	for _, c := range []struct{ path, body, want string }{
		{card, `{"name":" ","overseasFeeRate":-1}`, validation("name", "名稱必須為 1~64 字元")},
		{card, `{"overseasFeeRate":-1,"linkedBankId":"x","statementClosingDay":0,"initialBalance":"x"}`, validation("overseasFeeRate", "海外手續費率須為 0~100（百分比）")},
		{card, `{"linkedBankId":"x","statementClosingDay":0,"initialBalance":"x"}`, noSuchBank},
		{card, `{"statementClosingDay":0,"initialBalance":"x"}`, validation("statementClosingDay", "結帳日須為 1~31")},
		{card, `{"initialBalance":"x"}`, validation("initialBalance", "初始餘額必須為有限數值")},
		{"/api/accounts/broker", `{"category":"bank"}`, `{"error":"此帳戶仍有現股當沖交易，請先移除相關當沖標記後再變更帳戶類型"}`},
	} {
		a.want(400, c.want, "PUT", c.path, c.body)
	}
	a.want(422, `{"error":"此帳戶已有交易紀錄，無法變更幣別；如需不同幣別請新增帳戶","code":"CurrencyLocked","referenceCount":2}`,
		"PUT", "/api/accounts/used", `{"currency":"USD"}`)

	row := func(id string) string {
		t.Helper()
		return testdb.One[string](t, a.s, `SELECT concat_ws('|', name, category, account_type, initial_balance, currency, icon, exclude_from_total,
			coalesce(linked_bank_id, '-'), coalesce(overseas_fee_rate::text, '-'), coalesce(statement_closing_day::text, '-'), is_active, updated_at) FROM accounts WHERE id = $1`, id)
	}
	// 時鐘固定，同一毫秒內的每次修改版本都要加 1。
	done := func(version string) string { return `{"ok":true,"updatedAt":17867664` + version + `}` }
	for _, c := range []struct{ method, id, body, want string }{
		{"PATCH", "card", `{}`, "card|credit_card|信用卡|5|TWD|fa-star|0|bank|1.5|10|0|1786766400000"},
		{"PUT", "card", `{"name":" 新卡 ","expectedUpdatedAt":"1786766400000","isActive":true,"excludeFromTotal":true,"initialBalance":-7.5,"icon":"壞的","currency":"jpy"}`,
			"新卡|credit_card|信用卡|-7.5|JPY|fa-wallet|1|bank|1.5|10|1|1786766400001"},
		{"PUT", "card", `{"overseasFeeRate":"","linkedBankId":null,"statementClosingDay":""}`, "新卡|credit_card|信用卡|-7.5|JPY|fa-wallet|1|-|-|-|1|1786766400002"},
		{"PUT", "card", `{"overseasFeeRate":2,"linkedBankId":"bank","statementClosingDay":31,"isActive":0}`, "新卡|credit_card|信用卡|-7.5|JPY|fa-wallet|1|bank|2|31|0|1786766400003"},
		{"PUT", "card", `{"accountType":"銀行"}`, "新卡|bank|銀行|-7.5|JPY|fa-wallet|1|-|-|-|1|1786766400004"},
		{"PUT", "used", `{"currency":" twd ","category":"virtual_wallet"}`, "used|virtual_wallet|虛擬錢包|0|TWD|fa-wallet|0|-|-|-|1|1786766400000"},
		{"PUT", "broker", `{"name":"券商"}`, "券商|securities|證券帳戶|0|TWD|fa-wallet|0|-|-|-|1|1786766400000"},
	} {
		a.want(200, done(c.want[len(c.want)-5:]), c.method, "/api/accounts/"+c.id, c.body)
		if got := row(c.id); got != c.want {
			t.Errorf("%s 後存成\n%s\n應為\n%s", c.body, got, c.want)
		}
	}
	a.want(200, done("00001"), "PUT", "/api/accounts/broker", `{"name":null}`)
	if got := testdb.One[string](t, a.s, "SELECT name FROM accounts WHERE id = 'broker'"); got != "null" {
		t.Errorf("name 是 null 時存成 %q，Node 存成 \"null\"", got)
	}
}

func TestDeleteAccount(t *testing.T) {
	a := newSite(t)
	a.account("yi", "only", "現金", 0, "2026-01-01")
	a.account("yi", "yi-card", "信用卡", 0, "2026-01-01", "linked_bank_id = 'bank'")
	a.account("jia", "bank", "銀行", 0, "2026-01-01")
	a.want(400, `{"error":"至少需保留一個帳戶"}`, "DELETE", "/api/accounts/bank", "")
	a.account("jia", "card", "信用卡", 0, "2026-01-01", "linked_bank_id = 'bank'")
	a.account("jia", "used", "現金", 0, "2026-01-01")
	a.account("jia", "broker", "證券帳戶", 0, "2026-01-01")
	a.entry("jia", "t1", "transfer_out", 10, "2026-01-01", "gone", "transfer_to_account_id = 'used'")
	a.dayTrade("jia", "s1", "broker")
	conflict := `{"error":"此筆已被其他裝置修改，請重新整理後再操作","code":"OptimisticLockConflict","serverUpdatedAt":1000}`
	a.want(404, noSuchAccount, "DELETE", "/api/accounts/only", "")
	a.want(422, `{"error":"請先處理該帳戶上的 1 筆交易（可批次移到其他帳戶或刪除）","code":"AccountInUse","referenceCount":1}`, "DELETE", "/api/accounts/used", "")
	a.want(400, `{"error":"此帳戶仍有現股當沖交易，請先移除相關當沖標記後再刪除帳戶"}`, "DELETE", "/api/accounts/broker", "")
	a.want(409, conflict, "DELETE", "/api/accounts/bank", `{"expectedUpdatedAt":1}`)
	a.want(409, conflict, "DELETE", "/api/accounts/bank?expected_updated_at=2", "")
	a.want(400, `{"error":"請帶 expected_updated_at","code":"MissingExpectedUpdatedAt"}`, "DELETE", "/api/accounts/bank?expected_updated_at=", "")
	a.want(200, `{"ok":true}`, "DELETE", "/api/accounts/bank?expected_updated_at=2", `{"expected_updated_at":1000}`)
	if a.count("accounts WHERE id = 'bank'") != 0 || a.count("accounts WHERE id = 'card' AND linked_bank_id IS NULL") != 1 {
		t.Error("刪除銀行帳戶後，扣款的信用卡要解除連結")
	}
	if a.count("accounts WHERE id = 'yi-card' AND linked_bank_id = 'bank'") != 1 {
		t.Error("刪除帳戶不能改到別人的信用卡")
	}
}

func TestReadAccount(t *testing.T) {
	a := newSite(t)
	a.account("jia", "card", "信用卡", 100.25, "2026-01-01", "currency = 'usd'", "category = ''", "overseas_fee_rate = 1.5", "statement_closing_day = 31", "is_active = NULL")
	a.account("jia", "cash", "現金", 0, "2026-01-02", "account_type = NULL", "category = NULL", "currency = NULL", "initial_balance = NULL", "icon = NULL", "statement_closing_day = 5", "updated_at = NULL")
	a.account("yi", "other", "現金", 0, "2026-01-01")
	a.entry("jia", "t1", "income", 320, "2026-01-01", "card", "currency = 'JPY'", "original_amount = 10.5")
	a.entry("jia", "t2", "transfer_out", 30, "2099-01-01", "card", "original_amount = 0", "transfer_to_account_id = 'cash'")
	// 看不出幣別差異，是 Node 的既有行為：100.25 + 10.5 - 30。2026-12-25 起外幣取兩位小數，Node 是 81，見 PARITY.md。
	a.want(200, `{"id":"card","name":"card","category":"credit_card","accountType":"信用卡","initialBalance":100.25,"currency":"USD","icon":"fa-wallet",
		"excludeFromTotal":false,"linkedBankId":null,"overseasFeeRate":1.5,"statementClosingDay":31,"isActive":true,"currentBalance":80.75,"referenceCount":2,"updatedAt":1000}`,
		"GET", "/api/accounts/card", "")
	a.want(200, `{"id":"cash","name":"cash","category":"cash","accountType":null,"initialBalance":null,"currency":"TWD","icon":"fa-wallet",
		"excludeFromTotal":false,"linkedBankId":null,"overseasFeeRate":0,"statementClosingDay":null,"isActive":true,"currentBalance":0,"referenceCount":1,"updatedAt":0}`,
		"GET", "/api/accounts/cash", "")
	a.want(404, `{"error":"NotFound"}`, "GET", "/api/accounts/other", "")
}

// 清單同時輸出資料表的原欄位和計算後的欄位，數字和 null 的型別都要相同。
func TestListAccounts(t *testing.T) {
	a := newSite(t)
	if status, out := a.send(request("jia", "GET", "/api/accounts", "")); status != 200 || !reflect.DeepEqual(out, []any{}) {
		t.Fatalf("沒有帳戶時得到 %d %v，應為空陣列", status, out)
	}
	a.account("jia", "card", "信用卡", 0, "2026-02-01", "currency = 'usd'", "statement_closing_day = 10", "exclude_from_total = 1", "overseas_fee_rate = NULL", "is_active = 0")
	a.account("jia", "old", "現金", 0, "2026-01-01", "category = NULL", "account_type = NULL", "currency = NULL", "linked_bank_id = ''",
		"initial_balance = 90071992547409.93", "updated_at = NULL", "icon = 'bad'", "note = NULL")
	a.account("yi", "other", "現金", 0, "2026-01-01")
	testdb.Exec(t, a.s, "INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at) VALUES ('jia', 'USD', '30', 1)")
	a.entry("jia", "now", "expense", 300, "2026-08-11", "card", "currency = 'USD'", "original_amount = 10.55")
	a.entry("jia", "last", "expense", 60, "2026-08-10", "card") // 台幣交易，以匯率換成 2 美元
	a.entry("jia", "paid", "transfer_in", 90, "2026-08-12", "card", "currency = 'USD'", "original_amount = 3")
	a.entry("jia", "future", "income", 0.07, "2099-01-01", "old")
	_, out := a.send(request("jia", "GET", "/api/accounts", ""))
	same(t, "帳戶清單", out, `[
		{"id":"old","user_id":"jia","name":"old","initial_balance":90071992547409.93,"currency":"TWD","icon":"fa-wallet","created_at":"2026-01-01",
		 "type":"checking","balance":90071992547410,"color":"#6366f1","sort_order":0,"is_active":1,"updated_at":null,"note":null,"category":"cash",
		 "exclude_from_total":0,"linked_bank_id":"","overseas_fee_rate":0,"account_type":null,"statement_closing_day":null,
		 "initialBalance":90071992547409.93,"twdAccumulated":90071992547410,"linkedBankId":null,"overseasFeeRate":0,"statementClosingDay":null,
		 "cycleSpending":null,"cycleStart":null,"cycleEnd":null,"lastCycleStart":null,"lastCycleEnd":null,"lastCycleSpending":null,"lastCyclePayment":null,
		 "excludeFromTotal":false,"isActive":true,"updatedAt":0},
		{"id":"card","user_id":"jia","name":"card","initial_balance":0,"currency":"USD","icon":"fa-wallet","created_at":"2026-02-01",
		 "type":"checking","balance":-9.55,"color":"#6366f1","sort_order":0,"is_active":0,"updated_at":1000,"note":"","category":"credit_card",
		 "exclude_from_total":1,"linked_bank_id":null,"overseas_fee_rate":null,"account_type":"信用卡","statement_closing_day":10,
		 "initialBalance":0,"twdAccumulated":-286.5,"linkedBankId":null,"overseasFeeRate":null,"statementClosingDay":10,
		 "cycleSpending":10.55,"cycleStart":"2026-08-11","cycleEnd":"2026-09-10","lastCycleStart":"2026-07-11","lastCycleEnd":"2026-08-10",
		 "lastCycleSpending":2,"lastCyclePayment":3,"excludeFromTotal":true,"isActive":false,"updatedAt":1000}]`)
}

func TestCardCycles(t *testing.T) {
	a := newSite(t)
	a.account("jia", "card", "信用卡", 0, "2026-02-01", "statement_closing_day = 31")
	a.account("jia", "unset", "信用卡", 0, "2026-02-01")
	a.account("jia", "bank", "銀行", 0, "2026-02-01", "statement_closing_day = 5")
	a.account("yi", "other", "信用卡", 0, "2026-02-01", "statement_closing_day = 5")
	a.entry("jia", "june", "expense", 100.555, "2026-06-30", "card")
	a.entry("jia", "july", "expense", 7, "2026-07-31", "card")
	a.entry("jia", "pay", "transfer_in", 50, "2026-07-01", "card")
	a.entry("jia", "income", "income", 999, "2026-07-01", "card")
	a.want(200, `{"id":"card","name":"card","currency":"TWD","statementClosingDay":31,"cycles":[
		{"start":"2026-08-01","end":"2026-08-31","current":true,"spending":0,"payment":0},
		{"start":"2026-07-01","end":"2026-07-31","current":false,"spending":7,"payment":0},
		{"start":"2026-06-01","end":"2026-06-30","current":false,"spending":100.56,"payment":50}]}`,
		"GET", "/api/accounts/card/cycles?count=3.9", "")
	for query, want := range map[string]int{"": 12, "?count=": 12, "?count=0": 12, "?count=x": 12, "?count=-3": 1, "?count=0.5": 1, "?count=99": 36, "?count=Infinity": 36} {
		if got := a.ok(200, "GET", "/api/accounts/card/cycles"+query, "")["cycles"].([]any); len(got) != want {
			t.Errorf("%q 得到 %d 期，應為 %d 期", query, len(got), want)
		}
	}
	a.want(404, `{"error":"NotFound"}`, "GET", "/api/accounts/other/cycles", "")
	a.want(400, `{"error":"此帳戶不是信用卡","code":"NotCreditCard"}`, "GET", "/api/accounts/bank/cycles", "")
	a.want(400, `{"error":"尚未設定結帳日","code":"NoClosingDay"}`, "GET", "/api/accounts/unset/cycles", "")
}

func TestAccountPermissions(t *testing.T) {
	a := newSite(t)
	a.sharedLedger("viewer")
	a.account("shared-data", "family", "銀行", 0, "2026-01-01")
	writes := [][3]string{
		{"POST", "/api/accounts", `{"name":"新帳戶"}`}, {"PUT", "/api/accounts/family", `{"name":"改名"}`}, {"PATCH", "/api/accounts/family", `{"name":"改名"}`},
		{"DELETE", "/api/accounts/family", ""}, {"POST", "/api/accounts/credit-card-repayment", `{"fromAccountId":"family","totalAmount":1}`},
		{"POST", "/api/repayment-plans", `{"name":"貸款","principal":100,"periods":2,"startDate":"2026-01-01"}`},
		{"PUT", "/api/repayment-plans/x", `{}`}, {"DELETE", "/api/repayment-plans/x", ""},
	}
	for _, c := range writes {
		r := request("jia", c[0], c[1], c[2])
		r.Header.Set("X-Ledger-Id", "shared")
		status, out := a.send(r)
		if status != 403 {
			t.Errorf("檢視者 %s %s 得到 %d %v，應為 403", c[0], c[1], status, out)
		}
	}
	if got := a.count("ledger_audit_log WHERE actor_user_id = 'jia'"); got != len(writes) {
		t.Errorf("被拒絕的寫入留下 %d 筆稽核，應為 %d 筆", got, len(writes))
	}
	if a.count("accounts") != 1 || a.count("repayment_plans") != 0 {
		t.Error("檢視者不能改到資料")
	}

	// 編輯者新增的帳戶屬於帳本，不屬於操作的人。
	testdb.Exec(t, a.s, "UPDATE ledger_members SET role = 'editor' WHERE user_id = 'jia'")
	r := request("jia", "POST", "/api/accounts", `{"name":"共用現金"}`)
	r.Header.Set("X-Ledger-Id", "shared")
	if status, out := a.send(r); status != 201 || a.count("accounts WHERE name = '共用現金' AND user_id = 'shared-data'") != 1 {
		t.Errorf("編輯者新增帳戶得到 %d %v", status, out)
	}
	for _, c := range [][2]string{{"GET", "/api/accounts"}, {"POST", "/api/accounts"}, {"GET", "/api/repayment-plans"}, {"GET", "/api/credit-card-repayment-summaries/x"}} {
		r := request("jia", c[0], c[1], "")
		r.Header.Del("Cookie")
		if status, _ := a.send(r); status != 401 {
			t.Errorf("沒有登入時 %s %s 得到 %d", c[0], c[1], status)
		}
	}
}

// 期初餘額：外幣取兩位小數，台幣取整數。沒有交易的帳戶改幣別時跟著改。
func TestInitialBalancePlaces(t *testing.T) {
	a := newSite(t)
	for _, c := range []struct{ body, want string }{
		{`{"currency":"USD","initialBalance":1234.565}`, "1234.57"}, {`{"currency":"usd","initialBalance":"-0.004"}`, "0"}, {`{"currency":"JPY","initialBalance":0.1}`, "0.1"},
		{`{"currency":"TWD","initialBalance":1234.5}`, "1235"}, {`{"initialBalance":-10.5}`, "-10"},
	} {
		got := a.ok(201, "POST", "/api/accounts", `{"name":"新",`+c.body[1:])
		stored := testdb.One[string](t, a.s, "SELECT trim_scale(initial_balance)::text FROM accounts WHERE id = $1", got["id"])
		if stored != c.want || fmt.Sprint(got["initialBalance"]) != c.want {
			t.Errorf("%s 存成 %s，回應 %v，應為 %s", c.body, stored, got["initialBalance"], c.want)
		}
	}
	a.account("jia", "x", "銀行", 10.55, "2026-01-01", "currency = 'USD'")
	for _, c := range []struct{ body, want string }{
		{`{"name":"只改名"}`, "10.55"}, {`{"initialBalance":20.255}`, "20.26"}, {`{"currency":"EUR"}`, "20.26"}, {`{"currency":"TWD"}`, "20"},
		{`{"initialBalance":7.8}`, "8"}, {`{"currency":"USD","initialBalance":7.8}`, "7.8"}, {`{"currency":"TWD","initialBalance":7.8}`, "8"},
	} {
		a.ok(200, "PUT", "/api/accounts/x", c.body)
		if got := testdb.One[string](t, a.s, "SELECT trim_scale(initial_balance)::text FROM accounts WHERE id = 'x'"); got != c.want {
			t.Errorf("%s 後是 %s，應為 %s", c.body, got, c.want)
		}
	}
	// 匯入的台幣帳戶原本就有小數時，只改名稱不能動到它。
	testdb.Exec(t, a.s, "UPDATE accounts SET initial_balance = 1.25 WHERE id = 'x'")
	a.ok(200, "PUT", "/api/accounts/x", `{"name":"y","currency":"TWD"}`)
	if got := testdb.One[string](t, a.s, "SELECT trim_scale(initial_balance)::text FROM accounts WHERE id = 'x'"); got != "1.25" {
		t.Errorf("只改名稱後是 %s", got)
	}
}
