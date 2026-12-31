package userdata_test

import (
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// family 建立 owner 的共用帳本「我們家」，editor 與 viewer 是成員，stranger 不是。
func family(t *testing.T) (*store.Store, *testapp.App) {
	t.Helper()
	s := testdb.New(t)
	for _, id := range []string{"owner", "editor", "viewer", "stranger"} {
		testapp.User(t, s, id, "")
	}
	testdb.Exec(t, s, "INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, is_shared, created_at, updated_at) VALUES ('l', '我們家', 'owner', 'ledger-data:l', 1, 0, 0)")
	testdb.Exec(t, s, "INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ('l', 'owner', 'owner'), ('l', 'editor', 'editor'), ('l', 'viewer', 'viewer')")
	testdb.Exec(t, s, "INSERT INTO transactions (id, user_id, type, amount, date) VALUES ('t1', 'ledger-data:l', 'expense', 1, '2026-12-01'), ('t2', 'ledger-data:l', 'expense', 1, '2026-12-01')")
	return s, testapp.New(t, s, testapp.Options{})
}

const ledgerPath = "/api/ledgers/l"

// 還原通過第一次檢查時，擁有權移交尚未提交。等到能寫入時，原擁有者已經是編輯者。
func TestRestoreAfterLedgerTransfer(t *testing.T) {
	t.Parallel()
	s, a := family(t)
	body := makeZip(t, entry{"manifest.json", manifest}, entry{"data/accounts.json", `[{"id":"new","name":"共用現金"}]`})
	r := a.Request("owner", "POST", bundlePath+"?ledgerId=l", body)
	gate, err := s.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = gate.Rollback(t.Context()) }()
	if _, err := gate.Exec(t.Context(), `
		SELECT id FROM financial_ledgers WHERE id = 'l' FOR UPDATE;
		UPDATE financial_ledgers SET owner_user_id = 'editor' WHERE id = 'l';
		UPDATE ledger_members SET role = 'editor' WHERE ledger_id = 'l' AND user_id = 'owner';
		UPDATE ledger_members SET role = 'owner' WHERE ledger_id = 'l' AND user_id = 'editor'`); err != nil {
		t.Fatal(err)
	}
	w, done := httptest.NewRecorder(), make(chan struct{})
	go func() { defer close(done); a.Handler.ServeHTTP(w, r) }()
	waitForLock(t, s)
	if err := gate.Commit(t.Context()); err != nil {
		t.Fatal(err)
	}
	<-done
	if w.Code != 400 || w.Body.String() != reject("只有共享帳本的擁有者可以備份或還原此帳本") {
		t.Errorf("得到 %d %s", w.Code, w.Body)
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM accounts WHERE id = 'new'"); n != 0 {
		t.Error("還原寫入了已移交的帳本")
	}
	if result := testdb.One[string](t, s, "SELECT result FROM data_operation_audit_log WHERE user_id = 'owner' AND action = 'restore_data_bundle'"); result != "failed" {
		t.Errorf("移交後的還原稽核為 %q", result)
	}
}

func TestDeleteLedger(t *testing.T) {
	t.Parallel()
	s, a := family(t)
	confirm := map[string]string{"confirmName": " 我們家 "}
	a.Want("stranger", "DELETE", ledgerPath, confirm, 404, reject("找不到帳本或沒有存取權"))
	a.Want("stranger", "DELETE", "/api/ledgers/none", confirm, 404, reject("找不到帳本或沒有存取權"))
	a.Want("editor", "DELETE", ledgerPath, confirm, 403, reject("沒有管理此帳本的權限"))
	a.Want("viewer", "DELETE", ledgerPath, confirm, 403, reject("沒有管理此帳本的權限"))
	a.Do("owner", "GET", "/api/ledgers", nil) // 建立個人帳本
	a.Want("owner", "DELETE", "/api/ledgers/personal:owner", map[string]string{"confirmName": "Personal ledger"}, 400, reject("個人帳本不能改名或刪除"))
	a.Want("owner", "DELETE", ledgerPath, confirm, 409, `{"error":"這本帳本還有其他成員，請先移除成員，或把帳本移交給別人","code":"ledger_has_members"}`)

	testdb.Exec(t, s, "DELETE FROM ledger_members WHERE role <> 'owner'")
	for _, body := range []any{nil, map[string]string{"confirmName": "我們"}, map[string]any{"confirmName": []string{"我們家"}, "x": 1}} {
		if w := a.Do("owner", "DELETE", ledgerPath, body); w.Code != 400 && body != nil || w.Code == 200 {
			t.Errorf("%v 得到 %d %s", body, w.Code, w.Body)
		}
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM transactions"); n != 2 {
		t.Fatalf("還沒刪除，交易剩下 %d 筆", n)
	}
	a.Want("owner", "DELETE", ledgerPath, confirm, 200, `{"success":true}`)
	if got := testdb.One[string](t, s, "SELECT user_id || ' ' || metadata FROM data_operation_audit_log WHERE action = 'ledger.delete'"); got != `owner {"ledger_name":"我們家","deleted_count":2,"ledger_id":"l"}` {
		t.Errorf("稽核內容 %s", got)
	}
	a.Want("owner", "DELETE", ledgerPath, confirm, 404, reject("找不到帳本或沒有存取權"))
	// 沒有共用帳本之後，才刪得掉帳號。
	a.Want("owner", "POST", "/api/account/delete", map[string]string{"confirmEmail": "owner@example.test"}, 200, `{"success":true}`)
}

// 寄信次數是數邀請有幾份。刪掉帳本再建一本，今天寄過的仍然要算；信裡的連結不能用了，也不會變成邀請對方看個人帳本。
func TestDeletingLedgerKeepsInviteCount(t *testing.T) {
	t.Parallel()
	s, a := family(t)
	testdb.Exec(t, s, "DELETE FROM ledger_members WHERE role <> 'owner'")
	invite := func(ledgerID string) int {
		return a.Do("owner", "POST", "/api/ledgers/"+ledgerID+"/members", map[string]string{"email": "stranger@example.test", "role": "viewer"}).Code
	}
	for n := range 3 {
		if code := invite("l"); code != 201 {
			t.Fatalf("第 %d 次邀請得到 %d", n+1, code)
		}
	}
	testdb.Exec(t, s, "UPDATE ledger_invitations SET token_hash = $1 WHERE revoked_at = 0", fmt.Sprintf("%x", sha256.Sum256([]byte(strings.Repeat("a", 64)))))
	a.Want("owner", "DELETE", ledgerPath, map[string]string{"confirmName": "我們家"}, 200, `{"success":true}`)
	a.Want("stranger", "POST", "/api/ledgers/invitations/preview", map[string]string{"token": strings.Repeat("a", 64)}, 404, reject("邀請連結無效或已失效"))
	var next struct {
		ID string `json:"id"`
	}
	if w := a.Do("owner", "POST", "/api/ledgers", map[string]string{"name": "再一本"}); w.Code != 201 || json.Unmarshal(w.Body.Bytes(), &next) != nil {
		t.Fatalf("%d %s", w.Code, w.Body)
	}
	if code := invite(next.ID); code != 429 {
		t.Errorf("刪掉帳本以後再邀請同一個人得到 %d，應為 429", code)
	}
	// 留著的只是為了計算次數，滿一天就刪除。
	left := func() int { return testdb.One[int](t, s, "SELECT count(*) FROM ledger_invitations") }
	for _, age := range []time.Duration{24*time.Hour - time.Millisecond, 2 * time.Millisecond} {
		before := left()
		testdb.Exec(t, s, "UPDATE ledger_invitations SET created_at = created_at - $1", age.Milliseconds())
		if err := a.Deps.Ledger.ForgetDeletedInvitations(t.Context()); err != nil {
			t.Fatal(err)
		}
		if gone := before - left(); gone != 0 && age > time.Hour || gone != 3 && age < time.Hour {
			t.Errorf("再過 %v 刪除了 %d 份", age, gone)
		}
	}
}

// 每一次都要確認身分，和刪除帳號同一套。名稱不對或還有成員時先說，不必白白確認一次。
func TestDeleteLedgerNeedsReauth(t *testing.T) {
	t.Parallel()
	s, a := family(t)
	a.Token("owner")
	testdb.Exec(t, s, "UPDATE login_sessions SET login_at = login_at - 300001 WHERE user_id = 'owner'")
	confirm := map[string]string{"confirmName": "我們家"}
	if w := a.Do("owner", "DELETE", ledgerPath, confirm); w.Code != 409 {
		t.Errorf("還有成員時得到 %d %s", w.Code, w.Body)
	}
	testdb.Exec(t, s, "DELETE FROM ledger_members WHERE role <> 'owner'")
	a.Want("owner", "DELETE", ledgerPath, confirm, 403, `{"error":"這個帳號還沒有 Google 或 Passkey 可以確認身分，請先在帳號設定新增 Passkey，再操作一次","reauthRequired":false}`)
	testdb.Exec(t, s, "INSERT INTO passkey_credentials (credential_id, user_id, public_key, algorithm) VALUES ('p', 'owner', 'k', 'ES256')")
	a.Want("owner", "DELETE", ledgerPath, confirm, 403, `{"error":"為了安全，請重新登入，並在五分鐘內再操作一次","reauthRequired":true}`)
	a.Want("owner", "DELETE", ledgerPath, map[string]string{"confirmName": "x"}, 400, reject("請輸入正確的帳本名稱以確認刪除"))
	if n := testdb.One[int](t, s, "SELECT count(*) FROM financial_ledgers WHERE id = 'l'"); n != 1 {
		t.Error("沒有確認身分就刪除了")
	}
}

// 通過檢查之後、等鎖的期間登入被撤銷（本人在別處救回帳號），就不能刪除。
func TestRevokedSessionCannotDeleteLedger(t *testing.T) {
	t.Parallel()
	s, a := family(t)
	testdb.Exec(t, s, "DELETE FROM ledger_members WHERE role <> 'owner'")
	r := a.Request("owner", "DELETE", ledgerPath, map[string]string{"confirmName": "我們家"})
	gate, err := s.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = gate.Rollback(t.Context()) }()
	if err := store.LockOwner(t.Context(), gate, "stocks", "ledger-data:l"); err != nil {
		t.Fatal(err)
	}
	w, done := httptest.NewRecorder(), make(chan struct{})
	go func() { defer close(done); a.Handler.ServeHTTP(w, r) }()
	waitForLock(t, s)
	if err := a.Deps.Auth.RevokeAllSessions(t.Context(), s.Pool, "owner"); err != nil {
		t.Fatal(err)
	}
	if err := gate.Commit(t.Context()); err != nil {
		t.Fatal(err)
	}
	<-done
	if n := testdb.One[int](t, s, "SELECT count(*) FROM transactions"); w.Code != 401 || n != 2 || strings.Contains(w.Body.String(), "success") {
		t.Errorf("得到 %d %s，剩下 %d 筆", w.Code, w.Body, n)
	}
}

// 23 小時前寄的邀請，刪掉帳本以後今天仍然要算。
func TestDeletingLedgerKeepsWholeDay(t *testing.T) {
	t.Parallel()
	s, a := family(t)
	testdb.Exec(t, s, "DELETE FROM ledger_members WHERE role <> 'owner'")
	a.Do("owner", "POST", "/api/ledgers/l/members", map[string]string{"email": "stranger@example.test", "role": "viewer"})
	testdb.Exec(t, s, "UPDATE ledger_invitations SET created_at = created_at - $1", (23 * time.Hour).Milliseconds())
	a.Want("owner", "DELETE", ledgerPath, map[string]string{"confirmName": "我們家"}, 200, `{"success":true}`)
	if n := testdb.One[int](t, s, "SELECT count(*) FROM ledger_invitations"); n != 1 {
		t.Errorf("留下 %d 份，應為 1", n)
	}
}
