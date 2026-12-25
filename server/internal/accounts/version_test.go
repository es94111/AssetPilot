package accounts

import (
	"fmt"
	"net/http"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 甲讀到版本 V 之後，乙在同一毫秒先改了帳戶。甲再拿 V 送出修改必須得到 409。
func TestAccountVersionAdvances(t *testing.T) {
	a := newSite(t)
	v := testNow.UnixMilli()
	a.account("jia", "bank", "銀行", 100, "2026-01-01", fmt.Sprintf("updated_at = %d", v))
	body := `{"name":"%s","initialBalance":%d,"expectedUpdatedAt":%d}`
	a.ok(200, "PUT", "/api/accounts/bank", fmt.Sprintf(body, "乙", 5000, v))
	status, out := a.call("PUT", "/api/accounts/bank", fmt.Sprintf(body, "甲", 100, v))
	if status != 409 {
		t.Errorf("甲拿舊版本修改得到 %d %v，應為 409。乙設定的初始餘額 5000 被改回 100", status, out)
	}
}

// 還款計畫：有送版本才核對，修改後的版本一定往前。舊的 App 不送，照舊能改能刪。
func TestPlanVersion(t *testing.T) {
	a := newSite(t)
	v := testNow.UnixMilli()
	insert := fmt.Sprintf(`INSERT INTO repayment_plans (id, user_id, name, principal, periods, start_date, created_at, updated_at) VALUES ('p', 'jia', '貸款', 100, 2, '2026-01-01', 1, %d)`, v)
	testdb.Exec(t, a.s, insert)
	const path = plansPath + "/p"
	body := `{"name":"%s","principal":200,"periods":2,"startDate":"2026-01-01","expectedUpdatedAt":%d}`
	conflict := `{"error":"此筆已被其他裝置修改，請重新整理後再操作","code":"OptimisticLockConflict","serverUpdatedAt":%d}`
	if got := a.ok(200, "PUT", path, fmt.Sprintf(body, "乙", v))["updatedAt"]; got != float64(v+1) {
		t.Errorf("修改後的版本是 %v，應為 %d", got, v+1)
	}
	a.want(409, fmt.Sprintf(conflict, v+1), "PUT", path, fmt.Sprintf(body, "甲", v))
	a.want(409, fmt.Sprintf(conflict, v+1), "DELETE", path, fmt.Sprintf(`{"expectedUpdatedAt":%d}`, v))
	a.ok(200, "PUT", path, `{"name":"舊的 App","principal":200,"periods":2,"startDate":"2026-01-01"}`)
	a.want(409, fmt.Sprintf(conflict, v+2), "PUT", path, fmt.Sprintf(body, "甲", v+1))
	a.want(200, `{"ok":true}`, "DELETE", path, fmt.Sprintf(`{"expectedUpdatedAt":%d}`, v+2))
	testdb.Exec(t, a.s, insert)
	a.want(200, `{"ok":true}`, "DELETE", path, "")
}

// 20 個裝置拿同一個版本修改同一個計畫，只有第一個成功。
func TestPlanSameVersion(t *testing.T) {
	testdb.LockCases(t, []string{"repayment_plans"}, func(t *testing.T, s *store.Store, locked bool) {
		a := contendSite(t, s)
		testdb.Exec(t, s, `INSERT INTO repayment_plans (id, user_id, name, principal, periods, start_date, created_at, updated_at) VALUES ('p', 'jia', '貸款', 100, 2, '2026-01-01', 1, 1000)`)
		got := testdb.Statuses(testdb.Contend(t, s, a.h, func(i int) *http.Request {
			return request("jia", "PUT", plansPath+"/p", fmt.Sprintf(`{"name":"裝置 %d","principal":200,"periods":2,"startDate":"2026-01-01","expectedUpdatedAt":1000}`, i))
		}))
		if locked && (got[200] != 1 || got[409] != testdb.Workers-1) {
			t.Errorf("上鎖後應只有一次修改成功，得到 %v", got)
		}
		if !locked && got[200] < 2 {
			t.Errorf("對照組沒有重現互相覆蓋，這個測試抓不到問題：%v", got)
		}
	})
}
