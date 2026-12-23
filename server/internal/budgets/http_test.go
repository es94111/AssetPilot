package budgets_test

import (
	"fmt"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/budgets"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const (
	noBudget = `{"error":"預算不存在或無權限","code":"NotFound"}`
	noGoal   = `{"error":"目標不存在或無權限","code":"NotFound"}`
	conflict = `{"error":"該月份此分類已存在預算，請改為編輯既有預算","code":"Conflict"}`
)

func bad(field, message string) string {
	return fmt.Sprintf(`{"error":%q,"code":"ValidationError","field":%q}`, message, field)
}

// seed 建立使用者 u、other、viewer，以及 u 和 viewer 共用的帳本 L，帳本資料屬於 data。
func seed(t *testing.T, s *store.Store) *testapi.API {
	t.Helper()
	for _, id := range []string{"u", "other", "viewer", "data"} {
		testdb.User(t, s, id)
	}
	testdb.Exec(t, s, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at)
		VALUES ('L', '家用', 'u', 'data', 'America/Los_Angeles', 1, 1)`)
	testdb.Exec(t, s, `INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ('L', 'u', 'owner'), ('L', 'viewer', 'viewer')`)
	testdb.Exec(t, s, `INSERT INTO categories (id, user_id, name, type, parent_id) VALUES
		('food', 'u', '餐飲', 'expense', ''), ('lunch', 'u', '午餐', 'expense', 'food'), ('car', 'u', '交通', 'expense', NULL),
		('pay', 'u', '薪資', 'income', ''), ('home', 'data', '居家', 'expense', ''), ('theirs', 'other', '別人的', 'expense', '')`)
	testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name, currency, initial_balance) VALUES
		('bank', 'u', '銀行', 'TWD', 1000), ('others', 'other', '別人的', 'TWD', 0)`)
	return testapi.New(t, s, budgets.Register)
}

func setup(t *testing.T) (*store.Store, *testapi.API) {
	s := testdb.New(t)
	return s, seed(t, s)
}

// pay 新增交易，twd 是台幣金額。原幣金額故意不同，用錯欄位就會算錯。
func pay(t *testing.T, s *store.Store, owner, kind, date, category string, twd float64, extra string) {
	t.Helper()
	id := fmt.Sprint(owner, kind, date, category, twd, extra)
	testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, twd_amount, date, category_id)
		VALUES ($1, $2, $3, 7, $4, $5, $6)`, id, owner, kind, twd, date, category)
	if extra != "" {
		testdb.Exec(t, s, "UPDATE transactions SET "+extra+" WHERE id = $1", id)
	}
}

// 每一種交易的金額各佔一個位元，合計就看得出算進了哪些。
func TestUsed(t *testing.T) {
	s, _ := setup(t)
	pay(t, s, "u", "expense", "2026-11-01", "food", 1, "")
	pay(t, s, "u", "expense", "2026-11-30", "lunch", 2, "")
	pay(t, s, "u", "expense", "2026-11-15", "car", 4, "")
	pay(t, s, "u", "expense", "2026-11-15", "food", 8, "is_fx_fee = 1") // 海外手續費也是支出
	pay(t, s, "u", "expense", "2026-11-15", "food", 16, "category_id = NULL")
	pay(t, s, "u", "expense", "2026-11-15", "gone", 32, "")
	pay(t, s, "u", "expense", "2026-11-15", "food", 1024, "exclude_from_stats = 1")
	pay(t, s, "u", "expense", "2026-11-15", "food", 2048, "exclude_from_stats = NULL") // Node 的條件是 = 0
	pay(t, s, "u", "income", "2026-11-15", "food", 4096, "")
	pay(t, s, "u", "transfer_out", "2026-11-15", "food", 8192, "")
	pay(t, s, "u", "expense", "2026-10-31", "food", 16384, "")
	pay(t, s, "u", "expense", "2026-12-01", "food", 32768, "")
	pay(t, s, "other", "expense", "2026-11-15", "food", 65536, "")
	for i, c := range []struct {
		category, month any
		used            float64
	}{
		{nil, "2026-11", 1 + 2 + 4 + 8 + 16 + 32},
		{"", "2026-11", 1 + 2 + 4 + 8 + 16 + 32},
		{"food", "2026-11", 1 + 2 + 8},
		{"lunch", "2026-11", 2},
		{"car", "2026-11", 4},
		{"gone", "2026-11", 32}, // 分類已刪除
		{"food", "2026-10", 16384},
		{"food", "2026-09", 0},
		{"lunch", nil, 0}, // 舊資料沒有月份
	} {
		id := fmt.Sprint("b", i)
		testdb.Exec(t, s, `INSERT INTO budgets (id, user_id, category_id, year_month, amount, created_at) VALUES ($1, 'u', $2, $3, 500, $4)`, id, c.category, c.month, i)
		list, err := budgets.List(t.Context(), s.Pool, "u", "")
		if err != nil || len(list) != i+1 {
			t.Fatal(list, err)
		}
		for _, b := range list {
			if b.ID == id && (b.Used != c.used || b.Amount != 500 || *b.CreatedAt != int64(i) || b.UpdatedAt != nil) {
				t.Errorf("%v %v 得到 %+v，已用應為 %v", c.category, c.month, b, c.used)
			}
		}
	}
	if list, err := budgets.List(t.Context(), s.Pool, "u", "2026-10"); err != nil || len(list) != 1 || list[0].ID != "b6" {
		t.Errorf("指定月份得到 %+v %v", list, err)
	}
}

// 從舊版升級的資料庫沒有金額檢查，可能留有 NaN。
func TestUsedInUpgradedDatabase(t *testing.T) {
	s, a := setup(t)
	testdb.Exec(t, s, `ALTER TABLE transactions DROP CONSTRAINT transactions_twd_amount_nonnegative`)
	testdb.Exec(t, s, `ALTER TABLE budgets DROP CONSTRAINT budgets_amount_check`)
	pay(t, s, "u", "expense", "2026-11-01", "food", 1, "twd_amount = 'NaN'")
	testdb.Exec(t, s, `INSERT INTO budgets (id, user_id, category_id, year_month, amount) VALUES ('b', 'u', 'food', '2026-11', 5)`)
	a.Want("u", "GET", "/api/budgets", "", 200, `[{"id":"b","categoryId":"food","yearMonth":"2026-11","amount":5,"used":0,"createdAt":null,"updatedAt":null}]`)
	a.Want("u", "POST", "/api/budgets", `{"amount":"NaN","yearMonth":"2026-11"}`, 400, bad("amount", "預算金額必須為正整數"))
	a.Want("u", "POST", "/api/budgets", `{"amount":"Infinity","yearMonth":"2026-11"}`, 400, bad("amount", "預算金額必須為正整數"))
}

func TestBudgetReadAndWrite(t *testing.T) {
	s, a := setup(t)
	pay(t, s, "u", "expense", "2026-11-03", "lunch", 120.5, "")
	created := testapi.Read[struct {
		OK bool
		ID string
	}](t, a.Do("u", "POST", "/api/budgets", `{"categoryId":"food","amount":"1500","yearMonth":"2026-11"}`), 200)
	if !created.OK {
		t.Error("ok 應為 true")
	}
	path := "/api/budgets/" + created.ID
	at := testdb.One[int64](t, s, "SELECT created_at FROM budgets WHERE updated_at = created_at AND period = 'monthly' AND year IS NULL AND month IS NULL")
	a.Want("u", "GET", path, "", 200, fmt.Sprintf(`{"id":%q,"categoryId":"food","yearMonth":"2026-11","amount":1500,"createdAt":%d,"updatedAt":%d}`, created.ID, at, at))
	a.Want("u", "GET", "/api/budgets?yearMonth=2026-11", "", 200,
		fmt.Sprintf(`[{"id":%q,"categoryId":"food","yearMonth":"2026-11","amount":1500,"used":120.5,"createdAt":%d,"updatedAt":%d}]`, created.ID, at, at))
	a.Want("u", "GET", "/api/budgets?yearMonth=invalid", "", 200, "[]")
	a.Want("other", "GET", "/api/budgets", "", 200, "[]")
	a.Want("", "GET", "/api/budgets", "", 401, `{"error":"未登入"}`)

	updated := testapi.Read[struct{ UpdatedAt int64 }](t, a.Do("u", "PUT", path, `{"amount":20,"month":"2026-12"}`), 200).UpdatedAt // 舊欄位名稱
	a.Want("u", "GET", path, "", 200, fmt.Sprintf(`{"id":%q,"categoryId":null,"yearMonth":"2026-12","amount":20,"createdAt":%d,"updatedAt":%d}`, created.ID, at, updated))
	if updated <= at {
		t.Errorf("更新時間 %d 沒有晚於 %d", updated, at)
	}

	for _, method := range []string{"GET", "PUT", "DELETE"} { // 找不到比輸入錯誤先回報
		a.Want("other", method, path, "", 404, noBudget)
		a.Want("u", method, "/api/budgets/missing", "", 404, noBudget)
	}
	a.Want("u", "DELETE", path, "", 200, `{"ok":true}`)
	a.Want("u", "DELETE", path, "", 404, noBudget)
}

func TestBudgetValidation(t *testing.T) {
	s, a := setup(t)
	testdb.Exec(t, s, `INSERT INTO budgets (id, user_id, category_id, year_month, amount) VALUES
		('mine', 'u', 'car', '2026-01', 5), ('food', 'u', 'food', '2026-11', 5), ('all', 'u', NULL, '2026-11', 5), ('theirs', 'other', 'car', '2026-11', 5)`)
	amount, month := bad("amount", "預算金額必須為正整數"), bad("yearMonth", "月份格式無效（需為 YYYY-MM）")
	category := bad("categoryId", "分類不存在或無權限")
	for _, c := range []struct {
		body   string
		status int
		want   string
	}{
		{`not json`, 400, amount},
		{`{"amount":0,"yearMonth":"x"}`, 400, amount},
		{`{"amount":1.5}`, 400, amount},
		{`{"amount":-1}`, 400, amount},
		{`{"amount":"abc"}`, 400, amount},
		{`{"amount":1,"categoryId":"nope"}`, 400, month},
		{`{"amount":1,"yearMonth":"2026-13"}`, 400, month},
		{`{"amount":1,"yearMonth":"2026-1"}`, 400, month},
		{`{"amount":1,"yearMonth":"2026-11\n"}`, 400, month},
		{`{"amount":1,"yearMonth":202611}`, 400, month},
		{`{"amount":1,"yearMonth":"2026-11","categoryId":"nope"}`, 400, category},
		{`{"amount":1,"yearMonth":"2026-11","categoryId":"theirs"}`, 400, category},
		{`{"amount":1,"yearMonth":"2026-11","categoryId":5}`, 400, category},
		{`{"amount":1,"yearMonth":"2026-11","categoryId":"food"}`, 409, conflict},
		{`{"amount":1,"yearMonth":"2026-11"}`, 409, conflict},
		{`{"amount":1,"yearMonth":"2026-11","categoryId":""}`, 409, conflict},
	} {
		a.Want("u", "POST", "/api/budgets", c.body, c.status, c.want)
		a.Want("u", "PUT", "/api/budgets/mine", c.body, c.status, c.want)
	}
	a.Want("u", "POST", "/api/budgets", `{"amount":1,"month":"2026-11"}`, 400, month) // 只有修改接受 month
	if n := testdb.One[int](t, s, "SELECT count(*) FROM budgets"); n != 4 {
		t.Errorf("被拒絕後有 %d 筆預算", n)
	}
	testapi.Read[struct{}](t, a.Do("u", "PUT", "/api/budgets/food", `{"amount":9,"yearMonth":"2026-11","categoryId":"food"}`), 200) // 不和自己衝突
	testapi.Read[struct{}](t, a.Do("u", "POST", "/api/budgets", `{"amount":9,"yearMonth":"2026-11","categoryId":"car"}`), 200)      // 別人的不算
	testapi.Read[struct{}](t, a.Do("u", "POST", "/api/budgets", `{"amount":9,"yearMonth":"2026-11","categoryId":"pay"}`), 200)      // 不限支出分類
}

func TestSharedLedger(t *testing.T) {
	s, a := setup(t)
	header := []string{"X-Ledger-Id", "L"}
	for _, c := range []struct{ path, body string }{
		{"/api/budgets", `{"categoryId":"home","amount":5,"yearMonth":"2026-11"}`},
		{"/api/goals", `{"name":"沙發","targetAmount":5,"targetDate":"2027-01-01","categoryId":"home"}`},
	} {
		w := a.Do("u", "POST", c.path, c.body, header...)
		id := testapi.Read[struct{ ID string }](t, w, w.Code).ID
		if w.Code >= 300 {
			t.Fatalf("擁有者新增得到 %d %s", w.Code, w.Body)
		}
		if w = a.Do("viewer", "GET", c.path+"/"+id, "", header...); w.Code != 200 {
			t.Errorf("唯讀成員讀取得到 %d %s", w.Code, w.Body)
		}
		if list := testapi.Read[[]struct{ ID string }](t, a.Do("viewer", "GET", c.path, "", header...), 200); len(list) != 1 || list[0].ID != id {
			t.Errorf("唯讀成員的清單 %v", list)
		}
		if list := testapi.Read[[]struct{ ID string }](t, a.Do("u", "GET", c.path, ""), 200); len(list) != 0 {
			t.Errorf("帳本資料出現在個人清單 %v", list)
		}
		for _, r := range [][2]string{{"POST", c.path}, {"PUT", c.path + "/" + id}, {"DELETE", c.path + "/" + id}} {
			if w = a.Do("viewer", r[0], r[1], c.body, header...); w.Code != 403 {
				t.Errorf("唯讀成員 %s 得到 %d %s", r[0], w.Code, w.Body)
			}
		}
		if w = a.Do("other", "GET", c.path, "", header...); w.Code != 404 {
			t.Errorf("非成員得到 %d %s", w.Code, w.Body)
		}
	}
	if got := testdb.One[string](t, s, "SELECT concat(b.user_id, ' ', g.user_id, ' ', g.start_date) FROM budgets b, savings_goals g"); got != "data data 2026-12-22" {
		t.Errorf("應屬於帳本，起算日用帳本的時區，得到 %s", got)
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM ledger_audit_log WHERE ledger_id = 'L' AND actor_user_id = 'u' AND result = 'success'"); n != 2 {
		t.Errorf("稽核應記在操作者名下，得到 %d 筆", n)
	}
}
