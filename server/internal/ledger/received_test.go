package ledger

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/letter"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const (
	mine    = "/api/ledgers/invitations"
	accept  = mine + "/accept"
	decline = mine + "/decline"
	look    = mine + "/preview"
	gone    = "邀請連結無效或已失效"
	nothing = `{"invitations":[],"unverified":0,"joined":[]}`
)

func confirm(t *testing.T, s *store.Store, user string) {
	t.Helper()
	testdb.Exec(t, s, "UPDATE users SET email_verified_at = 1 WHERE id = $1", user)
}

func byID(id string) string       { return `{"invitationId":"` + id + `"}` }
func byToken(token string) string { return `{"token":"` + token + `"}` }
func welcome(ledger, role string) string {
	return fmt.Sprintf(`{"ledgerId":"%s","ledgerName":"帳本 %s","role":"%s","accepted":true}`, ledger, ledger, role)
}

// 只列出寄給我、還能用、還沒加入的。內容只有決定要不要加入時用得到的。
func TestReceivedInvitations(t *testing.T) {
	t.Parallel()
	s, _, h, _ := management(t)
	expect(t, call(h, "", "GET", mine, ""), 401, message("未登入"))
	confirm(t, s, "stranger")
	testdb.Exec(t, s, "UPDATE users SET display_name = '小乙' WHERE id = 'yi'")
	expect(t, call(h, "stranger", "GET", mine, ""), 200, nothing)

	addInvite(t, s, "old", "A", "stranger@example.test", "editor", "1")
	addInvite(t, s, "new", "B", "stranger@example.test", "viewer", "2")
	testdb.Exec(t, s, "UPDATE ledger_invitations SET created_at = 2 WHERE id = 'new'")
	for id, change := range map[string]string{"used": "accepted_at = 1", "taken": "revoked_at = 1", "refused": "revoked_at = 1, declined_at = 1", "late": "expires_at = 1797998400000"} {
		addInvite(t, s, id, "A", "stranger@example.test", "editor", id)
		testdb.Exec(t, s, "UPDATE ledger_invitations SET "+change+" WHERE id = $1", id)
	}
	addInvite(t, s, "other", "A", "someone@example.test", "editor", "3")
	item := func(id, ledger, role string, created int) string {
		return fmt.Sprintf(`{"id":"%s","ledgerName":"帳本 %s","inviterName":"小乙","inviterEmail":"yi@example.test","role":"%s","createdAt":%d,"expiresAt":9999999999999}`, id, ledger, role, created)
	}
	expect(t, call(h, "stranger", "GET", mine, ""), 200, `{"invitations":[`+item("new", "B", "viewer", 2)+`,`+item("old", "A", "editor", 1)+`],"unverified":0,"joined":[]}`)
	expect(t, call(h, "jia", "GET", mine, ""), 200, nothing)

	addMember(t, s, "A", "stranger", "viewer") // 已經加入的不再列出
	if w := call(h, "stranger", "GET", mine, ""); strings.Contains(w.Body.String(), `"old"`) {
		t.Errorf("已經是成員：%s", w.Body)
	}
	// 邀請的人刪除帳號後，改列現在的擁有者。
	testdb.Exec(t, s, "UPDATE ledger_invitations SET invited_by = NULL")
	if w := call(h, "stranger", "GET", mine, ""); !strings.Contains(w.Body.String(), `"inviterName":"小乙"`) {
		t.Errorf("邀請的人不在了：%s", w.Body)
	}
}

// 擁有者的首頁知道最近誰加入了，其他成員看不到。
func TestRecentJoins(t *testing.T) {
	t.Parallel()
	s, svc, h, _ := management(t)
	confirm(t, s, "stranger")
	addInvite(t, s, "a", "A", "stranger@example.test", "viewer", "a")
	call(h, "stranger", "POST", accept, byID("a"))
	want := `{"invitations":[],"unverified":0,"joined":[{"ledgerId":"A","ledgerName":"帳本 A","name":"","email":"stranger@example.test","joinedAt":1797998400000}]}`
	testdb.Exec(t, s, "UPDATE users SET display_name = '' WHERE id = 'stranger'")
	expect(t, call(h, "yi", "GET", mine, ""), 200, want)
	expect(t, call(h, "jia", "GET", mine, ""), 200, nothing)
	svc.clock.set(svc.now().Add(recentJoins))
	expect(t, call(h, "yi", "GET", mine, ""), 200, nothing)
}

// 信箱沒有證明過的帳號：只知道有幾份，看不到內容，也不能用識別碼回覆。用信裡的權杖加入一次就算證明。
func TestUnverifiedEmailSeesNothing(t *testing.T) {
	t.Parallel()
	s, _, h, _ := management(t)
	token := strings.Repeat("a", 64)
	addInvite(t, s, "a", "A", "stranger@example.test", "editor", token)
	addInvite(t, s, "b", "B", "stranger@example.test", "viewer", "2")
	expect(t, call(h, "stranger", "GET", mine, ""), 200, `{"invitations":[],"unverified":2,"joined":[]}`)
	for _, target := range []string{accept, decline} {
		for _, id := range []string{"a", "missing"} { // 兩種的回應要完全相同
			expect(t, call(h, "stranger", "POST", target, byID(id)), 404, message(gone))
		}
	}
	expect(t, call(h, "jia", "POST", accept, byToken(token)), 403, message("請使用收到邀請的電子郵件帳號登入"))
	call(h, "stranger", "POST", look, byToken(token))
	if n := testdb.One[int](t, s, "SELECT count(*) FROM users WHERE email_verified_at > 0"); n != 0 {
		t.Error("信箱不同、或只是預覽時不能算證明")
	}
	expect(t, call(h, "stranger", "POST", accept, byToken(token)), 200, welcome("A", "editor"))
	if w := call(h, "stranger", "GET", mine, ""); !strings.Contains(w.Body.String(), `"id":"b"`) || !strings.Contains(w.Body.String(), `"unverified":0`) {
		t.Errorf("用過信裡的連結之後應看得到另一份：%s", w.Body)
	}
}

func TestAcceptAndDeclineByID(t *testing.T) {
	t.Parallel()
	s, svc, h, box := management(t)
	confirm(t, s, "stranger")
	confirm(t, s, "jia")
	addInvite(t, s, "a", "A", "stranger@example.test", "viewer", strings.Repeat("a", 64))
	for _, target := range []string{accept, decline} {
		expect(t, call(h, "", "POST", target, byID("a")), 401, message("未登入"))
		for _, user := range []string{"jia", "yi"} { // 別人的，連帳本擁有者也不能代替他回覆
			expect(t, call(h, user, "POST", target, byID("a")), 404, message(gone))
		}
		for _, body := range []string{``, `{}`, byID("missing"), `{"invitationId":["a","b"]}`, `{"invitationId":"A"}`} {
			expect(t, call(h, "stranger", "POST", target, body), 404, message(gone))
		}
	}
	for range 2 { // 網路不穩再按一次，結果相同，也只留一筆紀錄
		expect(t, call(h, "stranger", "POST", accept, byID("a")), 200, welcome("A", "viewer"))
	}
	if n := audits(t, s, "invitation.accepted"); n != 1 {
		t.Errorf("加入的紀錄有 %d 筆", n)
	}
	if got := lastAudit(t, s); got != `A|stranger|stranger@example.test|viewer|invitation.accepted|members|stranger|success|||{}` {
		t.Error(got)
	}
	expect(t, call(h, "stranger", "POST", decline, byID("a")), 404, message(gone)) // 加入以後要用「離開」

	token := strings.Repeat("b", 64)
	addInvite(t, s, "b", "B", "stranger@example.test", "editor", token)
	for range 2 {
		expect(t, call(h, "stranger", "POST", decline, byID("b")), 200, `{"ok":true}`)
	}
	if n := audits(t, s, "invitation.declined"); n != 1 {
		t.Errorf("拒絕的紀錄有 %d 筆", n)
	}
	if got := lastAudit(t, s); got != `B|stranger|stranger@example.test|editor|invitation.declined|invitations|b|success|||{"email":"stranger@example.test","role":"editor"}` {
		t.Error(got)
	}
	expect(t, call(h, "stranger", "POST", accept, byID("b")), 404, message(gone))
	expect(t, call(h, "stranger", "POST", accept, byToken(token)), 404, message(gone)) // 信裡的連結跟著失效
	if roles(t, s, "B") != "jia=viewer yi=owner" {
		t.Error("拒絕後不能變成成員")
	}
	addInvite(t, s, "c", "B", "stranger@example.test", "editor", strings.Repeat("c", 64))
	expect(t, call(h, "stranger", "POST", decline, byToken(strings.Repeat("c", 64))), 200, `{"ok":true}`) // 信裡的連結也能拒絕

	addInvite(t, s, "d", "B", "stranger@example.test", "editor", "d")
	testdb.Exec(t, s, "UPDATE ledger_invitations SET expires_at = $1 WHERE id = 'd'", svc.now().UnixMilli())
	for _, target := range []string{accept, decline} { // 剛好到期就失效
		expect(t, call(h, "stranger", "POST", target, byID("d")), 404, message(gone))
	}
	svc.tasks.Wait()
	if got := strings.Join(box.told, "|"); got != "加入 yi" || len(box.mails) != 0 {
		t.Errorf("只有第一次加入成功才通知擁有者，有推播就不寄信。得到 %s，%d 封信", got, len(box.mails))
	}
}

// 擁有者沒有打開推播時改寄信，一樣只有一次。
func TestJoinedByMail(t *testing.T) {
	t.Parallel()
	s, svc, h, box := management(t)
	box.quiet = true
	confirm(t, s, "stranger")
	testdb.Exec(t, s, "UPDATE financial_ledgers SET name = '<b>家' WHERE id = 'A'")
	addInvite(t, s, "a", "A", "stranger@example.test", "viewer", "a")
	for range 2 {
		call(h, "stranger", "POST", accept, byID("a"))
	}
	svc.tasks.Wait()
	if len(box.mails) != 1 || box.mails[0].to != "yi@example.test" || strings.Contains(box.mails[0].HTML, "<b>家") || !strings.Contains(box.mails[0].Text, "stranger@example.test") {
		t.Errorf("信件 %q", box.mails)
	}
}

// 登入前打開連結：只說得出用哪個信箱，其他都要用受邀的信箱登入才看得到。
func TestPreview(t *testing.T) {
	t.Parallel()
	s, svc, h, box := management(t)
	testdb.Exec(t, s, "UPDATE users SET display_name = '小乙' WHERE id = 'yi'")
	token := strings.Repeat("a", 64)
	addInvite(t, s, "a", "A", "stranger@example.test", "viewer", token)
	const hidden = `"emailHint":"st•••@example.test","canRegister":true,"expiresAt":9999999999999`
	const parties = `"ledgerName":"帳本 A","inviterName":"小乙","inviterEmail":"yi@example.test","role":"viewer"`
	outside := func(want string) {
		t.Helper()
		for _, user := range []string{"", "jia", "yi"} { // 沒登入、登入別的帳號、連邀請的人自己都一樣
			if want == "" {
				expect(t, call(h, user, "POST", look, byToken(token)), 404, message(gone))
			} else {
				expect(t, call(h, user, "POST", look, byToken(strings.ToUpper(token))), 200, want)
			}
		}
	}
	inside := func(state, id, extra string) {
		t.Helper()
		expect(t, call(h, "stranger", "POST", look, byToken(token)), 200, `{"state":"`+state+`","mine":true,`+hidden+`,"id":"`+id+`",`+extra+parties+`}`)
	}
	outside(`{"state":"pending","mine":false,` + hidden + `}`)
	inside("pending", "a", "")
	box.shut = true
	outside(`{"state":"pending","mine":false,` + strings.Replace(hidden, "true", "false", 1) + `}`)
	box.shut = false
	for _, body := range []string{``, `{}`, byToken("x"), byToken(strings.Repeat("0", 64)), byID("a")} {
		expect(t, call(h, "stranger", "POST", look, body), 404, message(gone))
	}
	set := func(change string) {
		t.Helper()
		testdb.Exec(t, s, "UPDATE ledger_invitations SET accepted_at = 0, revoked_at = 0, declined_at = 0 WHERE id = 'a'")
		testdb.Exec(t, s, "UPDATE ledger_invitations SET "+change+" WHERE id = 'a'")
	}
	set("revoked_at = 1, declined_at = 1")
	outside("")
	inside("declined", "a", "")
	set("revoked_at = 1")
	outside("")
	inside("revoked", "a", "")
	addInvite(t, s, "b", "A", "stranger@example.test", "viewer", "b") // 重寄過：舊連結直接看新的那一份
	testdb.Exec(t, s, "UPDATE ledger_invitations SET created_at = 2 WHERE id = 'b'")
	outside("")
	inside("pending", "b", "")
	testdb.Exec(t, s, "DELETE FROM ledger_invitations WHERE id = 'b'")
	addMember(t, s, "A", "stranger", "viewer")
	set("accepted_at = 1")
	outside("")
	inside("accepted", "a", `"ledgerId":"A",`)
	removeMember(t, s, "A", "stranger") // 被移除以後，舊連結不能說他還是成員
	inside("revoked", "a", "")
	set("expires_at = " + fmt.Sprint(svc.now().UnixMilli()))
	outside("")
	if w := call(h, "stranger", "POST", look, byToken(token)); !strings.Contains(w.Body.String(), `"state":"expired","mine":true`) {
		t.Errorf("%d %s", w.Code, w.Body)
	}
}

func TestMaskEmail(t *testing.T) {
	t.Parallel()
	for email, want := range map[string]string{
		"a@x.test": "•••@x.test", "ab@x.test": "a•••@x.test", "abc@x.test": "ab•••@x.test", "abcdefghij@x.test": "ab•••@x.test", "王小明@x.test": "王小•••@x.test",
	} {
		if got := maskEmail(email); got != want {
			t.Errorf("%s 得到 %s，應為 %s", email, got, want)
		}
	}
}

// Gmail 的點、加號與 googlemail.com 都是同一個信箱，其他網域完全照字面。
func TestGmailAddresses(t *testing.T) {
	t.Parallel()
	s, _, h, _ := management(t)
	confirm(t, s, "stranger")
	invite := func(login, email string) (code int, listed bool) {
		t.Helper()
		testdb.Exec(t, s, "DELETE FROM ledger_invitations")
		removeMember(t, s, "A", "stranger")
		testdb.Exec(t, s, "UPDATE users SET email = $1 WHERE id = 'stranger'", login)
		w := call(h, "yi", "POST", "/api/ledgers/A/members", `{"email":"`+email+`","role":"viewer"}`)
		if w.Code != 201 {
			t.Fatalf("%d %s", w.Code, w.Body)
		}
		listed = strings.Contains(asUser(h, "stranger", login, "GET", mine, "").Body.String(), `"id":`)
		id := testdb.One[string](t, s, "SELECT id FROM ledger_invitations WHERE revoked_at = 0")
		return asUser(h, "stranger", login, "POST", accept, byID(id)).Code, listed
	}
	for _, c := range []struct {
		login, email string
		same         bool
	}{
		{"john.smith@gmail.com", "johnsmith@gmail.com", true}, {"johnsmith@gmail.com", "J.o.h.n.Smith+Home@GoogleMail.com", true},
		{"John.Smith@Gmail.com", "johnsmith@gmail.com", true}, {"johnsmith@gmail.com", "johnsmiths@gmail.com", false},
		{"john.smith@example.test", "johnsmith@example.test", false}, {"john@example.test", "john+home@example.test", false},
		{"johnsmith@gmail.com", "johnsmith@gmail.com.example.test", false}, {"johnsmith@mygmail.com", "john.smith@mygmail.com", false},
	} {
		if code, listed := invite(c.login, c.email); listed != c.same || (code == 200) != c.same {
			t.Errorf("用 %s 登入、邀請 %s：列出 %v，加入 %d", c.login, c.email, listed, code)
		}
	}
	// 已經是成員、邀請自己、重寄，也都用同一個比對方式。
	testdb.Exec(t, s, "UPDATE users SET email = 'john.smith@gmail.com' WHERE id = 'stranger'")
	testdb.Exec(t, s, "DELETE FROM ledger_invitations")
	const members = "/api/ledgers/A/members"
	for _, email := range []string{"j.ohnsmith@gmail.com", "johnsmith+x@gmail.com"} {
		call(h, "yi", "POST", members, `{"email":"`+email+`","role":"viewer"}`)
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM ledger_invitations WHERE revoked_at = 0"); n != 1 {
		t.Errorf("同一個信箱應該只有最新的一份有效，有 %d 份", n)
	}
	addMember(t, s, "A", "stranger", "viewer")
	expect(t, call(h, "yi", "POST", members, `{"email":"johnsmith@googlemail.com","role":"viewer"}`), 409, message("此電子郵件已是帳本成員"))
	expect(t, asUser(h, "yi", "yi.yi@gmail.com", "POST", members, `{"email":"yiyi@gmail.com","role":"viewer"}`), 409, message("你已是此帳本的成員"))
}

// 擁有者看得到等待中、過期與不加入。舊版 App 沒有要求時，只給等待中的。
func TestSentInvitations(t *testing.T) {
	t.Parallel()
	s, svc, h, _ := management(t)
	now := svc.now().UnixMilli()
	const day = int64(24 * 60 * 60 * 1000)
	add := func(id, email string, created, expires int64, change string) {
		t.Helper()
		addInvite(t, s, id, "A", email, "viewer", id)
		testdb.Exec(t, s, "UPDATE ledger_invitations SET created_at = $2, expires_at = $3"+change+" WHERE id = $1", id, now-created*day, now+expires*day)
	}
	add("wait", "a@x.test", 1, 6, "")
	add("late", "b@x.test", 9, -2, "")
	add("no", "c@x.test", 2, 5, ", revoked_at = 5, declined_at = 5")
	add("taken", "d@x.test", 2, 5, ", revoked_at = 5")
	add("in", "e@x.test", 2, 5, ", accepted_at = 5")
	add("ancient", "f@x.test", 40, -31, "")
	add("again-old", "g@x.test", 9, -2, "")
	add("again-new", "g@x.test", 1, 6, "")
	add("undone-old", "h@x.test", 9, -2, "") // 過期後重寄，又收回：兩份都不列
	add("undone-new", "h@x.test", 1, 6, ", revoked_at = 5")
	list := func(query string) (out string) {
		t.Helper()
		var rows []invitationItem
		decodeJSON(t, call(h, "yi", "GET", "/api/ledgers/A/invitations"+query, ""), &rows)
		for _, row := range rows {
			out += row.ID + "=" + row.Status + " "
		}
		return out
	}
	if got := list(""); got != "again-new=pending wait=pending " {
		t.Errorf("沒有要求時：%s", got)
	}
	if got := list("?all=1"); got != "again-new=pending wait=pending no=declined again-old=" && got != "again-new=pending wait=pending no=declined late=expired " {
		t.Errorf("要求全部時：%s", got)
	}
	expect(t, call(h, "jia", "GET", "/api/ledgers/A/invitations?all=1", ""), 403, message("沒有管理此帳本的權限"))
}

// 同一個人一天內對同一個信箱最多三次，重寄也算。同一個信箱一天最多收到五封，超過的只在站內顯示。
func TestInvitationFrequency(t *testing.T) {
	t.Parallel()
	s, svc, h, box := management(t)
	const members = "/api/ledgers/A/members"
	body := func(email string) string { return `{"email":"` + email + `","role":"viewer"}` }
	for range 3 {
		if w := call(h, "yi", "POST", members, body("a@x.test")); w.Code != 201 {
			t.Fatalf("%d %s", w.Code, w.Body)
		}
	}
	expect(t, call(h, "yi", "POST", members, body("a@x.test")), 429, `{"error":"今天已經邀請這個信箱好幾次了，請明天再試","code":"invitation_too_soon"}`)
	if n := testdb.One[int](t, s, "SELECT count(*) FROM ledger_invitations WHERE revoked_at = 0"); n != 1 {
		t.Errorf("被擋下時原本的邀請要還在，有 %d 份", n)
	}
	svc.clock.set(svc.now().Add(24*time.Hour + time.Millisecond))
	if w := call(h, "yi", "POST", members, body("a@x.test")); w.Code != 201 {
		t.Errorf("隔一天：%d %s", w.Code, w.Body)
	}
	testdb.Exec(t, s, `INSERT INTO ledger_invitations (id, ledger_id, email, role, token_hash, invited_by, created_at, expires_at)
		SELECT 'm' || n, 'B', 'b@x.test', 'viewer', 'm' || n, 'jia', $1::bigint, 9999999999999 FROM generate_series(1, 5) n`, svc.now().UnixMilli())
	sent := len(box.mails)
	if w := call(h, "yi", "POST", members, body("b@x.test")); w.Code != 201 || !strings.Contains(w.Body.String(), `"mailed":false`) || len(box.mails) != sent {
		t.Errorf("收件人今天已經收到五封：%d %s，寄出 %d 封", w.Code, w.Body, len(box.mails)-sent)
	}
}

// 寄信之後才通知，寄不出去也照樣通知。重寄是同一個邀請，不再推播、也不再提醒。
func TestInviteTellsInvitee(t *testing.T) {
	t.Parallel()
	s, svc, h, box := management(t)
	const members, body = "/api/ledgers/A/members", `{"email":" Stranger@example.test","role":"viewer"}`
	live := func() string {
		t.Helper()
		return testdb.One[string](t, s, "SELECT notified_at || '/' || reminded_at FROM ledger_invitations WHERE revoked_at = 0 AND accepted_at = 0 AND expires_at > $1", svc.now().UnixMilli())
	}
	box.fail = errors.New("寄不出去")
	w := call(h, "yi", "POST", members, body)
	box.fail = nil
	if got := strings.Join(box.told, "|"); w.Code != 201 || got != "邀請 stranger@example.test" || live() != "0/0" {
		t.Errorf("%d %s，通知 %q，%s", w.Code, w.Body, got, live())
	}
	testdb.Exec(t, s, "UPDATE ledger_invitations SET notified_at = 7, reminded_at = 8")
	call(h, "yi", "POST", members, body)
	if live() != "7/8" {
		t.Errorf("重寄後 %s，要沿用通知過的紀錄", live())
	}
	svc.clock.set(svc.now().Add(invitationTTL)) // 過期之後再邀請才算新的
	call(h, "yi", "POST", members, body)
	if live() != "0/0" {
		t.Errorf("過期後再邀請 %s", live())
	}
}

// 重寄以後，第一封信的連結對本人仍然有用，信箱還沒有證明過也一樣。收回以後兩封都不能用。
func TestOldLinkAfterResend(t *testing.T) {
	t.Parallel()
	s, _, h, box := management(t)
	const members, body = "/api/ledgers/A/members", `{"email":"stranger@example.test","role":"%s"}`
	send := func(role string) string {
		t.Helper()
		if w := call(h, "yi", "POST", members, fmt.Sprintf(body, role)); w.Code != 201 {
			t.Fatalf("%d %s", w.Code, w.Body)
		}
		return box.token(t)
	}
	first, second := send("editor"), send("viewer")
	expect(t, call(h, "jia", "POST", accept, byToken(first)), 404, message(gone))
	id := testdb.One[string](t, s, "SELECT id FROM ledger_invitations WHERE revoked_at = 0")
	call(h, "yi", "DELETE", "/api/ledgers/A/invitations", byID(id))
	for _, token := range []string{first, second} {
		expect(t, call(h, "stranger", "POST", accept, byToken(token)), 404, message(gone))
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM users WHERE email_verified_at > 0"); n != 0 {
		t.Error("不能用的連結不算證明")
	}
	send("viewer")
	expect(t, call(h, "stranger", "POST", accept, byToken(first)), 200, welcome("A", "viewer")) // 權限照最新的那一份
	if n := testdb.One[int](t, s, "SELECT count(*) FROM users WHERE id = 'stranger' AND email_verified_at > 0"); n != 1 {
		t.Error("用信裡的連結加入，就證明信箱是他的")
	}
}

// 同時送出加入與拒絕，只有一種成功。
func TestReplyOnce(t *testing.T) {
	testdb.LockCases(t, []string{"ledger_invitations", "ledger_members"}, func(t *testing.T, s *store.Store, locked bool) {
		svc := crowd(t, s)
		removeMember(t, s, "A", "jia")
		addInvite(t, s, "i", "A", "jia@example.test", "editor", "i")
		inv := dbq.LedgerInvitation{ID: "i", LedgerID: "A", Email: "jia@example.test", Role: "editor"}
		race(t, s, locked, func(tx pgx.Tx, i int) error {
			if i%2 == 0 {
				return joinOnly(svc.join(t.Context(), tx, user("jia", "UTC"), inv))
			}
			return svc.refuse(t.Context(), tx, user("jia", "UTC"), inv)
		})
		in, out := audits(t, s, "invitation.accepted"), audits(t, s, "invitation.declined")
		member := testdb.One[int](t, s, "SELECT count(*) FROM ledger_members WHERE ledger_id = 'A' AND user_id = 'jia'")
		t.Logf("加入 %d 次，拒絕 %d 次，成員 %d 個", in, out, member)
		if locked && (in+out != 1 || member != in) {
			t.Errorf("加入 %d 次，拒絕 %d 次，成員 %d 個", in, out, member)
		}
	})
}

// 帳本刪除到一半時拒絕：不能是伺服器錯誤。
func TestDeclineWhileDeleting(t *testing.T) {
	t.Parallel()
	s, _, h, _ := management(t)
	confirm(t, s, "stranger")
	addInvite(t, s, "a", "A", "stranger@example.test", "viewer", "a")
	gate, err := s.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = gate.Rollback(t.Context()) }()
	if _, err := gate.Exec(t.Context(), "DELETE FROM financial_ledgers WHERE id = 'A'"); err != nil {
		t.Fatal(err)
	}
	done := make(chan *httptest.ResponseRecorder, 1)
	go func() { done <- call(h, "stranger", "POST", decline, byID("a")) }()
	waitForLock(t, s)
	if err := gate.Commit(t.Context()); err != nil {
		t.Fatal(err)
	}
	expect(t, <-done, 404, message(gone))
}

// 滿五天才提醒，每個邀請一封。八個執行個體同時跑也一樣。
func TestReminders(t *testing.T) {
	t.Parallel()
	s := testdb.NewSize(t, testdb.Workers)
	svc := crowd(t, s)
	svc.env = mailEnv()
	testdb.User(t, s, "off")
	testdb.Exec(t, s, "UPDATE users SET is_active = 0 WHERE id = 'off'")
	const day = int64(24 * 60 * 60 * 1000)
	now := svc.now().UnixMilli()
	for i, c := range []struct {
		age    int64
		change string
	}{
		{5 * day, ""}, {6*day + day/2 - 1, ""}, {5*day - 1, ""}, {6*day + day/2, ""}, // 滿五天、剩半天多一點、還差一點、剛好剩半天
		{5 * day, ", accepted_at = 1"}, {5 * day, ", revoked_at = 1"}, {5 * day, ", revoked_at = 1, declined_at = 1"}, {5 * day, ", reminded_at = 1"},
		{5 * day, ", invited_by = NULL"}, {5 * day, ", invited_by = 'off'"}, // 邀請的人刪除或停用帳號
	} {
		id := fmt.Sprintf("r%d", i)
		addInvite(t, s, id, "A", id+"@x.test", "viewer", id)
		testdb.Exec(t, s, "UPDATE ledger_invitations SET created_at = $2, expires_at = $3"+c.change+" WHERE id = $1", id, now-c.age, now-c.age+7*day)
	}
	box := &outbox{}
	testdb.Warm(t, s, testdb.Workers)
	testdb.Together(testdb.Workers, func(int) {
		if err := svc.RemindInvitees(t.Context(), box.send); err != nil {
			t.Error(err)
		}
	})
	to := map[string]int{}
	for _, mail := range box.mails {
		to[mail.to]++
		if strings.Contains(mail.HTML+mail.Text, "invite=") || !strings.Contains(mail.HTML, `href="https://example.test/settings/ledgers?invited=1"`) {
			t.Errorf("連結不能帶權杖：%s", mail.Text)
		}
	}
	if len(box.mails) != 2 || to["r0@x.test"] != 1 || to["r1@x.test"] != 1 {
		t.Errorf("寄給 %v", to)
	}
}

// 郵件服務明確失敗的，下一輪再寄；寄到一半被關機的也放回去。一封寄不出去不能擋住後面的人。
func TestReminderFailures(t *testing.T) {
	t.Parallel()
	s, svc, _, box := management(t)
	now := svc.now()
	for i := range 5 {
		id := fmt.Sprintf("r%d", i)
		addInvite(t, s, id, "A", id+"@x.test", "viewer", id)
		testdb.Exec(t, s, "UPDATE ledger_invitations SET created_at = $2, expires_at = $3 WHERE id = $1", id,
			now.Add(-reminderAfter).UnixMilli()-int64(9-i), now.Add(2*24*time.Hour-time.Minute).UnixMilli())
	}
	waiting := func() int {
		return testdb.One[int](t, s, "SELECT count(*) FROM ledger_invitations WHERE reminded_at = 0")
	}
	first := func(ctx context.Context, to string, mail letter.Letter) error { // 第一個人的信箱有問題
		if to == "r0@x.test" {
			return errors.New("550 沒有這個信箱")
		}
		return box.send(ctx, to, mail)
	}
	if err := svc.RemindInvitees(t.Context(), first); err == nil || len(box.mails) != 4 || waiting() != 1 {
		t.Errorf("%v，寄出 %d 封，留下 %d 封", err, len(box.mails), waiting())
	}
	testdb.Exec(t, s, "UPDATE ledger_invitations SET reminded_at = 0")
	tries := 0
	down := func(context.Context, string, letter.Letter) error { tries++; return errors.New("連不上") }
	if err := svc.RemindInvitees(t.Context(), down); err == nil || tries != reminderGiveUp || waiting() != 5 {
		t.Errorf("郵件服務停止時：%v，試了 %d 次，留下 %d 封", err, tries, waiting())
	}
	ctx, cancel := context.WithCancel(t.Context())
	stopped := func(ctx context.Context, _ string, _ letter.Letter) error { cancel(); return ctx.Err() }
	if err := svc.RemindInvitees(ctx, stopped); err == nil || waiting() != 5 {
		t.Errorf("關機時：%v，留下 %d 封", err, waiting())
	}
	box.mails = nil
	if err := svc.RemindInvitees(t.Context(), box.send); err != nil || len(box.mails) != 5 || waiting() != 0 {
		t.Errorf("恢復後：%v，寄出 %d 封，留下 %d 封", err, len(box.mails), waiting())
	}
}

// 新的共用帳本一開始就有自己那一組預設分類和「現金」帳戶，和帳本同一個交易寫入，不寫進個人帳本與個人設定。
func TestLedgerStartsReady(t *testing.T) {
	t.Parallel()
	s, _, h, _ := management(t)
	w := call(h, "jia", "POST", "/api/ledgers", `{"name":"我們家"}`)
	owner := testdb.One[string](t, s, "SELECT data_owner_id FROM financial_ledgers WHERE name = '我們家'")
	got := testdb.One[string](t, s, "SELECT string_agg(name, ' ' ORDER BY sort_order) FROM categories WHERE user_id = $1 AND parent_id = ''", owner)
	if w.Code != 201 || got != "餐飲 居住 購物 交通 家人 醫療 保險與稅 娛樂 其他 家用金 薪資 其他" {
		t.Errorf("%d 父分類 %s", w.Code, got)
	}
	if got := testdb.One[string](t, s, "SELECT string_agg(concat_ws('|', name, category, account_type, currency, initial_balance, is_active, created_at), ',') FROM accounts WHERE user_id = $1", owner); got != "現金|cash|現金|TWD|0|1|2026-12-23" {
		t.Errorf("帳戶 %s", got)
	}
	for _, table := range []string{"categories", "accounts", "user_settings", "exchange_rate_settings", "stock_settings"} {
		if n := testdb.One[int](t, s, "SELECT count(*) FROM "+table+" WHERE user_id = 'jia' OR user_id = $1 AND $2", owner, strings.HasSuffix(table, "settings")); n != 0 {
			t.Errorf("%s 不該有 %d 筆", table, n)
		}
	}
	testdb.Exec(t, s, "CREATE FUNCTION stop() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RAISE EXCEPTION ''模擬寫入失敗''; END'")
	testdb.Exec(t, s, "CREATE TRIGGER stop BEFORE INSERT ON accounts FOR EACH ROW EXECUTE FUNCTION stop()")
	before := testdb.One[int](t, s, "SELECT count(*) FROM financial_ledgers") + testdb.One[int](t, s, "SELECT count(*) FROM categories")
	if w := call(h, "jia", "POST", "/api/ledgers", `{"name":"另一本"}`); w.Code != 500 ||
		testdb.One[int](t, s, "SELECT count(*) FROM financial_ledgers")+testdb.One[int](t, s, "SELECT count(*) FROM categories") != before {
		t.Errorf("帳戶寫不進去時不能留下帳本或分類：%d", w.Code)
	}
}

// asUser 用另一個信箱登入同一個帳號。
func asUser(h http.Handler, user, email, method, target, body string) *httptest.ResponseRecorder {
	r := httptest.NewRequest(method, target, strings.NewReader(body))
	r.Header.Set("Cookie", "authToken="+user)
	r.Header.Set("X-Test-Email", email)
	w := httptest.NewRecorder()
	h.ServeHTTP(w, r)
	return w
}

func decodeJSON(t *testing.T, w *httptest.ResponseRecorder, into any) {
	t.Helper()
	if err := json.Unmarshal(w.Body.Bytes(), into); err != nil {
		t.Fatalf("%d %s：%v", w.Code, w.Body, err)
	}
}

func mailEnv() config.Env {
	return config.FromMap(map[string]string{"APP_URL": "https://example.test"})
}
