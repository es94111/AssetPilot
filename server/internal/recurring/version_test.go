package recurring_test

import (
	"fmt"
	"sync/atomic"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 有送版本才核對。修改、暫停、恢復之後的版本一定往前，時鐘往回校也一樣。
func TestExpectedVersion(t *testing.T) {
	t.Parallel()
	st := start(t, testdb.New(t), "")
	st.person("u", "Asia/Taipei")
	st.rule("u", "r", "monthly", "2030-01-01", "updated_at = 9000000000000")
	const (
		path = api + "/r"
		body = `"frequency":"monthly","startDate":"2030-01-01","amount":80}`
	)
	conflict := func(at int64) string {
		return fmt.Sprintf(`{"error":"此筆已被其他裝置修改，請重新整理後再操作","code":"OptimisticLockConflict","serverUpdatedAt":%d}`, at)
	}
	st.want("u", "PUT", path, `{"expectedUpdatedAt":5,`+body, 409, conflict(9000000000000))
	st.want("u", "PUT", path, `{"expectedUpdatedAt":9000000000000,`+body, 200, `{"ok":true}`)
	st.want("u", "PUT", path, `{"expectedUpdatedAt":9000000000000,`+body, 409, conflict(9000000000001))
	st.want("u", "PATCH", path+"/toggle", "", 200, `{"isActive":false}`)
	st.want("u", "DELETE", path, `{"expectedUpdatedAt":9000000000001}`, 409, conflict(9000000000002))
	st.want("u", "PUT", path, `{`+body, 200, `{"ok":true}`) // 舊的 App
	st.want("u", "DELETE", path, `{"expectedUpdatedAt":9000000000003}`, 200, `{"ok":true}`)
	st.want("u", "DELETE", path, `{"expectedUpdatedAt":9000000000003}`, 200, `{"ok":true}`) // 重送一次，已經不在了

	// 沒有修改時間的舊資料，畫面讀到 null，送回來等於沒有送。
	st.rule("u", "r", "monthly", "2030-01-01", "updated_at = NULL")
	st.want("u", "PUT", path, `{"expectedUpdatedAt":null,`+body, 200, `{"ok":true}`)
	st.want("u", "DELETE", path, "", 200, `{"ok":true}`)
}

// 20 個裝置拿同一個版本同時修改，只有一個成功。
// 擁有者鎖和 FOR UPDATE 各自都擋得住，所以對照組是自己讀、自己寫。
func TestSameVersionTogether(t *testing.T) {
	s := crowd(t, true)
	st := start(t, s, "")
	st.person("u", "Asia/Taipei")
	st.rule("u", "r", "monthly", "2030-01-01", "updated_at = 1000")
	var saved atomic.Int64
	gated(t, s, "recurring", testdb.Workers, func(int) {
		w := st.send("u", "PUT", api+"/r", `{"frequency":"monthly","startDate":"2030-01-01","amount":80,"expectedUpdatedAt":1000}`)
		if w.Code == 200 {
			saved.Add(1)
		} else if w.Code != 409 {
			t.Errorf("%d %s", w.Code, w.Body)
		}
	})
	if saved.Load() != 1 {
		t.Errorf("成功了 %d 次", saved.Load())
	}
	saved.Store(0)
	testdb.Exec(t, s, "UPDATE recurring SET updated_at = 1000")
	gated(t, s, "recurring", testdb.Workers, func(int) {
		if testdb.One[int](t, s, "SELECT updated_at FROM recurring WHERE id = 'r'") == 1000 {
			testdb.Exec(t, s, "UPDATE recurring SET updated_at = 2000 WHERE id = 'r'")
			saved.Add(1)
		}
	})
	if saved.Load() < 2 {
		t.Error("對照組沒有出錯，這個測試抓不到問題")
	}
}
