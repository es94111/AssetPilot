package budgets_test

import (
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

type goal struct {
	ID, Name, StartDate, TargetDate                  string
	AccountID, CategoryID                            *string
	TargetAmount, ContributedAmount, RemainingAmount float64
	SavedAtStart                                     *float64
	Achieved                                         bool
	CreatedAt, UpdatedAt                             int64
}

func TestGoalReadAndWrite(t *testing.T) {
	s, a := setup(t)
	pay(t, s, "u", "income", "2026-12-23", "pay", 50, "account_id = 'bank', amount = 50")
	pay(t, s, "u", "income", "2026-12-24", "pay", 9000, "account_id = 'bank', amount = 9000") // 未來的收入不能提前計入
	g := testapi.Read[goal](t, a.Do("u", "POST", "/api/goals", `{"name":" 裝潢 ","targetAmount":"5000","targetDate":"2027-12-31","accountId":"bank"}`), 201)
	if g.Name != "裝潢" || g.StartDate != "2026-12-23" || g.TargetAmount != 5000 || g.ContributedAmount != 1050 || g.RemainingAmount != 3950 ||
		g.AccountID == nil || *g.AccountID != "bank" || g.CategoryID != nil || g.CreatedAt == 0 || g.CreatedAt != g.UpdatedAt || g.SavedAtStart == nil || *g.SavedAtStart != 1050 {
		t.Errorf("新增得到 %+v", g)
	}
	path := "/api/goals/" + g.ID
	testdb.Exec(t, s, "UPDATE savings_goals SET start_date = '2026-11-01', created_at = 5")
	pay(t, s, "u", "expense", "2026-10-31", "food", 1, "") // 起算日之前
	pay(t, s, "u", "expense", "2026-11-01", "food", 2, "")
	pay(t, s, "u", "expense", "2026-12-23", "lunch", 4, "")
	pay(t, s, "u", "expense", "2026-12-23", "food", 8, "exclude_from_stats = 1")
	pay(t, s, "u", "expense", "2026-12-24", "food", 16, "")
	edited := testapi.Read[goal](t, a.Do("u", "PUT", path, `{"name":"進修","targetAmount":60,"targetDate":"2027-06-30","categoryId":"food"}`), 200)
	if edited.Name != "進修" || edited.StartDate != "2026-11-01" || edited.ContributedAmount != 6 || edited.AccountID != nil ||
		edited.CategoryID == nil || *edited.CategoryID != "food" || edited.CreatedAt != 5 || edited.UpdatedAt <= g.UpdatedAt || edited.SavedAtStart == nil || *edited.SavedAtStart != 0 {
		t.Errorf("修改得到 %+v", edited)
	}
	same := func(got string) {
		t.Helper()
		a.Want("u", "GET", path, "", 200, got)
	}
	single := a.Do("u", "GET", path, "").Body.String()
	same(single)
	a.Want("u", "GET", "/api/goals", "", 200, "["+single+"]")
	a.Want("other", "GET", "/api/goals", "", 200, "[]")
	a.Want("", "GET", "/api/goals", "", 401, `{"error":"未登入"}`)
	for _, method := range []string{"GET", "PUT", "DELETE"} { // 找不到比輸入錯誤先回報
		a.Want("other", method, path, "", 404, noGoal)
		a.Want("u", method, "/api/goals/missing", "", 404, noGoal)
	}
	a.Want("u", "DELETE", path, "", 200, `{"ok":true}`)
	a.Want("u", "DELETE", path, "", 404, noGoal)
}

func TestGoalValidation(t *testing.T) {
	s, a := setup(t)
	testdb.Exec(t, s, `INSERT INTO savings_goals (id, user_id, name, target_amount, target_date, start_date, account_id, category_id, created_at, updated_at)
		VALUES ('g', 'u', '目標', 5, '2027-01-01', '2026-01-01', '', '', 1, 1)`)
	const rest = `"name":"a","targetAmount":100,"targetDate":"2028-06-30"`
	account, category := bad("accountId", "帳戶不存在或無權限"), bad("categoryId", "分類不存在或無權限")
	for _, c := range [][2]string{
		{`not json`, bad("name", "目標名稱為必填")},
		{`{"name":"a","targetAmount":0,"targetDate":"2028-06-30"}`, bad("targetAmount", "目標金額必須為 1–1000000000 的正整數")},
		{`{"name":"a","targetAmount":100,"targetDate":"2028-06-31"}`, bad("targetDate", "目標日期格式無效（需為 YYYY-MM-DD）")},
		{`{` + rest + `,"accountId":"x","categoryId":"y"}`, bad("categoryId", "綁定帳戶與分類僅能擇一")},
		{`{` + rest + `,"accountId":"nope"}`, account},
		{`{` + rest + `,"accountId":"others"}`, account},
		{`{` + rest + `,"categoryId":"nope"}`, category},
		{`{` + rest + `,"categoryId":"theirs"}`, category},
		{`{` + rest + `,"categoryId":"pay"}`, category}, // 只能綁定支出分類
	} {
		a.Want("u", "POST", "/api/goals", c[0], 400, c[1])
		a.Want("u", "PUT", "/api/goals/g", c[0], 400, c[1])
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM savings_goals WHERE name = '目標' AND updated_at = 1"); n != 1 {
		t.Error("被拒絕的請求改到了資料")
	}
	testapi.Read[goal](t, a.Do("u", "POST", "/api/goals", `{`+rest+`}`), 201) // 可以不綁定
}
