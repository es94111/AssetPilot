package ledger

import (
	"context"
	"errors"
	"fmt"
	"maps"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// racingTx 在第一次寫入前呼叫 pause。對照組另外拿掉帳本的列鎖。
type racingTx struct {
	pgx.Tx
	locked bool
	pause  func()
}

func (tx *racingTx) QueryRow(ctx context.Context, sql string, args ...any) pgx.Row {
	if !tx.locked {
		sql = strings.ReplaceAll(sql, "FOR NO KEY UPDATE", "")
	}
	return tx.Tx.QueryRow(ctx, sql, args...)
}

func (tx *racingTx) Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error) {
	if tx.pause != nil && !strings.Contains(sql, "pg_advisory_xact_lock") {
		tx.pause()
		tx.pause = nil
	}
	return tx.Tx.Exec(ctx, sql, args...)
}

// patience 是等其他交易的上限。上鎖時其他交易進不來，一定會等滿。
const patience = 500 * time.Millisecond

func waitFor(c <-chan struct{}) {
	select {
	case <-c:
	case <-time.After(patience):
	}
}

// meeting 回傳一個會合點，n 個都到了才一起繼續。
func meeting(n int) func() {
	var arrived atomic.Int32
	all := make(chan struct{})
	return func() {
		if arrived.Add(1) == int32(n) {
			close(all)
		}
		waitFor(all)
	}
}

// race 同時執行 20 個成員異動，回傳各狀態碼的次數。
// 每個交易檢查完、寫入前都先會合，對照組才會每次都重現錯誤，不受電腦忙碌影響。
func race(t *testing.T, s *store.Store, locked bool, change func(tx pgx.Tx, i int) error) map[int]int {
	t.Helper()
	meet := meeting(testdb.Workers)
	statuses := make([]int, testdb.Workers)
	testdb.Together(testdb.Workers, func(i int) { statuses[i] = attempt(t, s, locked, meet, func(tx pgx.Tx) error { return change(tx, i) }) })
	out := map[int]int{}
	for _, status := range statuses {
		out[status]++
	}
	return out
}

func attempt(t *testing.T, s *store.Store, locked bool, pause func(), change func(tx pgx.Tx) error) int {
	t.Helper()
	err := s.InTx(t.Context(), func(tx pgx.Tx) error { return change(&racingTx{tx, locked, pause}) })
	var rejected *httpapi.RejectError
	switch {
	case err == nil:
		return 200
	case errors.As(err, &rejected):
		return rejected.Response.Status
	case locked:
		t.Error(err)
	}
	return 500
}

// crowd 建立乙擁有的 A、B 兩本帳本，甲和 m0 到 m19 都是 A 的編輯者。
func crowd(t *testing.T, s *store.Store) testService {
	t.Helper()
	svc := newService(t, s, nil)
	for _, id := range []string{"yi", "jia"} {
		testdb.User(t, s, id)
	}
	addLedger(t, s, "A", "data-A", "UTC", "yi")
	addLedger(t, s, "B", "data-B", "UTC", "yi")
	addMember(t, s, "A", "jia", "editor")
	for i := range testdb.Workers {
		testdb.User(t, s, fmt.Sprintf("m%d", i))
		addMember(t, s, "A", fmt.Sprintf("m%d", i), "editor")
	}
	return svc
}

func audits(t *testing.T, s *store.Store, action string) int {
	t.Helper()
	return testdb.One[int](t, s, "SELECT count(*) FROM ledger_audit_log WHERE action = $1", action)
}

// consistent 檢查帳本有沒有剛好一位擁有者，而且和帳本登記的相同。
func consistent(t *testing.T, s *store.Store) bool {
	t.Helper()
	return testdb.One[bool](t, s, `SELECT (SELECT array_agg(user_id) FROM ledger_members WHERE ledger_id = 'A' AND role = 'owner') = ARRAY[owner_user_id]
		IS TRUE FROM financial_ledgers WHERE id = 'A'`)
}

// CON-09：同一個人手上有 20 個有效邀請，同時接受只能加入一次，其餘邀請保持未使用。已經加入的人得到相同的結果，不是錯誤。
func TestAcceptOnce(t *testing.T) {
	testdb.LockCases(t, []string{"ledger_invitations", "ledger_members"}, func(t *testing.T, s *store.Store, locked bool) {
		svc := crowd(t, s)
		removeMember(t, s, "A", "jia")
		for i := range testdb.Workers {
			addInvite(t, s, fmt.Sprintf("i%d", i), "A", "jia@example.test", "editor", fmt.Sprint(i))
		}
		got := race(t, s, locked, func(tx pgx.Tx, i int) error {
			return joinOnly(svc.join(t.Context(), tx, user("jia", "UTC"), dbq.LedgerInvitation{ID: fmt.Sprintf("i%d", i), LedgerID: "A", Email: "jia@example.test", Role: "editor"}))
		})
		used := testdb.One[int](t, s, "SELECT count(*) FROM ledger_invitations WHERE accepted_at > 0")
		t.Log(got, used)
		if locked && (!maps.Equal(got, map[int]int{200: 20}) || used != 1 || audits(t, s, "invitation.accepted") != 1) {
			t.Errorf("結果 %v，用掉 %d 個邀請", got, used)
		}
		if !locked && got[500] == 0 {
			t.Error("對照組沒有重現重複加入的錯誤")
		}
	})
}

// 同一個連結從 HTTP 同時送出 20 次。這裡就算少了帳本的鎖，邀請的條件更新也會擋住，所以沒有對照組。
func TestAcceptSameLinkOnce(t *testing.T) {
	s := testdb.NewSize(t, testdb.Workers)
	testdb.SlowWrites(t, s, "ledger_invitations", "ledger_members")
	testdb.Warm(t, s, testdb.Workers)
	svc := crowd(t, s)
	removeMember(t, s, "A", "jia")
	token := strings.Repeat("a", 64)
	addInvite(t, s, "i", "A", "jia@example.test", "viewer", token)
	got := testdb.Statuses(testdb.Contend(t, s, routesOf(svc, &outbox{}), func(int) *http.Request {
		r := httptest.NewRequest("POST", "/api/ledgers/invitations/accept", strings.NewReader(`{"token":"`+token+`"}`))
		r.Header.Set("Cookie", "authToken=jia")
		return r
	}))
	members := testdb.One[int](t, s, "SELECT count(*) FROM ledger_members WHERE ledger_id = 'A' AND user_id = 'jia'")
	if got[200] != 20 || members != 1 || audits(t, s, "invitation.accepted") != 1 {
		t.Errorf("結果 %v，成員 %d 筆", got, members)
	}
}

// 開啟連結時仍有效，等到可以加入時剛好滿七天。
func TestInvitationExpiresWhileWaitingForLedger(t *testing.T) {
	t.Parallel()
	s, svc, h, box := management(t)
	if w := call(h, "yi", "POST", "/api/ledgers/A/members", `{"email":"stranger@example.test","role":"editor"}`); w.Code != 201 {
		t.Fatalf("邀請失敗：%d %s", w.Code, w.Body)
	}
	body := `{"token":"` + box.token(t) + `"}`
	gate, err := s.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = gate.Rollback(t.Context()) }()
	if err := dbq.New(gate).LedgerLock(t.Context(), "A"); err != nil {
		t.Fatal(err)
	}
	done := make(chan *httptest.ResponseRecorder, 1)
	go func() { done <- call(h, "stranger", "POST", "/api/ledgers/invitations/accept", body) }()
	waitForLock(t, s)
	svc.clock.set(svc.now().Add(invitationTTL))
	if err := gate.Commit(t.Context()); err != nil {
		t.Fatal(err)
	}
	expect(t, <-done, 404, message("邀請連結無效或已失效"))
	if testdb.One[int64](t, s, "SELECT accepted_at FROM ledger_invitations") != 0 ||
		testdb.One[int](t, s, "SELECT count(*) FROM ledger_members WHERE ledger_id = 'A' AND user_id = 'stranger'") != 0 ||
		audits(t, s, "invitation.accepted") != 0 {
		t.Error("到期的邀請不應標成已接受、加入成員或留下成功稽核")
	}
}

// 擁有者同時轉移給 20 個人，只有一個成功，其餘已經不是擁有者而得到 403。
func TestTransferOnce(t *testing.T) {
	testdb.LockCases(t, []string{"financial_ledgers", "ledger_members"}, func(t *testing.T, s *store.Store, locked bool) {
		svc := crowd(t, s)
		got := race(t, s, locked, func(tx pgx.Tx, i int) error {
			return svc.handOver(t.Context(), tx, user("yi", "UTC"), "A", fmt.Sprintf("m%d", i))
		})
		t.Log(got)
		if got[200] != 1 || !consistent(t, s) || audits(t, s, "ledger.ownership_transferred") != 1 {
			t.Errorf("結果 %v，成員 %s", got, roles(t, s, "A"))
		}
		if locked && got[403] != 19 {
			t.Errorf("結果 %v", got)
		}
		// 不上鎖時用過期的身分通過權限檢查，最後才被條件更新擋下。
		if !locked && got[409] == 0 {
			t.Error("對照組沒有重現過期的權限檢查")
		}
	})
}

// 轉移給某人的同時把他移除，帳本不能變成沒有擁有者。
func TestTransferWhileRemoving(t *testing.T) {
	testdb.LockCases(t, []string{"financial_ledgers", "ledger_members"}, func(t *testing.T, s *store.Store, locked bool) {
		svc := crowd(t, s)
		got := race(t, s, locked, func(tx pgx.Tx, i int) error {
			if i%2 == 0 {
				return svc.handOver(t.Context(), tx, user("yi", "UTC"), "A", "jia")
			}
			return svc.remove(t.Context(), tx, user("yi", "UTC"), "A", "jia")
		})
		t.Log(got, consistent(t, s))
		if locked && (got[200] != 1 || !consistent(t, s)) {
			t.Errorf("結果 %v，成員 %s", got, roles(t, s, "A"))
		}
		if !locked && consistent(t, s) && got[200] == 1 {
			t.Error("對照組沒有重現錯誤")
		}
	})
}

// 移除與離開同時送出 20 次，只有一次成功，也只留下一筆稽核。
func TestRemoveOnce(t *testing.T) {
	for action, change := range map[string]func(context.Context, testService, pgx.Tx) error{
		"member.removed": func(ctx context.Context, svc testService, tx pgx.Tx) error {
			return svc.remove(ctx, tx, user("yi", "UTC"), "A", "jia")
		},
		"member.left": func(ctx context.Context, svc testService, tx pgx.Tx) error {
			return svc.quit(ctx, tx, user("jia", "UTC"), "A")
		},
	} {
		t.Run(action, func(t *testing.T) {
			testdb.LockCases(t, []string{"ledger_members"}, func(t *testing.T, s *store.Store, locked bool) {
				svc := crowd(t, s)
				got := race(t, s, locked, func(tx pgx.Tx, _ int) error { return change(t.Context(), svc, tx) })
				n := audits(t, s, action)
				t.Log(got, n)
				if locked && (!maps.Equal(got, map[int]int{200: 1, 404: 19}) || n != 1) {
					t.Errorf("結果 %v，稽核 %d 筆", got, n)
				}
				if !locked && n <= 1 {
					t.Error("對照組沒有重現重複的稽核")
				}
			})
		})
	}
}

// 變更角色的同時把帳本轉移給同一個人，不能把新的擁有者降級。
func TestRoleChangeWhileTransferring(t *testing.T) {
	testdb.LockCases(t, []string{"financial_ledgers", "ledger_members"}, func(t *testing.T, s *store.Store, locked bool) {
		svc := crowd(t, s)
		// 對照組的順序：變更角色先檢查完，轉移整個做完，才輪到變更角色寫入。
		checked, handedOver := meeting(testdb.Workers), make(chan struct{})
		var transferred int
		testdb.Together(testdb.Workers, func(i int) {
			if i == 0 {
				transferred = attempt(t, s, locked, checked, func(tx pgx.Tx) error {
					return svc.handOver(t.Context(), tx, user("yi", "UTC"), "A", "jia")
				})
				close(handedOver)
				return
			}
			attempt(t, s, locked, func() { checked(); waitFor(handedOver) }, func(tx pgx.Tx) error {
				return svc.setRole(t.Context(), tx, user("yi", "UTC"), "A", "jia", auth.RoleViewer)
			})
		})
		t.Log(transferred, consistent(t, s))
		if locked && (transferred != 200 || !consistent(t, s)) {
			t.Errorf("轉移結果 %d，成員 %s", transferred, roles(t, s, "A"))
		}
		if !locked && consistent(t, s) {
			t.Error("對照組沒有重現擁有者被降級")
		}
	})
}

// 每人每小時 20 封，從兩本帳本同時邀請也不能超過。同一個信箱只留一個有效邀請，一天最多三封，所以用兩個信箱。
func TestInvitationLimitAcrossLedgers(t *testing.T) {
	testdb.LockCases(t, []string{"ledger_invitations"}, func(t *testing.T, s *store.Store, locked bool) {
		svc := crowd(t, s)
		testdb.Exec(t, s, `INSERT INTO ledger_invitations (id, ledger_id, email, role, token_hash, invited_by, created_at, expires_at)
			SELECT 'l' || n, 'B', 'x@example.test', 'viewer', 'h' || n, 'yi', $1, 1 FROM generate_series(1, 15) n`, svc.now().UnixMilli())
		got := race(t, s, locked, func(tx pgx.Tx, i int) error {
			_, err := svc.addInvitation(t.Context(), tx, user("yi", "UTC"), invitation{
				id: fmt.Sprintf("i%d", i), ledgerID: []string{"A", "B"}[i%2], email: fmt.Sprintf("new%d@example.test", i%2), role: auth.RoleViewer, tokenHash: fmt.Sprintf("t%d", i), expiresAt: svc.now().Add(invitationTTL),
			})
			return err
		})
		active := testdb.One[int](t, s, `SELECT COALESCE(max(n), 0) FROM (SELECT count(*) AS n FROM ledger_invitations
			WHERE revoked_at = 0 AND email LIKE 'new%' GROUP BY ledger_id, email) x`)
		t.Log(got, active)
		if locked && (!maps.Equal(got, map[int]int{200: 5, 429: 15}) || active != 1) {
			t.Errorf("結果 %v，同一個信箱有 %d 個有效邀請", got, active)
		}
		if !locked && (got[200] <= 5 || active <= 1) {
			t.Error("對照組沒有重現超過次數與重複的有效邀請")
		}
	})
}

// 對方正在寫入時移除他：要等那筆寫完才回報成功，回報之後不能再出現他的資料。
func TestRemoveWaitsForRunningWrite(t *testing.T) {
	for _, locked := range []bool{false, true} {
		t.Run(fmt.Sprintf("上鎖=%v", locked), func(t *testing.T) {
			t.Parallel()
			s, svc := household(t)
			svc.env = config.FromMap(map[string]string{"ASSETPILOT_GO_JOBS": "recurring"})
			addRecurring(t, s, "data-A")
			writing, done := make(chan struct{}), make(chan struct{})
			jobs := svc.Recurring(nil, func(ctx context.Context, tx pgx.Tx, owner, timezone string) (int, error) {
				close(writing)
				time.Sleep(200 * time.Millisecond)
				return generateOnce(ctx, tx, owner, timezone)
			})
			go func() { defer close(done); jobs.Ledger(t.Context(), "data-A", "UTC", jiaInA) }()
			<-writing
			if err := s.InTx(t.Context(), func(tx pgx.Tx) error {
				if !locked { // 稽核的外鍵也會等帳本那一列，所以對照組只執行刪除成員這一步
					return dbq.New(tx).LedgerRemoveMember(t.Context(), dbq.LedgerRemoveMemberParams{LedgerID: "A", UserID: "jia"})
				}
				return svc.remove(t.Context(), tx, user("yi", "UTC"), "A", "jia")
			}); err != nil {
				t.Fatal(err)
			}
			before := transactions(t, s, "data-A")
			<-done
			after := transactions(t, s, "data-A")
			if after != 1 || (before == after) != locked {
				t.Errorf("移除完成時有 %d 筆，之後有 %d 筆", before, after)
			}
			// 移除之後才開始的工作，上鎖後會發現已經不是成員。
			testdb.Exec(t, s, "UPDATE recurring SET last_generated = NULL, updated_at = updated_at + 1")
			svc.Recurring(nil, generateOnce).Ledger(t.Context(), "data-A", "UTC", jiaInA)
			if n := transactions(t, s, "data-A"); n != after {
				t.Errorf("被移除的人又寫入 %d 筆", n-after)
			}
		})
	}
}

func joinOnly(_ dbq.LedgerInvitation, _ string, _ bool, err error) error { return err }
