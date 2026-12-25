package apiv1

import (
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 對應 apiV1Resources.test.ts「GET /api/v1/accounts 回傳帳戶清單與餘額」。
func TestAccountList(t *testing.T) {
	e := setup(t)
	e.exec("INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at) VALUES ('u', 'USD', 30, 1)")
	add := func(id, columns, values string) {
		e.exec(`INSERT INTO accounts (id, user_id, name, created_at, `+columns+`) VALUES ($1, 'u', $1, $1, `+values+`)`, id)
	}
	add("1", "category, account_type, currency, initial_balance, linked_bank_id, statement_closing_day", "'bank', '銀行', 'USD', 10.5, '', 5")
	add("2", "category, account_type, icon, statement_closing_day, linked_bank_id, overseas_fee_rate, exclude_from_total", "'credit_card', '信用卡', 'fa-star', 25, '1', 1.5, 1")
	add("3", "category, account_type, currency, initial_balance, icon, is_active, exclude_from_total, linked_bank_id, overseas_fee_rate, statement_closing_day",
		"NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 40")
	e.spend("t", "u", "expense", 60, "2026-12-01", 1, nil, "1", "")
	e.want("u", "GET", "/accounts", "", 200, `{"accounts":[
		{"id":"1","name":"1","category":"bank","accountType":"銀行","currency":"USD","initialBalance":10.5,"balance":8.5,"twdBalance":255,"icon":"fa-wallet",
			"isActive":true,"excludeFromTotal":false,"linkedBankId":null,"overseasFeeRate":0,"statementClosingDay":null},
		{"id":"2","name":"2","category":"credit_card","accountType":"信用卡","currency":"TWD","initialBalance":0,"balance":0,"twdBalance":0,"icon":"fa-star",
			"isActive":true,"excludeFromTotal":true,"linkedBankId":"1","overseasFeeRate":1.5,"statementClosingDay":25},
		{"id":"3","name":"3","category":"cash","accountType":"null","currency":"TWD","initialBalance":0,"balance":0,"twdBalance":0,"icon":"fa-wallet",
			"isActive":false,"excludeFromTotal":false,"linkedBankId":null,"overseasFeeRate":null,"statementClosingDay":null}]}`)
	e.want("other", "GET", "/accounts", "", 200, `{"accounts":[]}`)
}

// 對應「POST /api/v1/accounts 信用卡完整欄位」「輸入驗證」與「帳戶 PATCH/DELETE v1」。
func TestAccountWrites(t *testing.T) {
	e := setup(t)
	bank := e.read(201, "u", "POST", "/accounts", `{"name":"銀行","category":"bank","initialBalance":1000}`)["account"].(obj)
	id := bank["id"].(string)
	if len(bank) != 13 || bank["initialBalance"] != 1000.0 || bank["isActive"] != true || bank["updatedAt"] == nil {
		t.Errorf("得到 %v", bank)
	}
	card := e.read(201, "u", "POST", "/accounts", `{"name":"卡","category":"credit_card","statementClosingDay":25,"overseasFeeRate":1.5,"linkedBankId":"`+id+`"}`)["account"].(obj)
	if card["linkedBankId"] != id || card["statementClosingDay"] != 25.0 || card["overseasFeeRate"] != 1.5 {
		t.Errorf("得到 %v", card)
	}
	usd := e.read(201, "other", "POST", "/accounts", `{"name":"美元","currency":"USD","initialBalance":10.555}`)["account"].(obj)
	if usd["initialBalance"] != 10.56 || testdb.One[string](t, e.s, "SELECT trim_scale(initial_balance)::text FROM accounts WHERE name = '美元'") != "10.56" {
		t.Errorf("外幣的期初餘額應有兩位小數，得到 %v", usd)
	}
	e.want("u", "POST", "/accounts", `{"name":"`+strings.Repeat("x", 65)+`"}`, 400, badField("name", "名稱必須為 1~64 字元"))
	e.want("u", "POST", "/accounts", `{"name":"a","initialBalance":"abc"}`, 400, badField("initialBalance", "初始餘額必須為有限數值"))
	e.want("u", "POST", "/accounts", `{"name":"卡","category":"credit_card","linkedBankId":"nope"}`, 400, `{"error":"指定的銀行帳戶不存在"}`)
	if n := e.count("accounts WHERE user_id = 'u'"); n != 2 {
		t.Errorf("被拒絕的請求寫入了資料，共 %d 個帳戶", n)
	}
	// 帳本可以放在本文或網址，和其他寫入的路由相同。
	e.read(201, "u", "POST", "/accounts", `{"name":"本文","ledgerId":"shared"}`)
	e.read(201, "u", "POST", "/accounts?ledgerId=shared", `{"name":"網址"}`)
	if e.count("accounts WHERE name IN ('本文', '網址') AND user_id = 'home'") != 2 {
		t.Error("帳戶建立在錯誤的帳本")
	}

	missing := failure("NotFound", "資源不存在或無權限")
	e.want("other", "PATCH", "/accounts/"+id, `{"name":"改"}`, 404, missing)
	e.want("other", "DELETE", "/accounts/"+id, "", 404, missing)
	e.want("u", "PATCH", "/accounts/"+id, `{"name":"改","ledgerId":"shared"}`, 404, missing)
	if got := e.read(200, "u", "PATCH", "/accounts/"+card["id"].(string), `{"isActive":false}`)["account"].(obj); got["isActive"] != false || got["name"] != "卡" || got["linkedBankId"] != id {
		t.Errorf("得到 %v", got)
	}
	if got := e.read(200, "u", "PATCH", "/accounts/"+id, `{"isActive":false}`)["account"].(obj); got["isActive"] != true {
		t.Errorf("只有信用卡可以停用：%v", got)
	}
	e.spend("t", "u", "expense", 5, "2026-12-01", 1, nil, id, "")
	e.want("u", "PATCH", "/accounts/"+id, `{"currency":"USD"}`, 422, `{"error":"此帳戶已有交易紀錄，無法變更幣別；如需不同幣別請新增帳戶","code":"CurrencyLocked","referenceCount":1}`)
	e.want("u", "DELETE", "/accounts/"+id, "", 422, `{"error":"請先處理該帳戶上的 1 筆交易（可批次移到其他帳戶或刪除）","code":"AccountInUse","referenceCount":1}`)
	e.exec("DELETE FROM transactions")
	version := testdb.One[int64](t, e.s, "SELECT updated_at FROM accounts WHERE id = $1", id)
	conflict := fmt.Sprintf(`{"error":"此筆已被其他裝置修改，請重新整理後再操作","code":"OptimisticLockConflict","serverUpdatedAt":%d}`, version)
	needed := failure("MissingExpectedUpdatedAt", "請帶 expected_updated_at")
	e.want("u", "DELETE", "/accounts/"+id+"?expected_updated_at=1", "", 409, conflict)
	e.want("u", "DELETE", "/accounts/"+id+"?expected_updated_at=", "", 400, needed)
	e.want("u", "DELETE", fmt.Sprintf("/accounts/%s?expected_updated_at=%d", id, version), `{"expected_updated_at":1}`, 409, conflict) // 本文優先
	e.want("u", "DELETE", fmt.Sprintf("/accounts/%s?expected_updated_at=%d", id, version), `{"expectedUpdatedAt":null}`, 200, `{"ok":true}`)
	if e.count("accounts WHERE linked_bank_id = $1", id) != 0 {
		t.Error("刪除銀行帳戶後信用卡仍連著它")
	}
}

// 對應「分類 CRUD v1」。
func TestCategories(t *testing.T) {
	e := setup(t)
	parent := e.read(201, "u", "POST", "/categories", `{"name":"餐飲","type":"expense","color":"#112233"}`)["category"].(obj)["id"].(string)
	child := e.read(201, "u", "POST", "/categories", `{"name":"午餐","type":"expense","color":"#445566","parentId":"`+parent+`"}`)["category"].(obj)["id"].(string)
	e.want("u", "GET", "/categories", "", 200, fmt.Sprintf(`{"categories":[
		{"id":%q,"name":"餐飲","type":"expense","color":"#112233","isDefault":false,"sortOrder":1,"parentId":null},
		{"id":%q,"name":"午餐","type":"expense","color":"#445566","isDefault":false,"sortOrder":2,"parentId":%q}]}`, parent, child, parent))
	e.want("u", "POST", "/categories", `{"name":"午餐","type":"expense","color":"#445566","parentId":"`+parent+`"}`, 400, badField("name", "同父分類下名稱不可重複"))
	e.want("u", "POST", "/categories", `{"name":"壞","type":"expense","color":"red"}`, 400, badField("color", "顏色格式不正確"))
	e.want("u", "PATCH", "/categories/"+child, `{"name":"晚餐"}`, 200,
		fmt.Sprintf(`{"category":{"id":%q,"name":"晚餐","type":"expense","color":"#445566","isDefault":false,"sortOrder":2,"parentId":%q}}`, child, parent))
	missing := failure("NotFound", "分類不存在或無權限")
	e.want("other", "PATCH", "/categories/"+child, `{"name":"改"}`, 404, missing)
	e.want("other", "DELETE", "/categories/"+child, "", 404, missing)
	e.spend("t", "u", "expense", 5, "2026-12-01", 1, child, nil, "")
	e.want("u", "DELETE", "/categories/"+parent, "", 400, `{"error":"子分類已有交易紀錄，父分類不可刪除"}`)
	e.exec("DELETE FROM transactions")
	e.want("u", "DELETE", "/categories/"+parent, "", 200, fmt.Sprintf(`{"ok":true,"deletedIds":[%q,%q]}`, parent, child))
	// 帳本可以寫在本文。
	e.read(201, "u", "POST", "/categories", `{"name":"共用","type":"income","color":"#445566","ledgerId":"shared"}`)
	if e.count("categories WHERE user_id = 'home' AND name = '共用'") != 1 {
		t.Error("分類沒有建立在本文指定的帳本")
	}
}

// 對應「標籤 v1」。
func TestTags(t *testing.T) {
	e := setup(t)
	id := e.read(201, "u", "POST", "/tags", `{"name":" 出差 ","color":""}`)["tag"].(obj)["id"].(string)
	e.want("u", "GET", "/tags", "", 200, fmt.Sprintf(`{"tags":[{"id":%q,"name":"出差","color":"#94a3b8","isActive":true,"usageCount":0}]}`, id))
	duplicate := failure("TagNameDuplicate", "標籤名稱已存在")
	e.want("u", "POST", "/tags", `{"name":"出差"}`, 409, duplicate)
	e.want("u", "POST", "/tags", `{"name":"","color":"bad"}`, 400, badField("name", "標籤名稱不可為空"))
	e.want("u", "POST", "/tags", `{"name":"a","color":"bad"}`, 400, badField("color", "顏色格式不正確"))
	other := e.read(201, "u", "POST", "/tags", `{"name":"b"}`)["tag"].(obj)["id"].(string)
	e.want("u", "PATCH", "/tags/"+other, `{"name":"出差"}`, 409, duplicate)
	e.want("u", "PATCH", "/tags/"+other, `{"color":null}`, 400, badField("color", "顏色格式不正確"))
	e.want("u", "PATCH", "/tags/"+id, `{"isActive":null}`, 200, fmt.Sprintf(`{"tag":{"id":%q,"name":"出差","color":"#94a3b8","isActive":false}}`, id))
	missing := failure("NotFound", "標籤不存在")
	e.want("other", "PATCH", "/tags/"+id, `{"name":"改"}`, 404, missing)
	e.want("other", "DELETE", "/tags/"+id, "", 404, missing)
	e.spend("t", "u", "expense", 5, "2026-12-01", 1, nil, nil, "")
	e.exec("INSERT INTO transaction_tag_links (transaction_id, tag_id, user_id, created_at) VALUES ('t', $1, 'u', 1)", id)
	e.want("u", "DELETE", "/tags/"+id, "", 200, `{"ok":true,"unlinked":1}`)
	if e.count("transactions") != 1 {
		t.Error("刪除標籤不能影響交易")
	}
}

// 對應「帳本清單與 /me v1」與「共享帳本新端點防護」。
func TestLedgers(t *testing.T) {
	e := setup(t)
	want := func(role string, created any) string {
		return fmt.Sprintf(`{"ledgers":[{"id":"shared","name":"家庭","isShared":true,"isPersonal":false,"role":%q,"memberCount":3,"createdAt":5},%v]}`, role, created)
	}
	list := e.read(200, "viewer", "GET", "/ledgers", "")["ledgers"].([]any)
	if len(list) != 2 {
		t.Fatalf("得到 %v", list)
	}
	personal := list[1].(obj)
	created := fmt.Sprintf(`{"id":"personal:viewer","name":%q,"isShared":false,"isPersonal":true,"role":"owner","memberCount":1,"createdAt":%.0f}`, personal["name"], personal["createdAt"])
	e.want("viewer", "GET", "/ledgers?ledgerId=absent", "", 200, want("viewer", created))
}

// 對應「預算／固定收支／統計摘要 v1」的預算與固定收支。
func TestBudgetsAndRecurring(t *testing.T) {
	e := setup(t)
	e.basics("u", "")
	e.spend("a", "u", "expense", 300, "2026-11-15", 1, "lunch", nil, "")
	e.exec("INSERT INTO budgets (id, user_id, category_id, amount, year_month, created_at, updated_at) VALUES ('b', 'u', 'food', 1000, '2026-11', 1, 2), ('c', 'u', '', 9, '2026-12', 1, 2)")
	e.want("u", "GET", "/budgets?yearMonth=2026-11", "", 200, `{"budgets":[{"id":"b","categoryId":"food","yearMonth":"2026-11","amount":1000,"used":300,"createdAt":1,"updatedAt":2}]}`)
	if got := e.read(200, "u", "GET", "/budgets?yearMonth=", "")["budgets"].([]any); len(got) != 2 {
		t.Errorf("沒有指定月份時得到 %v", got)
	}
	for _, month := range []string{"2026-13", "2026-1", "2026-11%0A", "+2026-11"} {
		e.want("u", "GET", "/budgets?yearMonth="+month, "", 400, badField("yearMonth", "月份格式無效（需為 YYYY-MM）"))
	}
	e.want("viewer", "GET", "/budgets?ledgerId=shared", "", 200, `{"budgets":[]}`)

	e.exec(`INSERT INTO recurring (id, user_id, type, amount, category_id, account_id, frequency, start_date, note, is_active, currency, fx_rate, fx_fee, exclude_from_stats, needs_attention, updated_at)
		VALUES ('r', 'u', 'expense', 500, 'lunch', NULL, 'monthly', '2026-11-01', '房租', 1, 'TWD', '1', 0, 0, 0, 3)`)
	e.want("u", "GET", "/recurring", "", 200, `{"recurring":[{"id":"r","type":"expense","amount":500,"originalAmount":500,"categoryId":"lunch","accountId":null,"frequency":"monthly","startDate":"2026-11-01",
		"note":"房租","isActive":true,"lastGenerated":null,"currency":"TWD","fxRate":"1","fxFee":0,"excludeFromStats":false,"includeInStats":true,"needsAttention":false,"nextDate":"2026-11-01","updatedAt":3}]}`)
	e.want("other", "GET", "/recurring", "", 200, `{"recurring":[]}`)
	if e.count("transactions") != 1 {
		t.Error("讀取固定收支不能入帳")
	}
}

// 對應「預算／固定收支／統計摘要 v1」的統計摘要。
func TestStats(t *testing.T) {
	e := setup(t)
	e.basics("u", "")
	e.spend("a", "u", "expense", 300.5, "2026-11-15", 1, "lunch", nil, "")
	e.spend("b", "u", "expense", 999, "2026-11-15", 1, "lunch", nil, "")
	e.exec("UPDATE transactions SET exclude_from_stats = 1 WHERE id = 'b'")
	e.spend("c", "u", "income", 5000, "2026-11-30", 1, nil, nil, "")
	e.spend("d", "u", "transfer_out", 7, "2026-11-30", 1, nil, nil, "")
	e.want("u", "GET", "/stats/summary?from=2026-11-01&to=2026-11-30", "", 200, `{"periodStart":"2026-11-01","periodEnd":"2026-11-30",
		"income":{"total":5000,"categoryBreakdown":[{"categoryId":null,"name":"（其他）","color":"#94a3b8","parentId":"__uncategorized__","parentName":"未分類","parentColor":"#94a3b8","total":5000,"isOtherGroup":true}]},
		"expense":{"total":300.5,"categoryBreakdown":[{"categoryId":"lunch","name":"lunch","color":"#112233","parentId":"food","parentName":"food","parentColor":"#112233","total":300.5,"isOtherGroup":false}]},"netTotal":4699.5}`)
	empty := `"income":{"total":0,"categoryBreakdown":[]},"expense":{"total":0,"categoryBreakdown":[]},"netTotal":0}`
	e.want("other", "GET", "/stats/summary?from=2026-11-01&to=2026-11-30", "", 200, `{"periodStart":"2026-11-01","periodEnd":"2026-11-30",`+empty)

	// 台北是 12 月 31 日，基里巴斯已經是 1 月 1 日。個人帳本看使用者的時區，不看帳本的預設值，
	// 共用帳本則看帳本的時區，不看使用者的。
	e.d.Now = func() time.Time { return time.Date(2026, 12, 31, 12, 0, 0, 0, time.UTC) }
	december, january := `{"periodStart":"2026-12-01","periodEnd":"2026-12-31",`+empty, `{"periodStart":"2027-01-01","periodEnd":"2027-01-31",`+empty
	e.want("u", "GET", "/stats/summary", "", 200, december)
	e.want("viewer", "GET", "/stats/summary?ledgerId=shared", "", 200, january)
	e.exec("UPDATE users SET timezone = 'Pacific/Kiritimati' WHERE id = 'u'")
	e.want("u", "GET", "/stats/summary?from=&to=", "", 200, january)
	e.exec("UPDATE financial_ledgers SET timezone = 'Asia/Taipei' WHERE id = 'shared'")
	e.want("u", "GET", "/stats/summary?ledgerId=shared", "", 200, december)

	bad := "日期格式無效（需為 YYYY-MM-DD）"
	e.want("u", "GET", "/stats/summary?from=bad&to=bad", "", 400, badField("from", bad))
	e.want("u", "GET", "/stats/summary?to=2026-02-30", "", 400, badField("to", bad))
	e.want("u", "GET", "/stats/summary?from=2026-12-01&to=2026-11-01", "", 400, badField("from", "起始日不可晚於結束日"))
}
