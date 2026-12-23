package userdata_test

import (
	"crypto/sha256"
	"fmt"
	"net/http"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/userdata"
)

func reject(message string) string { return fmt.Sprintf(`{"error":%q}`, message) }

// people 建立要刪除的 victim 和留下來的 friend。兩人每張表都有資料，
// victim 還參加了 friend 的共用帳本，並留下操作紀錄。
func people(t *testing.T) *store.Store {
	t.Helper()
	s := testdb.New(t)
	fill(t, s, "victim")
	fill(t, s, "friend")
	testdb.Exec(t, s, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at, updated_at)
		VALUES ('shared', '家', 'friend', 'ledger-data:shared', 'Asia/Taipei', 1, 1, 1)`)
	testdb.Exec(t, s, `INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES ('shared', 'friend', 'owner', 1), ('shared', 'victim', 'editor', 1)`)
	testdb.Exec(t, s, `INSERT INTO ledger_invitations (id, ledger_id, email, role, token_hash, invited_by, created_at, expires_at) VALUES ('i', 'shared', 'new@example.test', 'viewer', 'h', 'victim', 1, 1)`)
	testdb.Exec(t, s, `INSERT INTO ledger_audit_log (id, ledger_id, actor_user_id, actor_email, actor_role, action, result, created_at) VALUES ('la', 'shared', 'victim', 'victim@example.test', 'editor', 'POST /api/accounts', 'success', 1)`)
	testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name) VALUES ('shared-account', 'ledger-data:shared', '共用現金')`)
	testdb.Exec(t, s, `INSERT INTO login_attempt_logs (id, user_id, email, login_at, ip_address, is_success) VALUES ('ok', 'victim', 'victim@example.test', 1, '', 1)`)
	testdb.Exec(t, s, `UPDATE system_settings SET report_schedule_user_ids = '["friend","victim","x"]'`)
	return s
}

func removeUser(t *testing.T, s *store.Store, id string) error {
	t.Helper()
	a := testapp.New(t, s, testapp.Options{})
	_, err := userdata.DeleteUser(t.Context(), a.Deps, id, func(pgx.Tx, dbq.AdminUserRow) error { return nil })
	return err
}

// 掃過所有資料表，被刪除的人不能留下任何一列，其他人的資料不能少。
func TestDeleteLeavesNothingBehind(t *testing.T) {
	t.Parallel()
	s := people(t)
	before := dump(t, s)
	seeded := map[string]bool{}
	for _, row := range before {
		if table, data, _ := strings.Cut(row, " "); strings.Contains(data, "victim") {
			seeded[table] = true
		}
	}
	for _, table := range impersonal {
		seeded[table] = true
	}
	for _, table := range tableNames(t, s) {
		if !seeded[table] {
			t.Errorf("%s 沒有測試資料，無法確認會不會留下個資", table)
		}
	}

	if err := removeUser(t, s, "victim"); err != nil {
		t.Fatal(err)
	}
	after := dump(t, s)
	// Node 也保留這兩張：別人帳本的操作紀錄，以及去識別化的登入失敗紀錄（下面另外核對）。
	kept := map[string]bool{"ledger_audit_log": true, "login_attempt_logs": true}
	for _, row := range after {
		if table, data, _ := strings.Cut(row, " "); strings.Contains(data, "victim") && !kept[table] {
			t.Errorf("留下個資：%s", row)
		}
	}
	removed, added := diff(before, after)
	for _, row := range removed {
		if !strings.Contains(row, "victim") {
			t.Errorf("刪掉別人的資料：%s", row)
		}
	}
	if got := strings.Join(added, "\n"); len(added) != 3 || !strings.Contains(got, `ledger_invitations {"id": "i"`) || !strings.Contains(got, "login_attempt_logs {") ||
		!strings.Contains(got, `"report_schedule_user_ids": "[\"friend\",\"x\"]"`) {
		t.Errorf("更動的資料列：\n%s", got)
	}
	if got := query(t, s, "SELECT user_id || ' ' || email FROM login_attempt_logs WHERE id LIKE '%victim' OR id = 'ok'"); len(got) != 1 ||
		got[0] != fmt.Sprintf(" %x", sha256.Sum256([]byte("victim@example.test"))) {
		t.Errorf("登入失敗紀錄應去識別化，成功的應刪除：%q", got)
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM accounts WHERE id = 'shared-account'") +
		testdb.One[int](t, s, "SELECT count(*) FROM ledger_members WHERE ledger_id = 'shared'"); n != 2 {
		t.Error("共用帳本的帳戶與其他成員應該留著")
	}
}

// ADM-06：每張表留下與刪除的資料和 Node 相同，只差 Node 漏刪的三張表。
func TestDeleteMatchesNode(t *testing.T) {
	t.Parallel()
	byNode, byGo := people(t), people(t)
	done := make(chan []nodeResult, 1)
	go func() { done <- node(t, byNode, t.TempDir(), step{Action: "delete", UserID: "victim"}) }()
	node(t, byGo, t.TempDir()) // 只執行 initDB()，兩邊的起點才相同
	if err := removeUser(t, byGo, "victim"); err != nil {
		t.Fatal(err)
	}
	if out := <-done; out[0].Error != "" {
		t.Fatal(out[0].Error)
	}
	onlyNode, onlyGo := diff(dump(t, byNode), dump(t, byGo))
	missed := map[string]int{}
	for _, row := range onlyNode {
		table, _, _ := strings.Cut(row, " ")
		missed[table]++
	}
	if len(onlyGo) > 0 || len(missed) != 3 || missed["api_tokens"] != 1 || missed["webhook_subscriptions"] != 1 || missed["webhook_deliveries"] != 1 {
		t.Errorf("只在 Node：%v\n只在 Go：%v", onlyNode, onlyGo)
	}
}

func TestDeleteAccount(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	for id, role := range map[string]string{"root": "super", "viewer": "readonly", "plain": "", "late": "", "owner": ""} {
		testapp.User(t, s, id, role)
	}
	testdb.Exec(t, s, "INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, is_shared, created_at, updated_at) VALUES ('l', '家', 'owner', 'ledger-data:l', 1, 0, 0)")
	a := testapp.New(t, s, testapp.Options{})
	const path = "/api/account/delete"
	confirm := func(id string) map[string]string {
		return map[string]string{"confirmEmail": " " + strings.ToUpper(id) + "@example.test "}
	}

	a.Token("late")
	testdb.Exec(t, s, "UPDATE login_sessions SET login_at = login_at - 300001 WHERE user_id = 'late'")
	a.Want("late", "POST", path, confirm("late"), 403, `{"error":"需要重新驗證身分","reauthRequired":true}`)
	a.Want("plain", "POST", path, nil, 400, reject("請輸入正確的帳號電子信箱以確認刪除"))
	a.Want("plain", "POST", path, confirm("late"), 400, reject("請輸入正確的帳號電子信箱以確認刪除"))
	a.Want("owner", "POST", path, confirm("owner"), 409, reject("請先將共享帳本移交給其他成員，再刪除帳號"))
	a.Want("root", "POST", path, confirm("root"), 400, reject("系統至少需保留一位超級管理員，請先指定其他超級管理員"))
	a.Want("viewer", "DELETE", "/api/account/settings/delete", confirm("viewer"), 200, `{"success":true}`)
	if got := testdb.One[string](t, s, "SELECT user_id || ' ' || role || ' ' || is_admin_operation || ' ' || metadata FROM data_operation_audit_log WHERE action = 'account.self_delete'"); got !=
		`viewer admin 1 {"target_user_id":"viewer","target_email":"viewer@example.test","was_admin":true,"self":true}` {
		t.Errorf("稽核內容 %s", got)
	}
	a.Want("root", "POST", path, nil, 400, reject("系統至少需保留一位管理員，請先指定其他管理員"))

	w := a.Do("plain", "POST", path, confirm("plain"))
	if w.Code != 200 || w.Body.String() != `{"success":true}` || w.Header().Get("Set-Cookie") != "authToken=; Path=/; Expires=Thu, 01 Jan 1970 00:00:00 GMT" {
		t.Errorf("得到 %d %s，Set-Cookie=%s", w.Code, w.Body, w.Header().Get("Set-Cookie"))
	}
	if left := strings.Join(query(t, s, "SELECT id FROM users ORDER BY id"), ","); left != "late,owner,root" {
		t.Errorf("剩下 %s", left)
	}
	if w := a.Do("plain", "POST", path, confirm("plain")); w.Code != 401 {
		t.Errorf("已刪除的帳號仍可操作：%d %s", w.Code, w.Body)
	}
}

// 兩位超級管理員同時刪除自己的帳號，最後一定要剩下一位。
func TestLastTwoAdminsDeleteThemselves(t *testing.T) {
	t.Parallel()
	testdb.LockCases(t, []string{"users"}, func(t *testing.T, s *store.Store, locked bool) {
		id := func(i int) string { return fmt.Sprintf("admin%d", i%2) }
		testapp.User(t, s, id(0), "super")
		testapp.User(t, s, id(1), "super")
		a := testapp.New(t, s, testapp.Options{})
		codes := testdb.Statuses(testdb.Contend(t, s, a.Handler, func(i int) *http.Request {
			return a.Request(id(i), "POST", "/api/account/delete", map[string]string{"confirmEmail": id(i) + "@example.test"})
		}))
		left, want := testdb.One[int](t, s, "SELECT count(*) FROM users"), 0
		if locked {
			want = 1
		}
		if left != want || locked && codes[500] != 0 {
			t.Errorf("剩下 %d 位，應為 %d 位。回應 %v", left, want, codes)
		}
	})
}
