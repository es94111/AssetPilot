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

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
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
	// 剛建立就移交：原本的擁有者不是用邀請加入的，不能說他「加入了」。
	testdb.Exec(t, s, "UPDATE ledger_members SET joined_at = $1 WHERE ledger_id = 'B'", svc.now().UnixMilli())
	testdb.Exec(t, s, "UPDATE financial_ledgers SET owner_user_id = 'jia' WHERE id = 'B'")
	expect(t, call(h, "jia", "GET", mine, ""), 200, nothing)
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

// 打開連結的同時帳本被刪除，或正在還原資料庫：說得出原因，不是伺服器錯誤。
func TestPreviewWhileChanging(t *testing.T) {
	t.Parallel()
	s, svc, h, box := management(t)
	token := strings.Repeat("a", 64)
	addInvite(t, s, "a", "A", "stranger@example.test", "viewer", token)
	box.amid = func() { testdb.Exec(t, s, "DELETE FROM financial_ledgers WHERE id = 'A'") }
	expect(t, call(h, "stranger", "POST", look, byToken(token)), 404, message(gone))

	rt := httpapi.NewRouter("ledgers", http.NotFoundHandler())
	rt.Log = svc.log
	busy := func() error { return httpapi.Reject(http.StatusServiceUnavailable, "正在還原") }
	svc.Register(rt, &access.Guard{Auth: signedIn{}, Ledgers: svc.Service, Ready: busy}, box.links())
	expect(t, call(rt, "", "POST", look, byToken(token)), 503, message("正在還原"))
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
	add("dotted", "j.o@gmail.com", 3, 4, ", revoked_at = 5, declined_at = 5") // 拒絕以後，換一種寫法再邀請同一個人
	add("plain", "jo+x@googlemail.com", 2, 5, "")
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
	if got := list(""); got != "again-new=pending wait=pending plain=pending " {
		t.Errorf("沒有要求時：%s", got)
	}
	if got := list("?all=1"); got != "again-new=pending wait=pending no=declined plain=pending late=expired " {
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
	// 加號後面換一個字，多半還是送到同一個人。邀請是給誰的不變，只有次數一起算。
	expect(t, call(h, "yi", "POST", members, body("a+1@x.test")), 429, `{"error":"今天已經邀請這個信箱好幾次了，請明天再試","code":"invitation_too_soon"}`)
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
	told := svc.now().UnixMilli()
	testdb.Exec(t, s, "UPDATE ledger_invitations SET notified_at = $1, reminded_at = 8", told)
	call(h, "yi", "POST", members, body)
	if live() != fmt.Sprintf("%d/8", told) {
		t.Errorf("重寄後 %s，要沿用通知過的紀錄", live())
	}
	// 今天已經因為另一本帳通知過他，這一份也算通知過；沒通知過的、別人寄的不算。
	other := func(by, email string) int64 {
		t.Helper()
		call(h, by, "POST", "/api/ledgers/B/members", `{"email":"`+email+`","role":"viewer"}`)
		return testdb.One[int64](t, s, "SELECT notified_at FROM ledger_invitations WHERE ledger_id = 'B' AND revoked_at = 0 AND email = $1", email)
	}
	if got := other("yi", "stranger@example.test"); got != told {
		t.Errorf("同一天的另一本帳記成 %d", got)
	}
	if got := other("yi", "someone@example.test"); got != 0 {
		t.Errorf("寄給別人的記成 %d", got)
	}
	svc.clock.set(svc.now().Add(invitationTTL)) // 過期之後再邀請才算新的
	call(h, "yi", "POST", members, body)
	if live() != "0/0" {
		t.Errorf("過期後再邀請 %s", live())
	}
}

// 每隔 23 小時邀請同一個人加入另一本帳：第二份還算今天通知過，第三份離真正通知已經 46 小時，要重新通知，不能一直往後帶。
func TestQuietLastsOneDay(t *testing.T) {
	t.Parallel()
	s, svc, h, _ := management(t)
	told := svc.now().UnixMilli()
	for i, want := range []int64{0, told, 0} {
		id := fmt.Sprint("C", i)
		addLedger(t, s, id, "data-"+id, "UTC", "yi")
		if w := call(h, "yi", "POST", "/api/ledgers/"+id+"/members", `{"email":"stranger@example.test","role":"viewer"}`); w.Code != 201 {
			t.Fatalf("%d %s", w.Code, w.Body)
		}
		if got := testdb.One[int64](t, s, "SELECT notified_at FROM ledger_invitations WHERE ledger_id = $1", id); got != want {
			t.Errorf("第 %d 份記成 %d，應為 %d", i+1, got, want)
		}
		if i == 0 {
			testdb.Exec(t, s, "UPDATE ledger_invitations SET notified_at = $1", told)
		}
		svc.clock.set(svc.now().Add(23 * time.Hour))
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
	addInvite(t, s, "other", "A", "someone@example.test", "editor", "z") // 同一本帳後來也邀請了別人，不能換成別人的
	testdb.Exec(t, s, "UPDATE ledger_invitations SET created_at = 9999999999998 WHERE id = 'other'")
	expect(t, call(h, "stranger", "POST", accept, byToken(first)), 200, welcome("A", "viewer")) // 權限照最新的那一份
	if n := testdb.One[int](t, s, "SELECT count(*) FROM users WHERE id = 'stranger' AND email_verified_at > 0"); n != 1 {
		t.Error("用信裡的連結加入，就證明信箱是他的")
	}
}

// 對方看著清單時剛好重寄：用清單上舊的識別碼加入或拒絕，都算在最新的那一份。
func TestOldIDAfterResend(t *testing.T) {
	t.Parallel()
	s, svc, h, _ := management(t)
	confirm(t, s, "stranger")
	const body = `{"email":"stranger@example.test","role":"%s"}`
	send := func(ledger, role string) string {
		t.Helper()
		if w := call(h, "yi", "POST", "/api/ledgers/"+ledger+"/members", fmt.Sprintf(body, role)); w.Code != 201 {
			t.Fatalf("%d %s", w.Code, w.Body)
		}
		return testdb.One[string](t, s, "SELECT id FROM ledger_invitations WHERE ledger_id = $1 AND revoked_at = 0", ledger)
	}
	state := func(id string) string {
		return testdb.One[string](t, s, "SELECT (accepted_at > 0) || '/' || (declined_at > 0) FROM ledger_invitations WHERE id = $1", id)
	}
	old, fresh := send("A", "editor"), send("A", "viewer")
	expect(t, call(h, "stranger", "POST", accept, byID(old)), 200, welcome("A", "viewer"))
	if state(fresh) != "true/false" || state(old) != "false/false" {
		t.Errorf("加入的是 %s 與 %s", state(old), state(fresh))
	}

	svc.clock.set(svc.now().Add(25 * time.Hour)) // 一天只能寄給同一個人三次
	old, fresh = send("B", "editor"), send("B", "viewer")
	expect(t, call(h, "stranger", "POST", decline, byID(old)), 200, `{"ok":true}`)
	if state(fresh) != "false/true" {
		t.Error("要拒絕現在有效的那一份，不然擁有者那邊一直是等待中")
	}
	again := send("B", "viewer")                                                     // 擁有者又邀請了一次
	expect(t, call(h, "stranger", "POST", decline, byID(fresh)), 200, `{"ok":true}`) // 網路重送剛才的拒絕
	if state(again) != "false/false" {
		t.Error("重送的拒絕不能算到後來的邀請")
	}
}

// 擁有者重寄的同一瞬間按下加入或拒絕：等到重寄做完，算在新的那一份，不會說邀請失效。
func TestReplyWhileResending(t *testing.T) {
	for _, target := range []string{accept, decline} {
		s, svc, h, _ := management(t)
		confirm(t, s, "stranger")
		if w := call(h, "yi", "POST", "/api/ledgers/A/members", `{"email":"stranger@example.test","role":"editor"}`); w.Code != 201 {
			t.Fatalf("%d %s", w.Code, w.Body)
		}
		old := testdb.One[string](t, s, "SELECT id FROM ledger_invitations")
		tx, err := s.Pool.Begin(t.Context())
		if err != nil {
			t.Fatal(err)
		}
		if _, err := svc.addInvitation(t.Context(), tx, user("yi", "UTC"), invitation{id: "new", ledgerID: "A", email: "stranger@example.test", role: auth.RoleViewer, tokenHash: "x", expiresAt: svc.now().Add(time.Hour)}); err != nil {
			t.Fatal(err)
		}
		done := make(chan *httptest.ResponseRecorder, 1)
		go func() { done <- call(h, "stranger", "POST", target, byID(old)) }()
		waitForLock(t, s)
		if err := tx.Commit(t.Context()); err != nil {
			t.Fatal(err)
		}
		want := map[string]string{accept: welcome("A", "viewer"), decline: `{"ok":true}`}[target]
		expect(t, <-done, 200, want)
		if n := testdb.One[int](t, s, "SELECT count(*) FROM ledger_invitations WHERE id = 'new' AND accepted_at + declined_at > 0"); n != 1 {
			t.Errorf("%s 沒有算在新的那一份", target)
		}
	}
}

// 用信裡的連結拒絕、對方又邀請了一次，剛才的請求才重送：不能拒絕到新的那一份。從同一個舊連結按加入，則是加入新的。
func TestOldLinkAfterDeclining(t *testing.T) {
	t.Parallel()
	s, _, h, box := management(t)
	send := func() string {
		t.Helper()
		if w := call(h, "yi", "POST", "/api/ledgers/A/members", `{"email":"stranger@example.test","role":"viewer"}`); w.Code != 201 {
			t.Fatalf("%d %s", w.Code, w.Body)
		}
		return box.token(t)
	}
	first := send()
	expect(t, call(h, "stranger", "POST", decline, byToken(first)), 200, `{"ok":true}`)
	send()
	expect(t, call(h, "stranger", "POST", decline, byToken(first)), 200, `{"ok":true}`)
	if n := testdb.One[int](t, s, "SELECT count(*) FROM ledger_invitations WHERE revoked_at = 0"); n != 1 {
		t.Errorf("重送的拒絕之後，等待中的有 %d 份", n)
	}
	expect(t, call(h, "stranger", "POST", accept, byToken(first)), 200, welcome("A", "viewer"))
}

// 只收信箱真的會用的字。「一段文字<信箱>」會照樣寄到那個信箱，信裡也會原樣寫出那段文字。
func TestInviteOnlyTakesAddresses(t *testing.T) {
	t.Parallel()
	s, _, h, box := management(t)
	invite := func(email string) int {
		t.Helper()
		body, err := json.Marshal(map[string]string{"email": email, "role": "viewer"})
		if err != nil {
			t.Fatal(err)
		}
		return call(h, "yi", "POST", "/api/ledgers/A/members", string(body)).Code
	}
	for _, email := range []string{
		"【帳戶異常】請致電0800-123-456<victim@gmail.com>", "AssetPilot<victim@gmail.com>", "\"a\"@y.com", "a,b@x.com", "a@x.com;b@y.com", "a@x.com>zzz",
		"a\u202eb@x.com", "a\x00b@x.com", "小華@x.com", "a@例子.tw", strings.Repeat("a", 65) + "@x.com",
	} {
		if code := invite(email); code != 400 {
			t.Errorf("%q 得到 %d", email, code)
		}
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM ledger_invitations"); n != 0 || len(box.mails) != 0 {
		t.Errorf("存了 %d 份，寄出 %d 封", n, len(box.mails))
	}
	for _, email := range []string{"o'brien+home_1%x@mail-1.example.com", strings.Repeat("a", 64) + "@x.com"} {
		if code := invite(email); code != 201 {
			t.Errorf("%q 是一般的信箱，得到 %d", email, code)
		}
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

// remindable 準備 n 份該提醒的邀請，r0 最早。
func remindable(t *testing.T, s *store.Store, svc testService, n int) {
	t.Helper()
	for i := range n {
		id := fmt.Sprintf("r%d", i)
		addInvite(t, s, id, "A", id+"@x.test", "viewer", id)
		testdb.Exec(t, s, "UPDATE ledger_invitations SET created_at = $2, expires_at = $3 WHERE id = $1", id,
			svc.now().Add(-reminderAfter).UnixMilli()-int64(n-i), svc.now().Add(invitationTTL-reminderAfter).UnixMilli())
	}
}

// 好幾個人邀請同一個信箱，提醒信一天最多一封，其餘的隔天再寄。換一種寫法的 Gmail 也算同一個。
func TestOneReminderPerDay(t *testing.T) {
	t.Parallel()
	s, svc, _, box := management(t)
	remindable(t, s, svc, 4)
	testdb.Exec(t, s, "UPDATE ledger_invitations SET email = 'b.usy+' || id || '@gmail.com' WHERE id <> 'r3'")
	for round, want := range []int{2, 2, 3} { // 忙的那個人一封，r3 一封；過了一個小時沒有新的；隔天再一封
		if err := svc.RemindInvitees(t.Context(), box.send); err != nil || len(box.mails) != want {
			t.Errorf("第 %d 次檢查後一共寄出 %d 封（%v），應為 %d", round+1, len(box.mails), err, want)
		}
		svc.clock.set(svc.now().Add([]time.Duration{time.Hour, reminderQuiet, 0}[round]))
	}
}

// 另一個執行個體已經領走、還沒提交時，這一個不能再領同一份。
func TestReminderClaimedElsewhere(t *testing.T) {
	t.Parallel()
	s, svc, _, box := management(t)
	remindable(t, s, svc, 1)
	gate, err := s.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = gate.Rollback(t.Context()) }()
	now := svc.now()
	if _, err := dbq.New(gate).LedgerClaimReminder(t.Context(), dbq.LedgerClaimReminderParams{
		NowMs: now.UnixMilli(), Due: now.Add(-reminderAfter).UnixMilli(), Latest: now.Add(reminderLatest).UnixMilli(),
		Retry: now.Add(-reminderRetry).UnixMilli(), QuietSince: now.Add(-reminderQuiet).UnixMilli(),
	}); err != nil {
		t.Fatal(err)
	}
	done := make(chan error, 1)
	go func() { done <- svc.RemindInvitees(t.Context(), box.send) }()
	select { // 正確時會跳過被鎖住的那一份，馬上做完。少了 SKIP LOCKED 會一直等，提交之後再寄一次
	case err = <-done:
	case <-time.After(300 * time.Millisecond):
		if err := gate.Commit(t.Context()); err != nil {
			t.Fatal(err)
		}
		err = <-done
	}
	if err != nil || len(box.mails) != 0 {
		t.Errorf("%v，又寄出 %d 封", err, len(box.mails))
	}
}

// 郵件服務停止時很快就停手，之後都補得上。關機時把手上那一封寄完，剩下的留著。
func TestReminderFailures(t *testing.T) {
	t.Parallel()
	s, svc, _, box := management(t)
	remindable(t, s, svc, 5)
	waiting := func() int {
		return testdb.One[int](t, s, "SELECT count(*) FROM ledger_invitations WHERE reminded_at = 0")
	}
	tries := 0
	down := func(context.Context, string, letter.Letter) error { tries++; return errors.New("連不上") }
	if err := svc.RemindInvitees(t.Context(), down); err == nil || tries != reminderGiveUp || waiting() != 5 {
		t.Errorf("郵件服務停止時：%v，試了 %d 次，留下 %d 封", err, tries, waiting())
	}
	svc.clock.set(svc.now().Add(reminderRetry))
	ctx, cancel := context.WithCancel(t.Context())
	stopped := func(ctx context.Context, to string, mail letter.Letter) error {
		cancel()
		if err := ctx.Err(); err != nil { // 郵件服務可能已經收下，這時取消會變成寄兩次
			return err
		}
		return box.send(ctx, to, mail)
	}
	if err := svc.RemindInvitees(ctx, stopped); !errors.Is(err, context.Canceled) || len(box.mails) != 1 || waiting() != 4 {
		t.Errorf("關機時：%v，寄出 %d 封，留下 %d 封", err, len(box.mails), waiting())
	}
	if err := svc.RemindInvitees(t.Context(), box.send); err != nil || len(box.mails) != 5 || waiting() != 0 {
		t.Errorf("恢復後：%v，寄出 %d 封，留下 %d 封", err, len(box.mails), waiting())
	}
}

// 不存在的信箱：不能擋住後面的人，也不能每個小時都寄一次。
func TestReminderSkipsBadMailboxes(t *testing.T) {
	t.Parallel()
	s, svc, _, box := management(t)
	remindable(t, s, svc, 8)
	tried := map[string]int{}
	some := func(ctx context.Context, to string, mail letter.Letter) error { // 最早的六個都寄不出去
		if to < "r6" {
			tried[to]++
			return errors.New("550 沒有這個信箱")
		}
		return box.send(ctx, to, mail)
	}
	for range 36 { // 滿五天到剩半天，每個小時一輪
		_ = svc.RemindInvitees(t.Context(), some)
		svc.clock.set(svc.now().Add(ReminderInterval))
	}
	if len(box.mails) != 2 {
		t.Errorf("寄得出去的兩個人收到 %d 封", len(box.mails))
	}
	for to, n := range tried {
		if n > int(36*ReminderInterval/reminderRetry) {
			t.Errorf("%s 試了 %d 次", to, n)
		}
	}
	if len(tried) != 6 {
		t.Errorf("試過 %v", tried)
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

// 邀請的人從來沒有證明過信箱時，邀請信和提醒信都要請對方先問一下。證明過就不寫。
func TestLettersWarnAboutUnprovenInviter(t *testing.T) {
	t.Parallel()
	s, svc, h, box := management(t)
	for _, proven := range []bool{false, true} {
		if proven {
			confirm(t, s, "yi")
		}
		if w := call(h, "yi", "POST", "/api/ledgers/A/members", `{"email":"stranger@example.test","role":"viewer"}`); w.Code != 201 {
			t.Fatalf("%d %s", w.Code, w.Body)
		}
		testdb.Exec(t, s, "UPDATE ledger_invitations SET reminded_at = 0")
		svc.clock.set(svc.now().Add(reminderAfter))
		if err := svc.RemindInvitees(t.Context(), box.send); err != nil || len(box.mails) != 2 {
			t.Fatalf("%v，寄出 %d 封", err, len(box.mails))
		}
		for _, mail := range box.mails {
			if strings.Contains(mail.Text, "【先問一下對方】") == proven {
				t.Errorf("證明過=%v：%s", proven, mail.Text)
			}
		}
		box.mails = nil
	}
}

// 六個人各邀請同一個人，加號後面都不同：一天最多寄五封，第六封只在站內看得到。
func TestReceivedLimitIgnoresPlus(t *testing.T) {
	t.Parallel()
	s, _, h, box := management(t)
	for i := range 6 {
		id := fmt.Sprint("p", i)
		testdb.User(t, s, id)
		addLedger(t, s, "L"+id, "data-"+id, "UTC", id)
		if w := call(h, id, "POST", "/api/ledgers/L"+id+"/members", fmt.Sprintf(`{"email":"stranger+%d@example.test","role":"viewer"}`, i)); w.Code != 201 {
			t.Fatalf("%d %s", w.Code, w.Body)
		}
	}
	if len(box.mails) != receivedLimit {
		t.Errorf("寄出 %d 封，應為 %d", len(box.mails), receivedLimit)
	}
}
