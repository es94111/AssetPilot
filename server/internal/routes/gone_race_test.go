package routes_test

import (
	"crypto/sha256"
	"encoding/hex"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// invite 邀請 memberyi 加入這本帳本，回傳信裡的權杖。
func (v *goneSite) invite(owner string) string {
	v.t.Helper()
	token := strings.Repeat("ab", 32)
	sum := sha256.Sum256([]byte(token))
	testdb.Exec(v.t, v.s, `INSERT INTO ledger_invitations (id, ledger_id, email, role, token_hash, invited_by, created_at, expires_at, accepted_at, revoked_at)
		VALUES ('join-' || $1, $1, 'memberyi@example.test', 'editor', $2, 'yi', 1, $3, 0, 0)`, isoLedger(owner), hex.EncodeToString(sum[:]), int64(1)<<50)
	return token
}

// 刪除還沒提交時接受邀請：邀請失效，不會加入一本不存在的帳本。
func TestAcceptWhileDeleting(t *testing.T) {
	t.Parallel()
	v := goneNew(t)
	owner := v.ledger()
	body := `{"token":"` + v.invite(owner) + `"}`
	var w *httptest.ResponseRecorder
	deleted := v.during(owner, func() {
		w = v.send("memberyi", "POST /api/ledgers/invitations/accept", "/api/ledgers/invitations/accept", body)
	})
	if deleted.Code != 200 || w.Code != 404 || !strings.Contains(w.Body.String(), "邀請連結無效或已失效") {
		t.Errorf("刪除 %d，接受邀請 %d %s", deleted.Code, w.Code, w.Body)
	}
	for _, line := range v.leftovers(owner) {
		t.Errorf("留下 %s", line)
	}
}

// 對方先加入、還沒提交時刪除：要等對方加入完，再因為還有其他成員而拒絕，資料都還在。
func TestDeleteWhileAccepting(t *testing.T) {
	t.Parallel()
	v := goneNew(t)
	owner := v.ledger()
	r := v.deletion(owner)
	before := v.leftovers(owner)
	joining, err := v.s.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = joining.Rollback(t.Context()) }()
	for _, sql := range []string{"SELECT 1 FROM financial_ledgers WHERE id = $1 FOR NO KEY UPDATE", "INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES ($1, 'memberyi', 'viewer', 1)"} {
		if _, err := joining.Exec(t.Context(), sql, isoLedger(owner)); err != nil {
			t.Fatal(err)
		}
	}
	w := httptest.NewRecorder()
	deleted := start(func() { v.Handler.ServeHTTP(w, r) })
	if !v.blocked(1, deleted) {
		t.Fatalf("刪除沒有等對方加入：%d %s", w.Code, w.Body)
	}
	if err := joining.Commit(t.Context()); err != nil {
		t.Fatal(err)
	}
	if <-deleted; w.Code != 409 || !strings.Contains(w.Body.String(), `"code":"ledger_has_members"`) {
		t.Errorf("得到 %d %s", w.Code, w.Body)
	}
	if gone, _ := isoDiff(before, v.leftovers(owner)); len(gone) > 0 {
		t.Errorf("沒有刪除，資料卻不見了：%q", gone)
	}
}

// 寫入已經開始、還沒提交時刪除：不論寫入拿的是哪一把鎖，刪除都要等它做完，連它寫的一起刪。
func TestDeleteWaitsForWrites(t *testing.T) {
	t.Parallel()
	v := goneNew(t)
	for _, domain := range []string{"accounts", "categories", "recurring", "transactions", "stocks", "expense-invoices", "budgets", "goals", "exchange-rates", "reconciliation-profiles"} {
		owner := v.ledger()
		writing, err := v.s.Pool.Begin(t.Context())
		if err != nil {
			t.Fatal(err)
		}
		if err := store.LockOwner(t.Context(), writing, domain, owner); err != nil {
			t.Fatal(err)
		}
		if _, err := writing.Exec(t.Context(), "INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at) VALUES ($1, 'NEW', 1, 1)", owner); err != nil {
			t.Fatal(err)
		}
		w, r := httptest.NewRecorder(), v.deletion(owner)
		deleted := start(func() { v.Handler.ServeHTTP(w, r) })
		waited := v.blocked(1, deleted)
		if err := writing.Commit(t.Context()); err != nil {
			t.Fatal(err)
		}
		if <-deleted; !waited || w.Code != 200 {
			t.Errorf("%s：有沒有等 %v，得到 %d %s", domain, waited, w.Code, w.Body)
		}
		for _, line := range v.leftovers(owner) {
			t.Errorf("%s 留下 %s", domain, line)
		}
	}
}

// 按了兩次刪除：第二次等第一次做完，得到 404，不會記成刪了兩次。
func TestDeleteLedgerTwice(t *testing.T) {
	t.Parallel()
	v := goneNew(t)
	owner := v.ledger()
	second, r := httptest.NewRecorder(), v.deletion(owner)
	first := v.during(owner, func() { v.Handler.ServeHTTP(second, r) })
	if n := testdb.One[int](t, v.s, "SELECT count(*) FROM data_operation_audit_log WHERE action = 'ledger.delete'"); first.Code != 200 || second.Code != 404 || n != 1 {
		t.Errorf("第一次 %d，第二次 %d %s，稽核 %d 筆", first.Code, second.Code, second.Body, n)
	}
}
