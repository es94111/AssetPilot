package categories_test

import (
	"fmt"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/categories"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func setup(t *testing.T) (*store.Store, *testapi.API) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	testdb.User(t, s, "other")
	return s, testapi.New(t, s, categories.Register)
}

// seed 直接寫入一個分類。
func seed(t *testing.T, s *store.Store, id, name, kind, parent string, order int) {
	t.Helper()
	testdb.Exec(t, s, `INSERT INTO categories (id, user_id, name, type, color, is_default, sort_order, parent_id)
		VALUES ($1, 'u', $2, $3, '#112233', 0, $4, $5)`, id, name, kind, order, parent)
}

func addTransaction(t *testing.T, s *store.Store, id, category string) {
	t.Helper()
	testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, currency, twd_amount, date, category_id)
		VALUES ($1, 'u', 'expense', 100, 'TWD', 100, '2026-12-01', $2)`, id, category)
}

func create(t *testing.T, a *testapi.API, body string) string {
	t.Helper()
	return testapi.Read[struct{ ID string }](t, a.Do("u", "POST", "/api/categories", body), 200).ID
}

func TestReadAndWrite(t *testing.T) {
	s, a := setup(t)
	food := create(t, a, `{"name":" 餐飲 ","type":"expense","color":"#EF4444"}`)
	lunch := create(t, a, `{"name":"午餐","type":"expense","color":"#ef4444","parentId":"`+food+`"}`)
	row := func(id, name, color string, order int, parent string) string {
		return fmt.Sprintf(`{"id":%q,"name":%q,"type":"expense","color":%q,"isDefault":false,"sortOrder":%d,"parentId":%q}`, id, name, color, order, parent)
	}
	a.Want("u", "GET", "/api/categories", "", 200, "["+row(food, "餐飲", "#EF4444", 1, "")+","+row(lunch, "午餐", "#ef4444", 2, food)+"]")
	a.Want("u", "GET", "/api/categories/"+lunch, "", 200, row(lunch, "午餐", "#ef4444", 2, food))
	a.Want("other", "GET", "/api/categories", "", 200, "[]")
	a.Want("other", "GET", "/api/categories/"+food, "", 404, `{"error":"分類不存在或無權限","code":"NotFound"}`)
	a.Want("", "GET", "/api/categories", "", 401, `{"error":"未登入"}`)

	a.Want("u", "PUT", "/api/categories/"+lunch, `{"name":"早午餐","type":"expense","color":"#000000"}`, 200, `{"ok":true,"id":"`+lunch+`"}`)
	a.Want("u", "GET", "/api/categories/"+lunch, "", 200, row(lunch, "早午餐", "#000000", 2, "")) // 沒有 parentId 就變成父分類
	a.Want("other", "PUT", "/api/categories/"+lunch, `{}`, 404, `{"error":"分類不存在或無權限","code":"NotFound"}`)

	testdb.Exec(t, s, "UPDATE categories SET color = NULL, sort_order = NULL, is_default = NULL, parent_id = NULL WHERE id = $1", lunch)
	a.Want("u", "GET", "/api/categories/"+lunch, "", 200, row(lunch, "早午餐", "null", 0, ""))
	a.Want("u", "GET", "/api/categories", "", 200, "["+row(food, "餐飲", "#EF4444", 1, "")+
		`,{"id":"`+lunch+`","name":"早午餐","type":"expense","color":null,"isDefault":false,"sortOrder":null,"parentId":""}]`) // 清單照原值輸出
	audit := testdb.One[string](t, s, "SELECT string_agg(DISTINCT result, ',' ORDER BY result) FROM ledger_audit_log")
	if n := testdb.One[int](t, s, "SELECT count(*) FROM ledger_audit_log"); n != 4 || audit != "failed,success" {
		t.Errorf("每次寫入都要留一筆帳本稽核，得到 %d 筆 %s", n, audit)
	}
}

func TestValidation(t *testing.T) {
	s, a := setup(t)
	seed(t, s, "food", "餐飲", "expense", "", 1)
	seed(t, s, "lunch", "午餐", "expense", "food", 2)
	seed(t, s, "car", "交通", "expense", "", 3)
	seed(t, s, "pay", "薪資", "income", "", 4)
	bad := func(message, field string) string {
		return fmt.Sprintf(`{"error":%q,"code":"ValidationError","field":%q}`, message, field)
	}
	for _, c := range []struct{ method, id, body, want string }{
		{"POST", "", `not json`, bad("分類名稱不可為空", "name")},
		{"POST", "", `{"name":5,"type":"x"}`, bad("分類名稱不可為空", "name")},
		{"POST", "", `{"name":"a","type":"transfer"}`, bad("分類類型不正確", "type")},
		{"POST", "", `{"name":"a","type":"income","color":"#12345"}`, bad("顏色格式不正確", "color")},
		{"POST", "", `{"name":"a","type":"income","color":"#123456","parentId":0}`, bad("父分類不存在", "parentId")},
		{"POST", "", `{"name":"a","type":"expense","color":"#123456","parentId":"lunch"}`, bad("不可在子分類底下再新增子分類", "parentId")},
		{"POST", "", `{"name":"a","type":"income","color":"#123456","parentId":"food"}`, bad("子分類類型必須與父分類相同", "type")},
		{"POST", "", `{"name":" 午餐 ","type":"expense","color":"#123456","parentId":"food"}`, bad("同父分類下名稱不可重複", "name")},
		{"POST", "", `{"name":"餐飲","type":"expense","color":"#123456","parentId":null}`, bad("同類型下父分類名稱不可重複", "name")},
		{"PUT", "/food", `{"name":"餐飲","type":"expense","color":"#123456","parentId":"food"}`, bad("分類不可設為自己的父分類", "parentId")},
		{"PUT", "/food", `{"name":"餐飲","type":"expense","color":"#123456","parentId":"car"}`, bad("已有子分類的分類不可再設為子分類", "parentId")},
		{"PUT", "/food", `{"name":"餐飲","type":"income","color":"#123456"}`, bad("子分類類型必須與父分類相同", "type")},
		{"PUT", "/car", `{"name":"餐飲","type":"expense","color":"#123456"}`, bad("同類型下父分類名稱不可重複", "name")},
	} {
		a.Want("u", c.method, "/api/categories"+c.id, c.body, 400, c.want)
	}
	create(t, a, `{"name":"餐飲","type":"income","color":"#123456"}`)  // 不同類型可以同名
	create(t, a, `{"name":"午餐","type":"expense","color":"#123456"}`) // 不同層可以同名
	a.Want("u", "PUT", "/api/categories/food", `{"name":"餐飲","type":"expense","color":"#654321"}`, 200, `{"ok":true,"id":"food"}`)
}

func TestDelete(t *testing.T) {
	s, a := setup(t)
	seed(t, s, "food", "餐飲", "expense", "", 1)
	seed(t, s, "lunch", "午餐", "expense", "food", 2)
	addTransaction(t, s, "t1", "lunch")
	a.Want("u", "DELETE", "/api/categories/lunch", "", 400, `{"error":"此子分類已有交易紀錄，不可刪除"}`)
	a.Want("u", "DELETE", "/api/categories/food", "", 400, `{"error":"子分類已有交易紀錄，父分類不可刪除"}`)
	a.Want("other", "DELETE", "/api/categories/food", "", 404, `{"error":"分類不存在或無權限","code":"NotFound"}`)
	testdb.Exec(t, s, "DELETE FROM transactions")
	a.Want("u", "DELETE", "/api/categories/food", "", 200, `{"ok":true,"deletedIds":["food","lunch"]}`)
	if n := testdb.One[int](t, s, "SELECT count(*) FROM categories"); n != 0 {
		t.Errorf("還留著 %d 個分類", n)
	}
}

// 分類改成收入時，發票品項不能再用它。
func TestUpdateClearsInvoiceItems(t *testing.T) {
	s, a := setup(t)
	seed(t, s, "food", "餐飲", "expense", "", 1)
	seed(t, s, "car", "交通", "expense", "", 2)
	testdb.Exec(t, s, `INSERT INTO expense_invoices (id, user_id, invoice_number, issue_date, issued_at, period, seller_name, seller_id, invoice_total, allocation_method)
		VALUES ('i', 'u', 'AB12345678', '2026-12-01', '2026-12-01T00:00:00Z', '11512', '店', '1', 100, 'proportional')`)
	testdb.Exec(t, s, `INSERT INTO expense_invoice_items (id, user_id, invoice_id, position, name, subtotal, adjusted_subtotal, category_id)
		VALUES ('a', 'u', 'i', 0, '便當', '60', '60', 'food'), ('b', 'u', 'i', 1, '車票', '40', '40', 'car')`)
	linked := func() string {
		return testdb.One[string](t, s, "SELECT string_agg(COALESCE(category_id, '-'), ',' ORDER BY id) FROM expense_invoice_items")
	}
	a.Want("u", "PUT", "/api/categories/food", `{"name":"三餐","type":"expense","color":"#123456"}`, 200, `{"ok":true,"id":"food"}`)
	if got := linked(); got != "food,car" {
		t.Errorf("只改名稱不應影響品項：%s", got)
	}
	a.Want("u", "PUT", "/api/categories/food", `{"name":"三餐","type":"income","color":"#123456"}`, 200, `{"ok":true,"id":"food"}`)
	if got := linked(); got != "-,car" {
		t.Errorf("品項的分類是 %s", got)
	}
}

func TestReorder(t *testing.T) {
	s, a := setup(t)
	seed(t, s, "food", "餐飲", "expense", "", 1)
	seed(t, s, "lunch", "午餐", "expense", "food", 2)
	seed(t, s, "dinner", "晚餐", "expense", "food", 3)
	seed(t, s, "pay", "薪資", "income", "", 4)
	fail := func(status int, body, message string) {
		t.Helper()
		a.Want("u", "POST", "/api/categories/reorder", body, status, fmt.Sprintf(`{"error":%q}`, message))
	}
	fail(400, `[]`, "scope 不合法")
	fail(400, `{"scope":"parents:both","items":[]}`, "scope 不合法")
	fail(400, `{"scope":"children:a\u2028b","items":[]}`, "scope 不合法")
	fail(400, `{"scope":"parents:expense","items":[]}`, "items 不可為空")
	fail(400, `{"scope":"parents:expense","items":[{"id":"food"},null]}`, "item.id 不可為空")
	fail(400, `{"scope":"parents:expense","items":[{"id":"food"},{"id":"food"}]}`, "部分分類不存在或無權限")
	fail(400, `{"scope":"children:none","items":[{"id":"lunch"}]}`, "父分類不存在")
	fail(400, `{"scope":"children:lunch","items":[{"id":"lunch"}]}`, "scope 對應的父分類不合法")
	fail(400, `{"scope":"parents:expense","items":[{"id":"lunch"}]}`, "所有分類必須屬於同一 scope（不可跨層）")
	fail(400, `{"scope":"parents:expense","items":[{"id":"pay"}]}`, "所有分類必須屬於同一 type")
	fail(400, `{"scope":"parents:expense","items":[{"id":"food","sortOrder":1.5}]}`, "sortOrder 必須為整數")
	a.Want("u", "POST", "/api/categories/reorder", `{"scope":"children:food","items":[{"id":"lunch","sortOrder":"9"},{"id":"dinner","sortOrder":"x"}]}`, 200, `{"ok":true,"updated":2}`)
	a.Want("u", "POST", "/api/categories/reorder", `{"scope":"parents:income","items":[{"id":"pay","sortOrder":-2}]}`, 200, `{"ok":true,"updated":1}`)
	if got := testdb.One[string](t, s, "SELECT string_agg(id || sort_order, ',' ORDER BY id) FROM categories"); got != "dinner0,food1,lunch9,pay-2" {
		t.Errorf("排序是 %s", got)
	}
}

func TestRestoreDefaults(t *testing.T) {
	s, a := setup(t)
	testdb.Exec(t, s, `INSERT INTO deleted_defaults (user_id, default_key, deleted_at) VALUES ('u', 'expense:餐飲', 1), ('other', 'expense:餐飲', 1)`)
	restore := func() int {
		return testapi.Read[struct{ Restored int }](t, a.Do("u", "POST", "/api/categories/restore-defaults", ""), 200).Restored
	}
	if first, saved := restore(), testdb.One[int](t, s, "SELECT count(*) FROM categories"); first == 0 || first != saved {
		t.Errorf("回報補回 %d 筆，實際 %d 筆", first, saved)
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM categories WHERE name = '餐飲'"); n != 1 {
		t.Errorf("刪除過的預設分類應補回，得到 %d 筆", n)
	}
	if again := restore(); again != 0 {
		t.Errorf("第二次又補了 %d 筆", again)
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM deleted_defaults"); n != 1 {
		t.Errorf("只應清掉自己的紀錄，剩下 %d 筆", n)
	}
}

func TestSharedLedger(t *testing.T) {
	s, a := setup(t)
	testdb.Exec(t, s, `INSERT INTO users (id, email, password_hash, display_name) VALUES ('data', 'data@example.test', 'x', 'data')`)
	testdb.Exec(t, s, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, is_shared, created_at, updated_at) VALUES ('l', '共用', 'u', 'data', 1, 1, 1)`)
	testdb.Exec(t, s, `INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES ('l', 'u', 'owner', 1), ('l', 'other', 'viewer', 1)`)
	body := `{"name":"共用","type":"expense","color":"#123456"}`
	if w := a.Do("other", "POST", "/api/categories?ledgerId=l", body); w.Code != 403 {
		t.Errorf("唯讀成員得到 %d", w.Code)
	}
	testapi.Read[struct{ ID string }](t, a.Do("u", "POST", "/api/categories?ledgerId=l", body), 200)
	if owner := testdb.One[string](t, s, "SELECT user_id FROM categories"); owner != "data" {
		t.Errorf("分類應屬於帳本的資料擁有者，得到 %s", owner)
	}
	if got := testapi.Read[[]any](t, a.Do("other", "GET", "/api/categories?ledgerId=l", ""), 200); len(got) != 1 {
		t.Errorf("唯讀成員應看得到 1 筆，得到 %d 筆", len(got))
	}
}
