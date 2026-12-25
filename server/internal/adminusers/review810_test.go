package adminusers_test

import (
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 8.1.0 審查：分級以前的管理員 admin_role 是 NULL 或空字串，寫入前多確認一次登入後，結果不能改變。
func TestReview810LegacyAdmins(t *testing.T) {
	t.Parallel()
	for _, role := range []string{"NULL", "''", "'super'"} {
		s := testdb.New(t)
		testapp.User(t, s, "root", "super")
		testapp.User(t, s, "friend", "")
		testapp.User(t, s, "gone", "")
		testdb.Exec(t, s, "UPDATE users SET admin_role = "+role+" WHERE id = 'root'")
		a := testapp.New(t, s, testapp.Options{})
		promote := a.Do("root", "PUT", "/api/admin/users/friend", map[string]any{"isAdmin": true, "adminRole": "super"})
		self := a.Do("root", "PUT", "/api/admin/users/root", map[string]any{"isAdmin": true, "adminRole": "super"})
		remove := a.Do("root", "DELETE", "/api/admin/users/gone", nil)
		t.Logf("admin_role %s：升級 %d，改自己 %d，刪除 %d", role, promote.Code, self.Code, remove.Code)
		if promote.Code != 200 || self.Code != 200 || remove.Code != 200 {
			t.Errorf("admin_role %s：%s %s %s", role, promote.Body, self.Body, remove.Body)
		}
		// 刪除自己：還有另一位超級管理員，應可完成。
		if w := a.Do("root", "DELETE", "/api/admin/users/root", nil); w.Code != 200 {
			t.Errorf("admin_role %s：刪除自己 %d %s", role, w.Code, w.Body)
		}
	}
}
