package userdata_test

import (
	"crypto/sha256"
	"errors"
	"fmt"
	"net/http"
	"slices"
	"strings"
	"sync"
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
	testdb.Exec(t, s, `INSERT INTO login_attempt_logs (id, user_id, email, login_at, ip_address, is_success) VALUES ('ok', 'victim', 'victim@example.test', 1, '', 1),
		('email-only', '', 'victim@example.test', 1, '', 0), ('stranger', '', 'stranger@example.test', 1, '', 0), ('blank', '', '', 1, '', 0)`)
	testdb.Exec(t, s, `UPDATE system_settings SET report_schedule_user_ids = '["friend","victim","x"]'`)
	return s
}

func removeUser(t *testing.T, s *store.Store, id string) error {
	t.Helper()
	a := testapp.New(t, s, testapp.Options{})
	_, err := userdata.DeleteUser(t.Context(), a.Deps, id, func(pgx.Tx, dbq.AdminUserRow) error { return nil }, nil)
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
	if got := strings.Join(added, "\n"); len(added) != 5 || !strings.Contains(got, "apple_grants {") || !strings.Contains(got, `ledger_invitations {"id": "i"`) || !strings.Contains(got, "login_attempt_logs {") ||
		!strings.Contains(got, `"report_schedule_user_ids": "[\"friend\",\"x\"]"`) {
		t.Errorf("更動的資料列：\n%s", got)
	}
	hashed := fmt.Sprintf(" %x", sha256.Sum256([]byte("victim@example.test")))
	if got := query(t, s, "SELECT user_id || ' ' || email FROM login_attempt_logs WHERE id LIKE '%victim' OR id IN ('ok', 'email-only')"); len(got) != 2 ||
		got[0] != hashed || got[1] != hashed {
		t.Errorf("登入失敗紀錄應去識別化，成功的應刪除：%q", got)
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM accounts WHERE id = 'shared-account'") +
		testdb.One[int](t, s, "SELECT count(*) FROM ledger_members WHERE ledger_id = 'shared'"); n != 2 {
		t.Error("共用帳本的帳戶與其他成員應該留著")
	}
}

// ADM-06：每張表留下與刪除的資料和 Node 相同，只差 Node 漏刪的三張表，以及它不認得的手機通知。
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
	// Apple 的撤銷佇列由 Go 實作，交由 TestDeleteQueuesAppleGrants 核對。
	withoutApple := func(store *store.Store) []string {
		rows := dump(t, store)
		return slices.DeleteFunc(rows, func(row string) bool { return strings.HasPrefix(row, "apple_grants ") })
	}
	onlyNode, onlyGo := diff(withoutApple(byNode), withoutApple(byGo))
	missed := map[string]int{}
	for _, row := range onlyNode {
		table, _, _ := strings.Cut(row, " ")
		missed[table]++
	}
	if len(onlyGo) > 0 || len(missed) != 4 || missed["push_devices"] != 1 || missed["api_tokens"] != 1 || missed["webhook_subscriptions"] != 1 || missed["webhook_deliveries"] != 1 {
		t.Errorf("只在 Node：%v\n只在 Go：%v", onlyNode, onlyGo)
	}
}

func TestDeleteQueuesAppleGrants(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testapp.User(t, s, "owner", "")
	testapp.User(t, s, "another-owner", "")
	testdb.Exec(t, s, `INSERT INTO apple_grants (id, user_id, client_id, refresh_secret) VALUES
		('g1', 'owner', 'native', 'stub-cipher-one'),
		('g2', 'owner', 'web', 'stub-cipher-two'),
		('g3', 'another-owner', 'web', 'stub-cipher-three')`)
	a := testapp.New(t, s, testapp.Options{})
	a.Want("owner", "POST", "/api/account/delete", map[string]string{"confirmEmail": "owner@example.test"}, 200, `{"success":true}`)
	if n := testdb.One[int](t, s, "SELECT count(*) FROM apple_grants WHERE user_id IS NULL AND revoke_deadline > 0 AND ((client_id = 'native' AND refresh_secret = 'stub-cipher-one') OR (client_id = 'web' AND refresh_secret = 'stub-cipher-two'))"); n != 2 {
		t.Fatalf("原生和網頁授權都需保留撤銷所需密文，得到 %d 筆", n)
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM apple_grants WHERE user_id = 'another-owner' AND revoke_deadline = 0"); n != 1 {
		t.Fatalf("別人的授權應保留，得到 %d 筆", n)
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
	a.Want("late", "POST", path, confirm("late"), 403, `{"error":"這個帳號還沒有 Google 或 Passkey 可以確認身分，請先在帳號設定新增 Passkey，再操作一次","reauthRequired":false}`)
	testdb.Exec(t, s, "INSERT INTO passkey_credentials (credential_id, user_id, public_key, algorithm) VALUES ('p', 'late', 'k', 'ES256')")
	a.Want("late", "POST", path, confirm("late"), 403, `{"error":"為了安全，請重新登入，並在五分鐘內再操作一次","reauthRequired":true}`)
	a.Want("plain", "POST", path, nil, 400, reject("請輸入正確的帳號電子信箱以確認刪除"))
	a.Want("plain", "POST", path, confirm("late"), 400, reject("請輸入正確的帳號電子信箱以確認刪除"))
	a.Want("owner", "POST", path, confirm("owner"), 409, reject("請先移交或刪除共用帳本，再刪除帳號"))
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
	testapp.LockCases(t, "users", func(t *testing.T, s *store.Store, locked bool, send testapp.Send) {
		id := func(i int) string { return fmt.Sprintf("admin%d", i%2) }
		testapp.User(t, s, id(0), "super")
		testapp.User(t, s, id(1), "super")
		a := testapp.New(t, s, testapp.Options{})
		codes := testdb.Statuses(send(a.Handler, func(i int) *http.Request {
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

// bucket 代替 S3，前 fail 次刪除連不上。
type bucket struct {
	mu            sync.Mutex
	fail, deletes int
}

func (*bucket) SimulatesNetwork() {}

func (b *bucket) RoundTrip(r *http.Request) (*http.Response, error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	if b.fail--; b.fail >= 0 {
		return nil, errors.New("儲存服務暫時連不上")
	}
	b.deletes++
	return &http.Response{StatusCode: 204, Header: http.Header{}, Body: http.NoBody, Request: r}, nil
}

// 刪除帳號時 S3 剛好連不上：短暫中斷會重試。一直連不上時帳號仍會刪除，
// 稽核與管理員的回應要寫下還有幾張照片、在哪個位置，之後才找得到。
func TestDeletedPhotosInS3(t *testing.T) {
	t.Parallel()
	const total = 5
	for name, c := range map[string]struct{ fail, left int }{"短暫中斷": {4, 0}, "一直連不上": {1 << 30, total}} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			s := testdb.New(t)
			testapp.User(t, s, "root", "super")
			for _, id := range []string{"u1", "u2"} {
				testapp.User(t, s, id, "")
				testdb.Exec(t, s, `INSERT INTO transaction_attachments (id, user_id, transaction_id, storage, object_key, filename, mime_type, byte_size, created_at)
					SELECT $1 || i, $1, 'tx', 's3', 'assetpilot/transaction-photos/' || $1 || '/tx/私人收據' || i || '.jpg', 'a', 'image/jpeg', 1, 1 FROM generate_series(1, $2::int) i`, id, total)
			}
			store := &bucket{fail: c.fail}
			a := testapp.New(t, s, testapp.Options{HTTP: store, Env: map[string]string{
				"MEGA_S4_ACCESS_KEY_ID": "id", "MEGA_S4_SECRET_ACCESS_KEY": "secret", "MEGA_S4_BUCKET": "photos",
			}})
			answer, left := `{"ok":true}`, ""
			if c.left > 0 {
				answer = `{"ok":true,"photosNotDeleted":5,"photosKeyPrefix":"assetpilot/transaction-photos/u1/","warning":"帳號已刪除，但有 5 張照片還留在 S3，請到儲存空間刪除 assetpilot/transaction-photos/u1/ 開頭的檔案"}`
				left = `,"storage":"s3","object_key":"assetpilot/transaction-photos/%s/","errors":5`
			}
			a.Want("root", "DELETE", "/api/admin/users/u1", nil, 200, answer)
			a.Want("u2", "POST", "/api/account/delete", map[string]string{"confirmEmail": "u2@example.test"}, 200, `{"success":true}`)
			for action, want := range map[string]string{
				"admin.user.delete":   `{"target_user_id":"u1","target_email":"u1@example.test","was_admin":false` + strings.ReplaceAll(left, "%s", "u1") + `}`,
				"account.self_delete": `{"target_user_id":"u2","target_email":"u2@example.test","was_admin":false,"self":true` + strings.ReplaceAll(left, "%s", "u2") + `}`,
			} {
				if got := testdb.One[string](t, s, "SELECT metadata FROM data_operation_audit_log WHERE action = $1", action); got != want {
					t.Errorf("稽核內容 %s\n應為 %s", got, want)
				}
			}
			if want := 2 * (total - c.left); store.deletes != want {
				t.Errorf("刪掉 %d 個物件，應為 %d 個", store.deletes, want)
			}
			if n := testdb.One[int](t, s, "SELECT count(*) FROM users"); n != 1 {
				t.Error("帳號沒有刪除")
			}
		})
	}
}
