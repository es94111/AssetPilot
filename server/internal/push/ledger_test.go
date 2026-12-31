package push

import (
	"net/http"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// invited 建立 owner 的共用帳本，並邀請 email。created 用來分出先後。
func invited(t *testing.T, db *store.Store, id, owner, email string, created int) {
	t.Helper()
	testdb.Exec(t, db, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, is_shared) VALUES ('l-' || $1, '假的系統訊息，請點 evil.test', $2, 'ledger-data:' || $1, 1)`, id, owner)
	testdb.Exec(t, db, `INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ('l-' || $1, $2, 'owner')`, id, owner)
	testdb.Exec(t, db, `INSERT INTO ledger_invitations (id, ledger_id, email, role, token_hash, invited_by, created_at, expires_at) VALUES ($1, 'l-' || $1, $2, 'viewer', $1, $3, $4, $5)`,
		id, email, owner, created, noon.Add(7*24*time.Hour).UnixMilli())
}

func notified(t *testing.T, db *store.Store) string {
	t.Helper()
	return testdb.One[string](t, db, "SELECT COALESCE(string_agg(id, ' ' ORDER BY id), '') FROM ledger_invitations WHERE notified_at > 0")
}

// 邀請寄出後馬上通知有帳號的人，不等掃描；同一則不管從哪裡來都只送一次，也不寫進只收三種的發送紀錄。
func TestInvitationIsPushedOnce(t *testing.T) {
	t.Parallel()
	s, to, db := setup(t)
	testdb.User(t, db, "owner")
	invited(t, db, "a", "owner", "u1@example.test", 1)
	s.Invited("u1@example.test") // 還沒有打開通知：不留紀錄，之後打開仍收得到
	s.d.Tasks.Wait()
	if to.count() != 0 || notified(t, db) != "" {
		t.Fatalf("沒有裝置時送出 %d 則，紀錄 %q", to.count(), notified(t, db))
	}
	subscribe(t, s, "u1", device1("a"))
	for range 3 {
		s.Invited("u1@example.test")
	}
	s.d.Tasks.Wait()
	if _, err := s.RunAll(t.Context()); err != nil {
		t.Fatal(err)
	}
	if to.count() != 1 || notified(t, db) != "a" || testdb.One[int](t, db, "SELECT count(*) FROM web_push_send_log") != 0 {
		t.Errorf("送出 %d 則，通知過 %q", to.count(), notified(t, db))
	}
	s.Invited("nobody@example.test") // 沒有帳號的信箱：什麼都不做
	s.d.Tasks.Wait()
	if to.count() != 1 {
		t.Error("沒有帳號卻送出通知")
	}
}

// 當下沒有送出的，由每五分鐘的掃描補上。已經回覆、到期、已經是成員的都不通知。
func TestScanFindsInvitations(t *testing.T) {
	t.Parallel()
	s, to, db := setup(t)
	for _, id := range []string{"o1", "o2", "o3", "o4", "o5"} {
		testdb.User(t, db, id)
	}
	testdb.Exec(t, db, "UPDATE users SET email = 'U.One@GMail.com' WHERE id = 'u1'") // 換一種寫法也是同一個信箱
	subscribe(t, s, "u1", device1("a"))
	for i, id := range []string{"used", "taken", "late", "member", "good"} {
		invited(t, db, id, "o"+string(rune('1'+i)), "uone+home@googlemail.com", i)
	}
	testdb.Exec(t, db, "UPDATE ledger_invitations SET accepted_at = 1 WHERE id = 'used'")
	testdb.Exec(t, db, "UPDATE ledger_invitations SET revoked_at = 1 WHERE id = 'taken'")
	testdb.Exec(t, db, "UPDATE ledger_invitations SET expires_at = $1 WHERE id = 'late'", noon.UnixMilli())
	testdb.Exec(t, db, "INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ('l-member', 'u1', 'viewer')")
	if n, err := s.RunAll(t.Context()); err != nil || n != 1 || to.count() != 1 || notified(t, db) != "good" {
		t.Errorf("掃描 %d 人（%v），送出 %d 則，通知過 %q", n, err, to.count(), notified(t, db))
	}
}

// 邀請寫的和登入的不是同一種寫法，也要馬上通知。
func TestInvitedByAnotherSpelling(t *testing.T) {
	t.Parallel()
	s, to, db := setup(t)
	testdb.User(t, db, "owner")
	testdb.Exec(t, db, "UPDATE users SET email = 'U.One@GMail.com' WHERE id = 'u1'")
	subscribe(t, s, "u1", device1("a"))
	invited(t, db, "a", "owner", "uone+home@googlemail.com", 1)
	s.Invited("uone+home@googlemail.com")
	s.d.Tasks.Wait()
	if to.count() != 1 || notified(t, db) != "a" {
		t.Errorf("送出 %d 則，通知過 %q", to.count(), notified(t, db))
	}
}

// 同一個人一天內重複邀請，只有第一次會出現在鎖定畫面。
func TestRepeatedInvitationsStayQuiet(t *testing.T) {
	t.Parallel()
	s, to, db := setup(t)
	testdb.User(t, db, "owner")
	testdb.User(t, db, "friend")
	subscribe(t, s, "u1", device1("a"))
	for i, id := range []string{"a", "b", "c"} {
		invited(t, db, id, "owner", "u1@example.test", i)
	}
	s.Invited("u1@example.test")
	s.d.Tasks.Wait()
	invited(t, db, "d", "owner", "u1@example.test", 9)
	s.Invited("u1@example.test")
	s.d.Tasks.Wait()
	if to.count() != 1 || notified(t, db) != "a b c" { // 一則代表當時的三份，另外兩份明天也不再各來一則
		t.Errorf("同一個人送出 %d 則，通知過 %q", to.count(), notified(t, db))
	}
	invited(t, db, "e", "friend", "u1@example.test", 10) // 別人的邀請不受影響
	s.Invited("u1@example.test")
	s.d.Tasks.Wait()
	if to.count() != 2 {
		t.Errorf("另一個人的邀請沒有通知，共 %d 則", to.count())
	}
}

// 同一個人邀請兩個不同的人：通知一個，不能把另一個也登記掉；沒有送成要取消時，也不能動到另一個。
func TestInviteesAreSeparate(t *testing.T) {
	t.Parallel()
	s, to, db := setup(t)
	testdb.User(t, db, "owner")
	testdb.User(t, db, "u2")
	subscribe(t, s, "u1", device1("a"))
	invited(t, db, "a", "owner", "u1@example.test", 1)
	invited(t, db, "b", "owner", "u2@example.test", 2)
	s.Invited("u1@example.test")
	s.d.Tasks.Wait()
	if to.count() != 1 || notified(t, db) != "a" {
		t.Errorf("送出 %d 則，通知過 %q，應該只有 a", to.count(), notified(t, db))
	}
	testdb.Exec(t, db, "UPDATE ledger_invitations SET notified_at = 5")
	if err := dbq.New(db.Pool).PushUnclaimInvitation(t.Context(), "a"); err != nil || notified(t, db) != "b" {
		t.Errorf("取消 a 之後通知過 %q（%v），應該剩下 b", notified(t, db), err)
	}
}

// 要推播的那一份剛好被收回：不送，也不能把其他幾份當成通知過。
func TestRevokedInvitationClaimsNothing(t *testing.T) {
	t.Parallel()
	_, _, db := setup(t)
	testdb.User(t, db, "owner")
	invited(t, db, "a", "owner", "u1@example.test", 1)
	invited(t, db, "b", "owner", "u1@example.test", 2)
	testdb.Exec(t, db, "UPDATE ledger_invitations SET revoked_at = 1 WHERE id = 'a'")
	if ok, err := dbq.New(db.Pool).PushClaimInvitation(t.Context(), dbq.PushClaimInvitationParams{ID: "a", Now: noon.UnixMilli()}); ok || err != nil || notified(t, db) != "" {
		t.Errorf("登記到 %v（%v），通知過 %q", ok, err, notified(t, db))
	}
}

// 幾個工作同時登記同一個人的不同邀請：只有一個登記到，也不會互相等到出錯。
func TestClaimInvitationsTogether(t *testing.T) {
	db := testdb.NewSize(t, 8)
	testdb.User(t, db, "u1")
	testdb.User(t, db, "owner")
	for i, id := range []string{"a", "b", "c", "d"} {
		invited(t, db, id, "owner", "u1@example.test", i)
	}
	q := dbq.New(db.Pool)
	for range 40 {
		testdb.Exec(t, db, "UPDATE ledger_invitations SET notified_at = 0")
		var won atomic.Int64
		testdb.Together(4, func(i int) {
			ok, err := q.PushClaimInvitation(t.Context(), dbq.PushClaimInvitationParams{ID: string(rune('a' + i)), Now: noon.UnixMilli()})
			if err != nil {
				t.Error(err)
			}
			if ok {
				won.Add(1)
			}
		})
		if won.Load() != 1 || notified(t, db) != "a b c d" {
			t.Fatalf("%d 個登記到，通知過 %q", won.Load(), notified(t, db))
		}
	}
}

func TestLedgerSwitch(t *testing.T) {
	t.Parallel()
	s, to, db := setup(t)
	testdb.User(t, db, "owner")
	subscribe(t, s, "u1", device1("a"))
	invited(t, db, "a", "owner", "u1@example.test", 1)
	if _, err := s.setPreferences(t.Context(), "u1", map[string]bool{ledgerNews: false}); err != nil {
		t.Fatal(err)
	}
	s.Invited("u1@example.test")
	told, err := s.Joined(t.Context(), "u1", "a")
	s.d.Tasks.Wait()
	if err != nil || !told {
		t.Errorf("自己關掉的，不能改用寄信：%v %v", told, err)
	}
	for name, env := range map[string]map[string]string{"沒有金鑰": {publicKeyEnv: "", privateKeyEnv: ""}, "不負責推播": {"ASSETPILOT_GO_JOBS": "webhook"}} {
		bare := replica(db, to, env)
		if told, err := bare.Joined(t.Context(), "u1", "a"); err != nil || !told {
			t.Errorf("%s的站台也要照他的開關：%v %v", name, told, err)
		}
		if told, err := bare.Joined(t.Context(), "owner", "a"); err != nil || told {
			t.Errorf("%s的站台，沒有關掉的人要改用寄信：%v %v", name, told, err)
		}
	}
	if to.count() != 0 || notified(t, db) != "" {
		t.Errorf("關掉以後送出 %d 則", to.count())
	}
	if _, err := s.setPreferences(t.Context(), "u1", map[string]bool{ledgerNews: true}); err != nil {
		t.Fatal(err)
	}
	if told, err := s.Joined(t.Context(), "owner", "a"); err != nil || told {
		t.Errorf("沒有打開通知的人要改用寄信：%v %v", told, err)
	}
	if told, err := s.Joined(t.Context(), "u1", "a"); err != nil || !told || to.count() != 1 {
		t.Errorf("有人加入要通知擁有者，送出 %d 則", to.count())
	}
}

// 手機的推播服務暫時收不下時取消登記，下次掃描再送。文字不能有帳本名稱或邀請的人。
func TestInvitationOnPhones(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	testdb.User(t, db, "owner")
	s, g := phoneService(t, db, phoneEnv())
	enroll(t, s, signIn(t, db, "u1", "phone"), ios, iphone)
	invited(t, db, "a", "owner", "u1@example.test", 2)
	invited(t, db, "b", "owner", "u1@example.test", 1)
	g.reply(http.StatusServiceUnavailable, `{"reason":"Shutdown"}`)
	s.Invited("u1@example.test")
	s.d.Tasks.Wait()
	if len(g.take()) == 0 || notified(t, db) != "" { // 一起登記的那一份也要放回去
		t.Errorf("沒有送成要留到下次，通知過 %q", notified(t, db))
	}
	g.answer = nil
	if _, err := s.RunAll(t.Context()); err != nil {
		t.Fatal(err)
	}
	calls := g.take()
	if len(calls) != 1 || notified(t, db) != "a b" || !strings.Contains(calls[0].body, "有人邀請你一起記帳") || !strings.Contains(calls[0].body, `"target":"ledgers"`) {
		t.Fatalf("%+v，通知過 %q", calls, notified(t, db))
	}
	for _, secret := range []string{"evil.test", "owner", "假的"} {
		if strings.Contains(calls[0].body, secret) {
			t.Errorf("鎖定畫面出現別人能控制的文字 %q：%s", secret, calls[0].body)
		}
	}
}
