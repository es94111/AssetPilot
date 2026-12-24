package adminusers_test

import (
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 偷到超級管理員的舊登入時，不能把自己的帳號升成管理員。本人之後撤銷登入也沒有用，
// 攻擊者的帳號仍是超級管理員，還能降級本人、匯出整個資料庫。刪除別人也要確認。降級與維持原狀不必確認。
func TestOldLoginCannotPromoteOrDelete(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testapp.User(t, s, "root", "super")
	a := testapp.New(t, s, testapp.Options{})
	a.Token("root")
	testdb.Exec(t, s, "INSERT INTO passkey_credentials (credential_id, user_id, public_key, algorithm, created_at) VALUES ('p', 'root', 'k', 'ES256', '2026-12-24')")
	testdb.Exec(t, s, "UPDATE login_sessions SET login_at = login_at - 300001")
	const refused = `{"error":"為了安全，請重新登入，並在五分鐘內再操作一次","reauthRequired":true,"reauth":"passkey"}`
	for i, c := range []struct {
		name, role string
		body       map[string]any
		promotes   bool
	}{
		{"一般使用者升為超級管理員", "", map[string]any{"isAdmin": true, "adminRole": "super"}, true},
		{"一般使用者升為一般管理員", "", map[string]any{"isAdmin": true, "adminRole": "readonly"}, true},
		{"沒有指定層級", "", map[string]any{"isAdmin": true}, true},
		{"一般管理員升為超級管理員", "readonly", map[string]any{"isAdmin": true, "adminRole": "super"}, true},
		{"超級管理員維持原狀", "super", map[string]any{"isAdmin": true, "adminRole": "super"}, false},
		{"超級管理員降為一般管理員", "super", map[string]any{"isAdmin": true, "adminRole": "readonly"}, false},
		{"一般管理員停用", "readonly", map[string]any{"isAdmin": false}, false},
		{"一般使用者維持原狀", "", map[string]any{"isAdmin": false}, false},
	} {
		id := "friend" + string(rune('a'+i))
		testapp.User(t, s, id, c.role)
		before := roleOf(t, s, id)
		w := a.Do("root", "PUT", "/api/admin/users/"+id, c.body)
		if c.promotes && (w.Code != 403 || w.Body.String() != refused || roleOf(t, s, id) != before) {
			t.Errorf("%s：得到 %d %s，現在是 %s", c.name, w.Code, w.Body, roleOf(t, s, id))
		}
		if !c.promotes && w.Code != 200 {
			t.Errorf("%s：得到 %d %s", c.name, w.Code, w.Body)
		}
	}
	a.Want("root", "DELETE", "/api/admin/users/friendh", nil, 403, refused)
	if n := testdb.One[int](t, s, "SELECT count(*) FROM users WHERE id = 'friendh'"); n != 1 {
		t.Error("沒有確認身分就刪除了別人的帳號")
	}
	a.Want("root", "PUT", "/api/admin/users/friendb", map[string]any{"isAdmin": true, "adminRole": "bad"}, 400, reject("adminRole 必須為 readonly 或 super"))
	a.Want("root", "PUT", "/api/admin/users/nobody", map[string]any{"isAdmin": true}, 404, reject("使用者不存在"))
	testdb.Exec(t, s, "UPDATE login_sessions SET login_at = login_at + 1")
	if w := a.Do("root", "PUT", "/api/admin/users/frienda", map[string]any{"isAdmin": true, "adminRole": "super"}); w.Code != 200 {
		t.Errorf("五分鐘內登入過：得到 %d %s", w.Code, w.Body)
	}
	a.Want("root", "DELETE", "/api/admin/users/friendh", nil, 200, `{"ok":true}`)
}
