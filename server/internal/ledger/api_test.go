package ledger

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"regexp"
	"strings"
	"sync"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/letter"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func TestInvitationEmail(t *testing.T) {
	for _, c := range golden.Load[struct {
		Text  string `json:"text"`
		Email string `json:"email"`
		Valid bool   `json:"valid"`
	}](t, "ledger-email") {
		if got := auth.NormalizeEmail(c.Text); got != c.Email || validEmail(got) != c.Valid {
			t.Errorf("%q：得到 %q %v，應為 %q %v", c.Text, got, validEmail(got), c.Email, c.Valid)
		}
	}
}

// sent 是寄出的一封信。
type sent struct {
	letter.Letter
	to string
}

// outbox 收下所有信件，fail 有值時寄送失敗。
type outbox struct {
	mu    sync.Mutex
	mails []sent
	fail  error
	told  []string // 要馬上通知的事，依發生的順序
	quiet bool     // 擁有者沒有打開推播，要改用寄信
	shut  bool     // 不開放註冊
	amid  func()   // 讀邀請讀到一半時做的事
}

func (o *outbox) links() Links {
	tell := func(text string) { o.mu.Lock(); defer o.mu.Unlock(); o.told = append(o.told, text) }
	return Links{
		Mail: o.send, Invited: func(email string) { tell("邀請 " + email) },
		Joined: func(_ context.Context, owner, _ string) (bool, error) { tell("加入 " + owner); return !o.quiet, nil },
		CanRegister: func(context.Context, string) (bool, error) {
			if o.amid != nil {
				o.amid()
			}
			return !o.shut, nil
		},
	}
}

func (o *outbox) send(_ context.Context, to string, mail letter.Letter) error {
	o.mu.Lock()
	defer o.mu.Unlock()
	if o.fail != nil {
		return o.fail
	}
	o.mails = append(o.mails, sent{mail, to})
	return nil
}

var inviteLink = regexp.MustCompile(`href="https://example\.test/settings/ledgers\?invite=([a-f0-9]{64})"`)

// token 取出最後一封信的邀請權杖。
func (o *outbox) token(t *testing.T) string {
	t.Helper()
	last := o.mails[len(o.mails)-1]
	m := inviteLink.FindStringSubmatch(last.HTML)
	if m == nil || !strings.Contains(last.Text, "\nhttps://example.test/settings/ledgers?invite="+m[1]+"\n") {
		t.Fatalf("信件沒有邀請連結：%s", last.Text)
	}
	return m[1]
}

// management 是只登記 ledgers 群組的網站。乙擁有 A、B，甲在 A 是編輯者、在 B 是檢視者。
func management(t *testing.T) (*store.Store, testService, http.Handler, *outbox) {
	t.Helper()
	s, svc := household(t)
	svc.env = config.FromMap(map[string]string{"APP_URL": "https://example.test"})
	box := &outbox{}
	return s, svc, routesOf(svc, box), box
}

func routesOf(svc testService, box *outbox) http.Handler {
	rt := httpapi.NewRouter("ledgers", http.NotFoundHandler())
	rt.Log = svc.log
	svc.Register(rt, &access.Guard{Auth: signedIn{}, Ledgers: svc.Service}, box.links())
	return rt
}

func call(h http.Handler, userID, method, target, body string) *httptest.ResponseRecorder {
	r := httptest.NewRequest(method, target, strings.NewReader(body))
	if userID != "" {
		r.Header.Set("Cookie", "authToken="+userID)
	}
	r.Header.Set("X-Forwarded-For", "203.0.113.9, 10.0.0.1")
	r.Header.Set("User-Agent", "test-agent")
	w := httptest.NewRecorder()
	h.ServeHTTP(w, r)
	return w
}

func expect(t *testing.T, w *httptest.ResponseRecorder, status int, body string) {
	t.Helper()
	if w.Code != status || w.Body.String() != body {
		t.Errorf("得到 %d %s\n應為 %d %s", w.Code, w.Body, status, body)
	}
}

func message(text string) string { return `{"error":"` + text + `"}` }

func TestLedgerList(t *testing.T) {
	t.Parallel()
	s, _, h, _ := management(t)
	testdb.Exec(t, s, "UPDATE financial_ledgers SET timezone = '' WHERE id = 'B'")
	testdb.Exec(t, s, "UPDATE financial_ledgers SET created_at = 7 WHERE id = 'personal:jia'")
	expect(t, call(h, "jia", "GET", "/api/ledgers?ledgerId=missing", ""), 200, `[`+
		`{"id":"A","name":"帳本 A","isShared":true,"isPersonal":false,"role":"editor","ownerUserId":"yi","memberCount":2,"createdAt":1,"timezone":"Pacific/Honolulu"},`+
		`{"id":"B","name":"帳本 B","isShared":true,"isPersonal":false,"role":"viewer","ownerUserId":"yi","memberCount":2,"createdAt":1,"timezone":"Asia/Taipei"},`+
		`{"id":"personal:jia","name":"Personal ledger","isShared":false,"isPersonal":true,"role":"owner","ownerUserId":"jia","memberCount":1,"createdAt":7,"timezone":"Asia/Tokyo"}]`)
	testdb.User(t, s, "new")
	if w := call(h, "new", "GET", "/api/ledgers", ""); !strings.Contains(w.Body.String(), `"id":"personal:new"`) {
		t.Errorf("第一次讀取要建立個人帳本：%s", w.Body)
	}
}

func TestLedgerCreate(t *testing.T) {
	t.Parallel()
	s, _, h, _ := management(t)
	const invalid = "帳本名稱必須為 1 至 80 個字元"
	for _, body := range []string{``, `{}`, `null`, `[]`, `{`, `{"name":"  \u3000"}`, `{"name":0}`, `{"name":"` + strings.Repeat("字", 81) + `"}`, `{"name":"` + strings.Repeat("🌕", 41) + `"}`} {
		expect(t, call(h, "jia", "POST", "/api/ledgers", body), 400, message(invalid))
	}
	name := strings.Repeat("🌕", 40)
	w := call(h, "jia", "POST", "/api/ledgers", `{"name":" `+name+` "}`)
	id := testdb.One[string](t, s, "SELECT id FROM financial_ledgers WHERE name = $1", name)
	expect(t, w, 201, `{"id":"`+id+`","name":"`+name+`","isShared":true,"role":"owner","memberCount":1}`)
	if !testdb.One[bool](t, s, `SELECT owner_user_id = 'jia' AND data_owner_id ~ '^ledger-data:[0-9a-f]{32}$' AND timezone = 'Asia/Tokyo'
		AND is_shared = 1 AND created_at = 1797998400000 AND updated_at = created_at FROM financial_ledgers WHERE id = $1`, id) {
		t.Error("帳本內容不符")
	}
	if got := testdb.One[string](t, s, "SELECT user_id || role FROM ledger_members WHERE ledger_id = $1", id); got != "jiaowner" {
		t.Errorf("成員 %s", got)
	}
	want := []string{id, "jia", "jia@example.test", "owner", "ledger.created", "ledgers", id, "success", "203.0.113.9", "test-agent", "{}"}
	if got := auditRows(t, s); len(got) != 1 || strings.Join(got[0], "|") != strings.Join(want, "|") {
		t.Errorf("稽核 %q", got)
	}
}

// 每個管理操作的權限：非成員和不存在的帳本回應完全相同，檢視者與編輯者不能管理。
func TestManagementAccess(t *testing.T) {
	t.Parallel()
	s, svc, h, _ := management(t)
	const denied, private = "沒有管理此帳本的權限", "個人帳本不支援成員管理"
	for _, op := range [][2]string{
		{"GET", "audit"}, {"GET", "invitations"}, {"DELETE", "invitations"}, {"POST", "members"}, {"PATCH", "members"},
		{"DELETE", "members"}, {"POST", "transfer"}, {"POST", "leave"}, {"GET", "members"},
	} {
		url := func(ledger string) string { return "/api/ledgers/" + ledger + "/" + op[1] }
		expect(t, call(h, "", op[0], url("A"), ""), 401, message("未登入"))
		for _, ledger := range []string{"A", "missing", "personal:yi", "a", "%20A"} {
			expect(t, call(h, "stranger", op[0], url(ledger), ""), 404, notFound)
		}
		if op[1] == "leave" || op[0]+op[1] == "GETmembers" {
			continue
		}
		expect(t, call(h, "jia", op[0], url("A"), ""), 403, message(denied))
		expect(t, call(h, "jia", op[0], url("B"), ""), 403, message(denied))
		expect(t, call(h, "jia", op[0], url("personal:jia"), ""), 400, message(private))
	}
	expect(t, call(h, "jia", "POST", "/api/ledgers/personal:jia/leave", ""), 400, message(private))
	expect(t, call(h, "yi", "POST", "/api/ledgers/A/leave", ""), 409, message("移交帳本擁有權後才能離開"))
	testdb.Exec(t, s, "ALTER TABLE ledger_members DROP CONSTRAINT ledger_members_role_check") // 舊資料庫沒有這個限制
	testdb.Exec(t, s, "UPDATE ledger_members SET role = 'admin' WHERE user_id = 'jia'")
	expect(t, call(h, "jia", "GET", "/api/ledgers/A/members", ""), 404, notFound)
	expect(t, call(h, "jia", "GET", "/api/ledgers", ""), 200, `[]`)
	if run, err := svc.PersonalJobs(httptest.NewRequest("GET", "/api/accounts", nil), user("jia", "UTC")); err != nil || run {
		t.Errorf("不明角色不應觸發個人工作：%v (%v)", run, err)
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM ledger_audit_log"); n != 0 {
		t.Errorf("被拒絕的操作留下 %d 筆稽核", n)
	}
}

func TestMemberList(t *testing.T) {
	t.Parallel()
	s, _, h, _ := management(t)
	testdb.Exec(t, s, "UPDATE ledger_members SET joined_at = 5 WHERE user_id = 'jia'")
	addMember(t, s, "A", "stranger", "viewer")
	expect(t, call(h, "stranger", "GET", "/api/ledgers/A/members", ""), 200,
		`{"ledger":{"id":"A","name":"帳本 A","isShared":true,"role":"viewer"},"members":[`+
			`{"id":"yi","email":"yi@example.test","displayName":"yi","role":"owner","joinedAt":0},`+
			`{"id":"jia","email":"jia@example.test","displayName":"jia","role":"editor","joinedAt":5},`+
			`{"id":"stranger","email":"stranger@example.test","displayName":"stranger","role":"viewer","joinedAt":0}]}`)
	if w := call(h, "jia", "GET", "/api/ledgers/personal:jia/members", ""); w.Code != 200 || !strings.Contains(w.Body.String(), `"isShared":false,"role":"owner"`) {
		t.Errorf("個人帳本 %d %s", w.Code, w.Body)
	}
}

func lastAudit(t *testing.T, s *store.Store) string {
	t.Helper()
	rows := auditRows(t, s)
	testdb.Exec(t, s, "DELETE FROM ledger_audit_log")
	if len(rows) != 1 {
		t.Fatalf("應有 1 筆稽核：%q", rows)
	}
	return strings.Join(rows[0], "|")
}

func roles(t *testing.T, s *store.Store, ledger string) string {
	t.Helper()
	return testdb.One[string](t, s, "SELECT string_agg(user_id || '=' || role, ' ' ORDER BY user_id) FROM ledger_members WHERE ledger_id = $1", ledger)
}

func TestRoleChangeRemovalAndLeave(t *testing.T) {
	t.Parallel()
	s, _, h, _ := management(t)
	const url, choose = "/api/ledgers/A/members", "請提供成員與 editor/viewer 角色"
	for _, body := range []string{``, `{"userId":"jia"}`, `{"role":"editor"}`, `{"userId":"jia","role":"owner"}`, `{"userId":"jia","role":["editor"]}`} {
		expect(t, call(h, "yi", "PATCH", url, body), 400, message(choose))
	}
	expect(t, call(h, "yi", "PATCH", url, `{"userId":"yi","role":"editor"}`), 409, message("帳本擁有者需透過移交功能變更角色"))
	expect(t, call(h, "yi", "PATCH", url, `{"userId":"stranger","role":"editor"}`), 404, message("找不到成員"))
	expect(t, call(h, "yi", "PATCH", url, `{"userId":"jia","role":"viewer"}`), 200, `{"ok":true}`)
	if got := roles(t, s, "A"); got != "jia=viewer yi=owner" {
		t.Error(got)
	}
	if got := lastAudit(t, s); got != `A|yi|yi@example.test|owner|member.role_changed|members|jia|success|||{"role":"viewer"}` {
		t.Error(got)
	}

	const self = "請由其他帳本管理員移除成員，或使用離開功能"
	expect(t, call(h, "yi", "DELETE", url, ``), 400, message(self))
	expect(t, call(h, "yi", "DELETE", url, `{"userId":"yi"}`), 400, message(self))
	expect(t, call(h, "yi", "DELETE", url, `{"userId":"stranger"}`), 404, message("找不到成員"))
	pending := func(ledger string) int {
		return testdb.One[int](t, s, "SELECT count(*) FROM ledger_invitations WHERE ledger_id = $1 AND revoked_at = 0", ledger)
	}
	testdb.Exec(t, s, "UPDATE users SET email = 'Jia.Jia@Gmail.com' WHERE id = 'jia'")
	addInvite(t, s, "iA", "A", "jiajia+home@gmail.com", "editor", "token-A") // 換一種寫法也送得到他的信箱，一樣要收回
	addInvite(t, s, "iB", "B", "jia@example.test", "editor", "token-B")
	expect(t, call(h, "yi", "DELETE", url, `{"userId":"jia"}`), 200, `{"ok":true}`)
	if roles(t, s, "A") != "yi=owner" || pending("A") != 0 || pending("B") != 1 {
		t.Error("要移除成員，並只撤銷這本帳本的邀請")
	}
	if got := lastAudit(t, s); got != `A|yi|yi@example.test|owner|member.removed|members|jia|success|||{}` {
		t.Error(got)
	}
	expect(t, call(h, "jia", "GET", url, ""), 404, notFound)

	expect(t, call(h, "jia", "POST", "/api/ledgers/B/leave", ""), 200, `{"ok":true}`)
	if roles(t, s, "B") != "yi=owner" || pending("B") != 0 {
		t.Error("離開後不能再用舊邀請加入")
	}
	if got := lastAudit(t, s); got != `B|jia|jia@example.test|viewer|member.left|members|jia|success|||{}` {
		t.Error(got)
	}
}

func TestTransfer(t *testing.T) {
	t.Parallel()
	s, _, h, _ := management(t)
	const url = "/api/ledgers/A/transfer"
	expect(t, call(h, "yi", "POST", url, ``), 400, message("請選擇另一位帳本成員"))
	expect(t, call(h, "yi", "POST", url, `{"userId":"yi"}`), 400, message("請選擇另一位帳本成員"))
	expect(t, call(h, "yi", "POST", url, `{"userId":"stranger"}`), 404, message("找不到可接任的成員"))
	for _, inactive := range []string{"0", "NULL"} {
		testdb.Exec(t, s, "UPDATE users SET is_active = "+inactive+" WHERE id = 'jia'")
		expect(t, call(h, "yi", "POST", url, `{"userId":"jia"}`), 404, message("找不到可接任的成員"))
	}
	testdb.Exec(t, s, "UPDATE users SET is_active = 1 WHERE id = 'jia'")
	testdb.Exec(t, s, "UPDATE financial_ledgers SET owner_user_id = 'stranger' WHERE id = 'A'")
	expect(t, call(h, "yi", "POST", url, `{"userId":"jia"}`), 409, message("帳本擁有權已變更，請重新整理"))
	testdb.Exec(t, s, "UPDATE financial_ledgers SET owner_user_id = 'yi' WHERE id = 'A'")
	expect(t, call(h, "yi", "POST", url, `{"userId":"jia"}`), 200, `{"ok":true,"newOwnerId":"jia"}`)
	if got := roles(t, s, "A") + testdb.One[string](t, s, "SELECT owner_user_id FROM financial_ledgers WHERE id = 'A'"); got != "jia=owner yi=editorjia" {
		t.Error(got)
	}
	if got := lastAudit(t, s); got != `A|yi|yi@example.test|owner|ledger.ownership_transferred|members|jia|success|||{}` {
		t.Error(got)
	}
	expect(t, call(h, "yi", "POST", url, `{"userId":"jia"}`), 403, message("沒有管理此帳本的權限"))
}

func TestAuditLog(t *testing.T) {
	t.Parallel()
	s, _, h, _ := management(t)
	testdb.Exec(t, s, `INSERT INTO ledger_audit_log (id, ledger_id, actor_user_id, actor_role, action, result, metadata, created_at)
		SELECT 'x' || lpad(n::text, 3, '0'), 'A', 'jia', 'editor', 'a', 'success', CASE n WHEN 250 THEN '' ELSE '{"n":1}' END, n / 2 FROM generate_series(1, 250) n`)
	testdb.Exec(t, s, `INSERT INTO ledger_audit_log (id, ledger_id, actor_user_id, actor_role, action, result, created_at) VALUES ('b', 'B', 'jia', 'viewer', 'a', 'success', 999)`)
	row := func(id, metadata, at string) string {
		return `{"id":"` + id + `","actorUserId":"jia","actorEmail":"","actorRole":"editor","action":"a","resourceType":"","resourceId":"","result":"success","ipAddress":"","userAgent":"","metadata":"` + metadata + `","createdAt":` + at + `}`
	}
	expect(t, call(h, "yi", "GET", "/api/ledgers/A/audit?limit=2.9", ""), 200, "["+row("x250", "{}", "125")+","+row("x249", `{\"n\":1}`, "124")+"]")
	for query, want := range map[string]int{
		"": 100, "?limit=": 100, "?limit=0": 100, "?limit=abc": 100, "?limit=-5": 1, "?limit=0.5": 1, "?limit=1e2": 100, "?limit=0x10": 16,
		"?limit=201": 200, "?limit=Infinity": 200, "?limit=%203%20": 3, "?limit=4&limit=5": 4,
	} {
		w := call(h, "yi", "GET", "/api/ledgers/A/audit"+query, "")
		if got := strings.Count(w.Body.String(), `"id":`); w.Code != 200 || got != want {
			t.Errorf("%s：%d，%d 筆，應為 %d 筆", query, w.Code, got, want)
		}
	}
}

func addInvite(t *testing.T, s *store.Store, id, ledger, email, role, token string) {
	t.Helper()
	testdb.Exec(t, s, `INSERT INTO ledger_invitations (id, ledger_id, email, role, token_hash, invited_by, created_at, expires_at)
		VALUES ($1, $2, $3, $4, $5, 'yi', 1, 9999999999999)`, id, ledger, email, role, hashToken(token))
}

func TestInvitationLifecycle(t *testing.T) {
	t.Parallel()
	s, svc, h, box := management(t)
	const members, invitations, accept = "/api/ledgers/A/members", "/api/ledgers/A/invitations", "/api/ledgers/invitations/accept"
	for body, want := range map[string]string{
		`{"email":"bad","role":"nope"}`:                                     "請輸入有效的電子郵件",
		`{"email":"` + strings.Repeat("a", 250) + `@b.cd","role":"editor"}`: "請輸入有效的電子郵件",
		`{"email":"stranger@example.test","role":"owner"}`:                  "邀請角色只能是 editor 或 viewer",
		`{"email":"stranger@example.test"}`:                                 "邀請角色只能是 editor 或 viewer",
	} {
		expect(t, call(h, "yi", "POST", members, body), 400, message(want))
	}
	expect(t, call(h, "yi", "POST", members, `{"email":" YI@example.test ","role":"editor"}`), 409, message("你已是此帳本的成員"))
	testdb.Exec(t, s, "UPDATE users SET email = 'Jia@Example.test' WHERE id = 'jia'")
	expect(t, call(h, "yi", "POST", members, `{"email":"jia@example.test","role":"editor"}`), 409, message("此電子郵件已是帳本成員"))

	testdb.Exec(t, s, `UPDATE financial_ledgers SET name = '<b>"家"&''用''' WHERE id = 'A'`)
	invite := func(role string) (id, token string) {
		t.Helper()
		w := call(h, "yi", "POST", members, `{"email":" Stranger@Example.test","role":"`+role+`"}`)
		id = testdb.One[string](t, s, "SELECT id FROM ledger_invitations WHERE accepted_at = 0 AND revoked_at = 0")
		expect(t, w, 201, `{"id":"`+id+`","email":"stranger@example.test","role":"`+role+`","expiresAt":1798603200000,"mailed":true}`)
		return id, box.token(t)
	}
	first, old := invite("editor")
	if got := box.mails[0]; got.to != "stranger@example.test" || got.Subject != "yi 邀請你一起記帳｜共用帳本邀請" ||
		!strings.Contains(got.HTML, "&lt;b&gt;&#34;家&#34;&amp;&#39;用&#39;</td>") || !strings.Contains(got.Text, "\n期限：12 月 30 日（週三）13:00（UTC+09:00）到期\n") {
		t.Errorf("信件 %s\n%s", got.Subject, got.Text)
	}
	if got := lastAudit(t, s); got != `A|yi|yi@example.test|owner|member.invited|invitations|`+first+`|success|203.0.113.9|test-agent|{"email":"stranger@example.test","role":"editor"}` {
		t.Error(got)
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM ledger_invitations i WHERE i::text LIKE '%' || $1 || '%'", old); n != 0 {
		t.Error("資料庫不能存權杖原文")
	}
	id, token := invite("viewer")
	if !strings.Contains(box.mails[1].Text, "你能做什麼：只能看，不能改") {
		t.Error(box.mails[1].Text)
	}
	expect(t, call(h, "jia", "POST", accept, `{"token":"`+old+`"}`), 404, message("邀請連結無效或已失效")) // 舊連結對別人已經沒有用
	expect(t, call(h, "yi", "GET", invitations, ""), 200, `[{"id":"`+id+`","email":"stranger@example.test","role":"viewer","createdAt":1797998400000,"expiresAt":1798603200000,"status":"pending"}]`)

	for _, body := range []string{``, `{"token":"x"}`, `{"token":"` + strings.Repeat("g", 64) + `"}`, `{"token":"` + strings.Repeat("a", 64) + `"}`} {
		expect(t, call(h, "stranger", "POST", accept, body), 404, message("邀請連結無效或已失效"))
	}
	expect(t, call(h, "", "POST", accept, `{"token":"`+token+`"}`), 401, message("未登入"))
	expect(t, call(h, "jia", "POST", accept, `{"token":"`+token+`"}`), 403, message("請使用收到邀請的電子郵件帳號登入"))
	testdb.Exec(t, s, "DELETE FROM ledger_audit_log")
	expect(t, call(h, "stranger", "POST", accept, `{"token":" `+strings.ToUpper(token)+` "}`), 200, `{"ledgerId":"A","ledgerName":"<b>\"家\"&'用'","role":"viewer","accepted":true}`)
	if got := lastAudit(t, s); got != `A|stranger|stranger@example.test|viewer|invitation.accepted|members|stranger|success|||{}` {
		t.Error(got)
	}
	expect(t, call(h, "stranger", "POST", accept, `{"token":"`+token+`"}`), 200, `{"ledgerId":"A","ledgerName":"<b>\"家\"&'用'","role":"viewer","accepted":true}`)
	expect(t, call(h, "yi", "GET", invitations, ""), 200, `[]`)

	// 已是成員時回傳現在的角色，邀請保持未使用。
	addInvite(t, s, "again", "A", "stranger@example.test", "editor", strings.Repeat("b", 64))
	expect(t, call(h, "stranger", "POST", accept, `{"token":"`+strings.Repeat("b", 64)+`"}`), 200, `{"ledgerId":"A","ledgerName":"<b>\"家\"&'用'","role":"viewer","accepted":true}`)
	expect(t, call(h, "yi", "DELETE", invitations, ``), 400, message("缺少邀請識別碼"))
	expect(t, call(h, "yi", "DELETE", "/api/ledgers/B/invitations", `{"invitationId":"again"}`), 404, message("找不到待處理邀請"))
	expect(t, call(h, "yi", "DELETE", invitations, `{"invitationId":"again"}`), 200, `{"ok":true}`)
	if got := lastAudit(t, s); got != `A|yi|yi@example.test|owner|invitation.revoked|invitations|again|success|||{}` {
		t.Error(got)
	}
	expect(t, call(h, "yi", "DELETE", invitations, `{"invitationId":"again"}`), 404, message("找不到待處理邀請"))

	// 剛好到期就失效。
	removeMember(t, s, "A", "stranger")
	_, token = invite("editor")
	svc.clock.set(svc.now().Add(invitationTTL))
	expect(t, call(h, "stranger", "POST", accept, `{"token":"`+token+`"}`), 404, message("邀請連結無效或已失效"))
	expect(t, call(h, "yi", "GET", invitations, ""), 200, `[]`)
}

func TestInvitationMailFailure(t *testing.T) {
	t.Parallel()
	s, svc, h, box := management(t)
	const members, body = "/api/ledgers/A/members", `{"email":"stranger@example.test","role":"viewer"}`
	check := func(why string) { // 對方用這個信箱登入就看得到，所以邀請要留著，並讓畫面知道信沒有寄出
		t.Helper()
		if w := call(h, "yi", "POST", members, body); w.Code != 201 || !strings.HasSuffix(w.Body.String(), `"mailed":false}`) {
			t.Errorf("%s：%d %s", why, w.Code, w.Body)
		}
		if n := testdb.One[int](t, s, "SELECT count(*) FROM ledger_invitations WHERE revoked_at = 0"); n != 1 {
			t.Errorf("%s：有效的邀請有 %d 個", why, n)
		}
		got := lastAudit(t, s)
		if !strings.HasPrefix(got, `A|yi|yi@example.test|owner|member.invited|invitations|`) || !strings.HasSuffix(got, `|success|203.0.113.9|test-agent|{"email":"stranger@example.test","role":"viewer","unsent":true}`) {
			t.Errorf("%s：%s", why, got)
		}
	}
	box.fail = errors.New("寄不出去")
	check("寄送失敗")
	if !strings.Contains(svc.logs.String(), "寄不出去") {
		t.Error("要留下原因")
	}
	box.fail = nil
	svc.env = config.FromMap(map[string]string{"APP_URL": "file:///untrusted"})
	h = routesOf(svc, box)
	check("網址不可信任")
	if len(box.mails) != 0 {
		t.Error("沒有可信任的網址時不能寄信")
	}

	// 使用者中途離開，邀請信仍要寄完並留下結果。
	svc.env = config.FromMap(map[string]string{"APP_URL": "https://example.test"})
	ctx, cancel := context.WithCancel(t.Context())
	a := api{svc.Service, Links{Mail: func(ctx context.Context, to string, mail letter.Letter) error {
		cancel()
		return errors.Join(ctx.Err(), box.send(ctx, to, mail))
	}}, nil}
	r := httptest.NewRequestWithContext(ctx, "POST", members, strings.NewReader(body))
	r.SetPathValue("ledgerId", "A")
	if resp, err := a.invite(r, user("yi", "UTC")); err != nil || resp.Status != 201 {
		t.Errorf("得到 %v %v", resp, err)
	}
}

func TestInvitationLimit(t *testing.T) {
	t.Parallel()
	s, svc, h, _ := management(t)
	hour := svc.now().UnixMilli() - 3_600_000
	testdb.Exec(t, s, `INSERT INTO ledger_invitations (id, ledger_id, email, role, token_hash, invited_by, created_at, expires_at)
		SELECT 'l' || n, 'B', 'x@example.test', 'viewer', 'h' || n, 'yi', $1::bigint - (n = 20)::int, 1 FROM generate_series(1, 20) n`, hour)
	for i, want := range []int{201, 429} {
		if w := call(h, "yi", "POST", "/api/ledgers/A/members", `{"email":"new@example.test","role":"viewer"}`); w.Code != want {
			t.Errorf("第 %d 次：%d %s", i+1, w.Code, w.Body)
		} else if want == 429 {
			expect(t, w, 429, message("邀請寄送次數過多，請稍後再試"))
		}
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM ledger_invitations WHERE revoked_at = 0 AND ledger_id = 'A'"); n != 1 {
		t.Errorf("超過次數時不能撤銷原本的邀請，剩 %d 個", n)
	}
}
