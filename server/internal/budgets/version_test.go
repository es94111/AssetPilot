package budgets_test

import (
	"net/http"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const stale = `{"error":"此筆已被其他裝置修改，請重新整理後再操作","code":"OptimisticLockConflict","serverUpdatedAt":`

// 版本放在未來，確認時鐘往回校時修改後的版本仍然往前。
func versioned(t *testing.T, s *store.Store) {
	testdb.Exec(t, s, `INSERT INTO budgets (id, user_id, year_month, amount, created_at, updated_at) VALUES ('x', 'u', '2026-11', 5, 1, 9000000000000), ('old', 'u', '2026-10', 5, NULL, NULL)`)
	testdb.Exec(t, s, `INSERT INTO savings_goals (id, user_id, name, target_amount, target_date, start_date, created_at, updated_at)
		VALUES ('x', 'u', 'a', 5, '2027-01-01', '2026-01-01', 1, 9000000000000)`)
}

func TestExpectedVersion(t *testing.T) {
	s, a := setup(t)
	versioned(t, s)
	for _, c := range []struct{ table, path, body string }{
		{"budgets", "/api/budgets/x", `"amount":6,"yearMonth":"2026-11"}`},
		{"savings_goals", "/api/goals/x", `"name":"b","targetAmount":6,"targetDate":"2027-01-01"}`},
	} {
		version := func() string {
			return testdb.One[string](t, s, "SELECT updated_at::text FROM "+c.table+" WHERE id = 'x'")
		}
		conflict := func(at string) string { return stale + at + "}" }
		a.Want("u", "PUT", c.path, `{"expectedUpdatedAt":8999999999999,`+c.body, 409, conflict("9000000000000"))
		a.Want("u", "PUT", c.path, `{"expectedUpdatedAt":8999999999999}`, 409, conflict("9000000000000")) // 比輸入錯誤先回報
		a.Want("u", "PUT", c.path, `{"expectedUpdatedAt":"abc",`+c.body, 400, `{"error":"請帶 expected_updated_at","code":"MissingExpectedUpdatedAt"}`)
		if w := a.Do("u", "PUT", c.path, `{"expectedUpdatedAt":9000000000000,`+c.body); w.Code != 200 {
			t.Errorf("%s 用目前的版本得到 %d %s", c.path, w.Code, w.Body)
		}
		if got := version(); got != "9000000000001" {
			t.Errorf("%s 修改後的版本是 %s", c.path, got)
		}
		// 舊的 App 不送版本，照舊能改，拿著舊版本的人之後也會知道。
		if w := a.Do("u", "PUT", c.path, `{`+c.body); w.Code != 200 {
			t.Errorf("%s 沒有送版本得到 %d %s", c.path, w.Code, w.Body)
		}
		a.Want("u", "DELETE", c.path, `{"expectedUpdatedAt":9000000000001}`, 409, conflict("9000000000002"))
		a.Want("u", "DELETE", c.path, `{"expectedUpdatedAt":9000000000002}`, 200, `{"ok":true}`)
	}
	// 沒有修改時間的舊資料，畫面讀到 null，送回來等於沒有送。
	a.Want("u", "DELETE", "/api/budgets/old", `{"expectedUpdatedAt":null}`, 200, `{"ok":true}`)
}

// 預算更新的回應帶著新的版本，畫面拿它接著修改不能被當成別人改的。
func TestBudgetReturnsNewVersion(t *testing.T) {
	s, a := setup(t)
	versioned(t, s)
	const body = `"amount":6,"yearMonth":"2026-11"}`
	a.Want("u", "PUT", "/api/budgets/x", `{`+body, 200, `{"ok":true,"id":"x","updatedAt":9000000000001}`)
	a.Want("u", "PUT", "/api/budgets/x", `{"expectedUpdatedAt":9000000000001,`+body, 200, `{"ok":true,"id":"x","updatedAt":9000000000002}`)
}

// 20 個裝置拿同一個版本，同時修改只有一個成功。
func TestSameVersionTogether(t *testing.T) {
	for _, c := range []struct{ table, path, body string }{
		{"budgets", "/api/budgets/x", `{"amount":6,"yearMonth":"2026-11","expectedUpdatedAt":9000000000000}`},
		{"savings_goals", "/api/goals/x", `{"name":"b","targetAmount":6,"targetDate":"2027-01-01","expectedUpdatedAt":9000000000000}`},
	} {
		t.Run(c.table, func(t *testing.T) {
			lockCases(t, func(t *testing.T, s *store.Store, a *testapi.API, locked bool) {
				versioned(t, s)
				got := testdb.Statuses(send(t, s, a, c.table, func(int) *http.Request { return a.Request("u", "PUT", c.path, c.body) }))
				if locked && (got[200] != 1 || got[409] != testdb.Workers-1) {
					t.Errorf("上鎖後應只有一個成功，得到 %v", got)
				}
				if !locked && got[200] < 2 {
					t.Errorf("對照組沒有重現互相覆蓋，這個測試抓不到問題：%v", got)
				}
			})
		})
	}
}
