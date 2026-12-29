package adminusers_test

import (
	"encoding/json"
	"fmt"
	"net/http"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func reject(message string) string { return fmt.Sprintf(`{"error":%q}`, message) }

const disabled = `{"error":"目前僅支援透過 Google 或 Passkey 登入／註冊","code":"password_auth_disabled"}`

func roleOf(t *testing.T, s *store.Store, id string) string {
	t.Helper()
	return testdb.One[string](t, s, "SELECT is_admin || ' ' || admin_role FROM users WHERE id = $1", id)
}

// lastAudit 回傳最後一筆指定操作的「角色 是否管理操作 內容」。
func lastAudit(t *testing.T, s *store.Store, action string) string {
	t.Helper()
	return testdb.One[string](t, s, `SELECT user_id || ' ' || role || ' ' || is_admin_operation || ' ' || metadata FROM data_operation_audit_log WHERE action = $1`, action)
}

func TestAdminPermissions(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testapp.User(t, s, "root", "super")
	testapp.User(t, s, "viewer", "readonly")
	testapp.User(t, s, "plain", "")
	a := testapp.New(t, s, testapp.Options{})
	for _, op := range []string{
		"GET /api/admin/users", "POST /api/admin/users", "PUT /api/admin/users/plain", "DELETE /api/admin/users/plain",
		"GET /api/admin/login-audit", "DELETE /api/admin/login-audit/x", "POST /api/admin/login-audit/batch-delete",
		"GET /api/admin/data-audit", "GET /api/admin/data-audit/export", "POST /api/admin/data-audit/purge",
		"GET /api/admin/data-audit/retention", "PUT /api/admin/data-audit/retention",
	} {
		method, path, _ := strings.Cut(op, " ")
		if w := a.Do("", method, path, nil); w.Code != http.StatusUnauthorized {
			t.Errorf("%s 沒有登入得到 %d", op, w.Code)
		}
		a.Want("plain", method, path, nil, 403, reject("需要管理員權限"))
		w := a.Do("viewer", method, path, nil)
		switch {
		case strings.HasSuffix(path, "/export"):
			if w.Code != 403 || w.Body.String() != reject("一般管理員無匯出/此項權限") {
				t.Errorf("%s 唯讀管理員得到 %d %s", op, w.Code, w.Body)
			}
		case method == "GET":
			if w.Code != 200 {
				t.Errorf("%s 唯讀管理員得到 %d %s", op, w.Code, w.Body)
			}
		case w.Code != 403 || w.Body.String() != reject("一般管理員僅具讀取權限，無法執行此操作"):
			t.Errorf("%s 唯讀管理員得到 %d %s", op, w.Code, w.Body)
		}
	}
	a.Want("root", "POST", "/api/admin/users", map[string]string{"email": "a@example.test"}, 410, disabled)
	a.Want("plain", "PUT", "/api/admin/users/root/password", nil, 410, disabled) // Node 不檢查管理員
	testdb.Exec(t, s, "UPDATE system_settings SET admin_ip_allowlist = '203.0.113.7'")
	a.Want("root", "GET", "/api/admin/users", nil, 403, reject("此 IP 不允許存取管理員功能"))
}

func TestUserRoles(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testapp.User(t, s, "root", "super")
	testapp.User(t, s, "viewer", "readonly")
	testapp.User(t, s, "plain", "")
	testdb.Exec(t, s, "UPDATE users SET admin_role = 'super', google_id = 'g-1', apple_id = 'apple-subject-plain', created_at = '2026-02-01T00:00:00.000Z' WHERE id = 'plain'") // 歷史潛伏值
	a := testapp.New(t, s, testapp.Options{})
	put := func(id string, body any, status int, want string) {
		t.Helper()
		a.Want("root", "PUT", "/api/admin/users/"+id, body, status, want)
	}
	type m = map[string]any
	user := func(id, role string) string {
		google, created := "", "2026-01-01T00:00:00.000Z"
		if id == "plain" {
			google, created = "g-1", "2026-02-01T00:00:00.000Z"
		}
		return fmt.Sprintf(`{"id":%q,"email":"%s@example.test","displayName":%q,"createdAt":%q,"googleId":%q,"appleLinked":%t,"hasPassword":false,"isAdmin":%t,"adminRole":%q,"isSuperAdmin":%t}`,
			id, id, id, created, google, id == "plain", role != "", role, role == "super")
	}
	a.Want("root", "GET", "/api/admin/users", nil, 200, "["+user("plain", "")+","+user("root", "super")+","+user("viewer", "readonly")+"]")

	put("plain", m{}, 400, reject("缺少 isAdmin（需為布林值）"))
	put("plain", m{"isAdmin": "true"}, 400, reject("缺少 isAdmin（需為布林值）"))
	put("absent", m{"isAdmin": true, "adminRole": "bad"}, 404, reject("使用者不存在"))
	for _, role := range []any{"admin", "", " superx", 1, nil, true} {
		put("plain", m{"isAdmin": true, "adminRole": role}, 400, reject("adminRole 必須為 readonly 或 super"))
		put("plain", m{"isAdmin": false, "adminRole": role}, 400, reject("adminRole 必須為 readonly 或 super"))
	}
	if got := roleOf(t, s, "plain"); got != "0 super" {
		t.Errorf("被拒絕的請求改了資料：%s", got)
	}
	put("viewer", m{"isAdmin": true}, 200, user("viewer", "readonly")) // 省略層級時保留原本的
	put("plain", m{"isAdmin": true}, 200, user("plain", "readonly"))   // 新升上來的只給最低權限
	put("plain", m{"isAdmin": true, "adminRole": " SUPER "}, 200, user("plain", "super"))
	put("plain", m{"isAdmin": true}, 200, user("plain", "super"))
	testdb.Exec(t, s, "DELETE FROM data_operation_audit_log")
	put("plain", m{"isAdmin": false, "adminRole": "super"}, 200, user("plain", ""))
	if got := roleOf(t, s, "plain"); got != "0 " {
		t.Errorf("取消管理員後留下層級：%q", got)
	}
	if got := lastAudit(t, s, "admin.user.role_change"); got != `root super_admin 1 {"target_user_id":"plain","target_email":"plain@example.test","was_admin":true,"is_admin":false,"old_role":"super","new_role":"user","self":false}` {
		t.Errorf("稽核內容 %s", got)
	}

	// 還有唯讀管理員，但只剩一位超級管理員。
	put("root", m{"isAdmin": true, "adminRole": "readonly"}, 400, reject("last_super_admin_protected"))
	put("root", m{"isAdmin": false}, 400, reject("last_super_admin_protected"))
	a.Want("root", "DELETE", "/api/admin/users/root", nil, 400, reject("last_super_admin_protected"))
	put("viewer", m{"isAdmin": false}, 200, user("viewer", ""))
	put("root", m{"isAdmin": false}, 400, reject("last_admin_protected"))
	put("root", m{"isAdmin": true, "adminRole": "readonly"}, 400, reject("last_super_admin_protected"))
	a.Want("root", "DELETE", "/api/admin/users/root", nil, 400, reject("last_admin_protected"))
	if got := roleOf(t, s, "root"); got != "1 super" {
		t.Errorf("最後一位管理員變成 %s", got)
	}
}

func TestDeleteUser(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testapp.User(t, s, "root", "super")
	testapp.User(t, s, "plain", "")
	a := testapp.New(t, s, testapp.Options{})
	a.Want("root", "DELETE", "/api/admin/users/absent", nil, 404, reject("使用者不存在"))
	testdb.Exec(t, s, "INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, is_shared, created_at, updated_at) VALUES ('l', '家', 'plain', 'ledger-data:l', 1, 0, 0)")
	a.Want("root", "DELETE", "/api/admin/users/plain", nil, 409, reject("請先移交或刪除共用帳本，再刪除帳號"))
	testdb.Exec(t, s, "UPDATE financial_ledgers SET owner_user_id = 'root' WHERE id = 'l'")
	a.Want("root", "DELETE", "/api/admin/users/plain", nil, 200, `{"ok":true}`)
	if got := lastAudit(t, s, "admin.user.delete"); got != `root super_admin 1 {"target_user_id":"plain","target_email":"plain@example.test","was_admin":false}` {
		t.Errorf("稽核內容 %s", got)
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM users WHERE id = 'plain'"); n != 0 {
		t.Error("使用者還在")
	}
}

// 兩位超級管理員同時移除對方，各送 10 個請求，最後一定要剩下一位。
func TestAdminsCannotRemoveEachOther(t *testing.T) {
	t.Parallel()
	demote, _ := json.Marshal(map[string]any{"isAdmin": false})
	readonly, _ := json.Marshal(map[string]any{"isAdmin": true, "adminRole": "readonly"})
	for name, op := range map[string]struct {
		method string
		body   []byte
	}{"取消管理員": {"PUT", demote}, "降為唯讀": {"PUT", readonly}, "刪除": {"DELETE", nil}} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			testapp.LockCases(t, "users", func(t *testing.T, s *store.Store, locked bool, send testapp.Send) {
				id := func(i int) string { return fmt.Sprintf("admin%d", i%2) }
				testapp.User(t, s, id(0), "super")
				testapp.User(t, s, id(1), "super")
				a := testapp.New(t, s, testapp.Options{})
				responses := send(a.Handler, func(i int) *http.Request {
					target := id(i + 1)
					if !locked && op.method == "DELETE" {
						// 刪除會鎖住目標與操作者兩列。關掉管理員鎖的對照組各刪自己，
						// 避免互等列鎖，才能單獨驗證最後一位管理員的人數檢查。
						target = id(i)
					}
					return a.Request(id(i), op.method, "/api/admin/users/"+target, op.body)
				})
				left := testdb.One[int](t, s, "SELECT count(*) FROM users WHERE is_admin = 1 AND admin_role = 'super'")
				codes := testdb.Statuses(responses)
				want := 0 // 對照組各自以為還有另一位，全部移除
				if locked {
					want = 1
				}
				if left != want || locked && codes[500] != 0 {
					t.Errorf("剩下 %d 位超級管理員，應為 %d 位。回應 %v", left, want, codes)
				}
			})
		})
	}
}
