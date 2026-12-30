package ledger

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// signedIn 用 Cookie 的內容當作登入者，讓測試走完整的權限入口。
type signedIn struct{}

func (signedIn) Authenticate(r *http.Request) (auth.Identity, error) {
	c, err := r.Cookie("authToken")
	if err != nil {
		return auth.Identity{}, httpapi.Reject(http.StatusUnauthorized, "未登入")
	}
	id := user(c.Value, "Asia/Tokyo")
	if email := r.Header.Get("X-Test-Email"); email != "" {
		id.Email = email
	}
	return id, nil
}

func (signedIn) CheckAdmin(*http.Request, auth.Identity, bool) error { return nil }

// site 是接上真正 Service 的權限入口，處理函式回報這次會存取誰的資料。
func site(svc testService) http.Handler {
	g := &access.Guard{Auth: signedIn{}, Ledgers: svc.Service}
	return httpapi.Serve(svc.log, g.LedgerWrite(func(_ *http.Request, id auth.Identity) (*httpapi.Response, error) {
		return httpapi.JSON(http.StatusOK, map[string]string{"owner": id.OwnerID, "actor": id.ActorID, "timezone": id.Timezone})
	}))
}

func send(h http.Handler, userID, method, target, ledger string) *httptest.ResponseRecorder {
	r := httptest.NewRequest(method, target, nil)
	r.Header.Set("Cookie", "authToken="+userID)
	if ledger != "" {
		r.Header.Set("X-Ledger-Id", ledger)
	}
	w := httptest.NewRecorder()
	h.ServeHTTP(w, r)
	return w
}

const (
	notFound = `{"error":"找不到帳本或沒有存取權"}`
	readOnly = `{"error":"此帳本為唯讀，無法修改資料"}`
	mismatch = `{"error":"帳本識別碼不一致"}`
)

// 甲、乙各有個人帳本，另有兩本共用帳本。甲在 A 是編輯者、在 B 是檢視者。
func household(t *testing.T) (*store.Store, testService) {
	t.Helper()
	s := testdb.New(t)
	svc := newService(t, s, nil)
	for _, id := range []string{"jia", "yi", "stranger"} {
		testdb.User(t, s, id)
		if _, err := svc.EnsurePersonal(t.Context(), id); err != nil {
			t.Fatal(err)
		}
	}
	addLedger(t, s, "A", "data-A", "Pacific/Honolulu", "yi")
	addLedger(t, s, "B", "data-B", "UTC", "yi")
	addMember(t, s, "A", "jia", "editor")
	addMember(t, s, "B", "jia", "viewer")
	return s, svc
}

func TestLedgerAccess(t *testing.T) {
	t.Parallel()
	s, svc := household(t)
	h := site(svc)
	own := `{"actor":"jia","owner":"jia","timezone":"Asia/Tokyo"}`
	inA := `{"actor":"jia","owner":"data-A","timezone":"Pacific/Honolulu"}`
	inB := `{"actor":"jia","owner":"data-B","timezone":"UTC"}`
	long := strings.Repeat("x", 100_000)
	for _, c := range []struct {
		name, method, query, ledger string
		status                      int
		body                        string
		audits                      int
	}{
		{"沒有指定", "GET", "", "", 200, own, 0},
		{"指定自己的個人帳本", "POST", "", "personal:jia", 200, own, 1},
		{"甲指定乙的個人帳本", "GET", "", "personal:yi", 404, notFound, 0},
		{"甲用網址指定乙的個人帳本", "GET", "?ledgerId=personal:yi", "", 404, notFound, 0},
		{"甲寫入乙的個人帳本", "POST", "", "personal:yi", 404, notFound, 0},
		{"帳本不存在，回應和沒有權限相同", "GET", "", "missing", 404, notFound, 0},
		{"LED-01 標頭和網址不同", "GET", "?ledgerId=A", "B", 400, mismatch, 0},
		{"LED-01 其中一個是別人的帳本", "GET", "?ledgerId=personal:yi", "A", 400, mismatch, 0},
		{"標頭和網址相同", "GET", "?ledgerId=A", "A", 200, inA, 0},
		{"編輯者寫入", "POST", "", "A", 200, inA, 1},
		{"檢視者讀取", "GET", "", "B", 200, inB, 0},
		{"LED-03 檢視者寫入", "DELETE", "", "B", 403, readOnly, 1},
		{"前後有空白", "GET", "", "  A\t", 200, inA, 0},
		{"網址前後有空白", "GET", "?ledgerId=%20A+", "", 200, inA, 0},
		{"只有空白", "GET", "?ledgerId=%20", "   ", 200, own, 0},
		{"空字串", "GET", "?ledgerId=", "", 200, own, 0},
		{"大小寫不同", "GET", "", "a", 404, notFound, 0},
		{"極長字串", "GET", "", long, 404, notFound, 0},
		{"網址的極長字串", "POST", "?ledgerId=" + long, "", 404, notFound, 0},
		{"無效的網址編碼不能變成沒有指定", "POST", "?ledgerId=A%", "", 404, notFound, 0},
		{"分號不能變成沒有指定", "POST", "?ledgerId=A;b", "", 404, notFound, 0},
		{"不是 UTF-8 的標頭", "GET", "", "A\xff", 404, notFound, 0},
	} {
		t.Run(c.name, func(t *testing.T) {
			testdb.Exec(t, s, "DELETE FROM ledger_audit_log")
			w := send(h, "jia", c.method, "/api/transactions/tx-1"+c.query, c.ledger)
			if w.Code != c.status || w.Body.String() != c.body {
				t.Errorf("得到 %d %s，應為 %d %s", w.Code, w.Body, c.status, c.body)
			}
			if got := auditRows(t, s); len(got) != c.audits {
				t.Errorf("留下 %d 筆稽核，應為 %d 筆：%q", len(got), c.audits, got)
			}
		})
	}
	t.Run("重複的標頭不能只看第一個", func(t *testing.T) {
		r := httptest.NewRequest("GET", "/api/transactions", nil)
		r.Header["X-Ledger-Id"] = []string{"A", "B"}
		if _, err := svc.Resolve(r, user("jia", "UTC"), false); err == nil {
			t.Error("兩個帳本 ID 接起來不是有效的帳本")
		}
	})
}

// LED-04、LED-05：成員資格每次都重新查，資料屬於帳本，稽核記錄操作者。
func TestRemovedMemberLosesAccessImmediately(t *testing.T) {
	t.Parallel()
	s, svc := household(t)
	h := site(svc)
	if w := send(h, "jia", "POST", "/api/transactions", "A"); w.Code != 200 || !strings.Contains(w.Body.String(), `"owner":"data-A"`) {
		t.Fatalf("%d %s", w.Code, w.Body)
	}
	want := []string{"A", "jia", "jia@example.test", "editor", "POST /api/transactions", "transactions", "", "success", "192.0.2.1", "", "{}"}
	if got := auditRows(t, s); len(got) != 1 || strings.Join(got[0], "|") != strings.Join(want, "|") {
		t.Fatalf("稽核是 %q，應為 %q", got, want)
	}
	removeMember(t, s, "A", "jia")
	for _, method := range []string{"GET", "POST"} {
		if w := send(h, "jia", method, "/api/transactions", "A"); w.Code != 404 || w.Body.String() != notFound {
			t.Errorf("%s 移除後得到 %d %s", method, w.Code, w.Body)
		}
	}
	// 同時在兩個帳本的成員，只失去被移除的那一本。
	if w := send(h, "jia", "GET", "/api/transactions", "B"); w.Code != 200 {
		t.Errorf("另一本帳本得到 %d", w.Code)
	}
	if n := len(auditRows(t, s)); n != 1 {
		t.Errorf("非成員的請求不應留下帳本稽核，共 %d 筆", n)
	}
	testdb.Exec(t, s, "UPDATE ledger_members SET role = 'viewer' WHERE ledger_id = 'A' AND user_id = 'yi'")
	if w := send(h, "yi", "POST", "/api/transactions", "A"); w.Code != 403 {
		t.Errorf("降為檢視者後寫入得到 %d", w.Code)
	}
}

func TestPersonalJobs(t *testing.T) {
	t.Parallel()
	_, svc := household(t)
	for target, want := range map[string]bool{
		"/api/accounts":                        true,
		"/api/accounts?ledgerId=personal:jia":  true,
		"/api/accounts?ledgerId=A":             false,
		"/api/accounts?ledgerId=personal:yi":   false,
		"/api/accounts?ledgerId=missing":       false,
		"/api/accounts?ledgerId=%20&ledgerId=": true,
	} {
		if got, err := svc.PersonalJobs(httptest.NewRequest("GET", target, nil), user("jia", "UTC")); err != nil || got != want {
			t.Errorf("%s 得到 %v (%v)，應為 %v", target, got, err, want)
		}
	}
	r := httptest.NewRequest("GET", "/api/accounts?ledgerId=personal:jia", nil)
	r.Header.Set("X-Ledger-Id", "A")
	if got, err := svc.PersonalJobs(r, user("jia", "UTC")); err != nil || got {
		t.Errorf("帳本 ID 不一致時不應處理個人工作：%v (%v)", got, err)
	}
}

func TestAutomaticJobsFromResolve(t *testing.T) {
	t.Parallel()
	s, _ := household(t)
	var calls []string
	note := func(name string) func(context.Context, string, string, access.LedgerActor) {
		return func(_ context.Context, owner, timezone string, by access.LedgerActor) {
			calls = append(calls, strings.Join([]string{name, owner, timezone, by.LedgerID, by.ActorID, by.Email, string(by.Role)}, " "))
		}
	}
	svc := newService(t, s, &access.Hooks{LedgerRecurring: note("固定收支"), LedgerStockRecurring: note("定期定額")})
	inA := " data-A Pacific/Honolulu A jia jia@example.test editor"
	for _, c := range []struct {
		name, method, target string
		automatic            bool
		want                 string
	}{
		{"編輯者", "GET", "/api/accounts?ledgerId=A", true, "固定收支" + inA + "\n定期定額" + inA},
		{"不順便寫入的端點", "GET", "/api/accounts?ledgerId=A", false, ""},
		{"檢視者", "GET", "/api/accounts?ledgerId=B", true, ""},
		{"個人帳本", "GET", "/api/accounts", true, ""},
		{"手動執行定期定額", "POST", "/api/stock-recurring/process?ledgerId=A", true, "固定收支" + inA},
		{"讀取定期定額", "GET", "/api/stock-recurring/process?ledgerId=A", true, "固定收支" + inA + "\n定期定額" + inA},
	} {
		calls = nil
		if _, err := svc.Resolve(httptest.NewRequest(c.method, c.target, nil), user("jia", "UTC"), c.automatic); err != nil {
			t.Fatal(err)
		}
		if got := strings.Join(calls, "\n"); got != c.want {
			t.Errorf("%s 觸發了 %q，應為 %q", c.name, got, c.want)
		}
	}
}

// 沒有代理時 Next.js 會補上連線位址；有送標頭就照原文，就算是空的也一樣。
func TestAuditAddress(t *testing.T) {
	t.Parallel()
	for _, c := range []struct {
		header []string
		remote string
		want   string
	}{
		{nil, "203.0.113.9:5000", "203.0.113.9"},
		{nil, "[2001:db8::1]:5000", "2001:db8::1"},
		{[]string{""}, "203.0.113.9:5000", ""},
		{[]string{" 198.51.100.1 , 203.0.113.7"}, "10.0.0.1:1", "198.51.100.1"},
		{[]string{"::ffff:198.51.100.1", "203.0.113.7"}, "10.0.0.1:1", "::ffff:198.51.100.1"},
	} {
		r := &http.Request{Header: http.Header{}, RemoteAddr: c.remote}
		if c.header != nil {
			r.Header["X-Forwarded-For"] = c.header
		}
		if got := forwardedFor(r); got != c.want {
			t.Errorf("%q 得到 %q，應為 %q", c.header, got, c.want)
		}
	}
}

// 奇怪的標頭不能讓稽核寫不進去，否則檢視者可以不留紀錄地嘗試寫入。
func TestDeniedAuditCannotBeAvoided(t *testing.T) {
	t.Parallel()
	s, svc := household(t)
	ctx, leave := context.WithCancel(t.Context())
	r := httptest.NewRequestWithContext(ctx, "POST", "/api/transactions/%FF%00?ledgerId=B", nil)
	r.Header.Set("User-Agent", "bad\xff\xfe")
	r.Header.Set("X-Forwarded-For", "\xff")
	if _, err := svc.Resolve(r, user("jia", "UTC"), true); err == nil {
		t.Fatal("檢視者不能寫入")
	}
	got := auditRows(t, s)
	if len(got) != 1 || strings.Join(got[0][3:], "|") != "viewer|POST /api/transactions/%FF%00|transactions|%FF%00|denied_read_only|ÿ|badÿþ|{}" {
		t.Fatalf("稽核是 %q", got)
	}
	// 稽核寫不進去時，不能只回 403 而沒有留下紀錄。
	testdb.Exec(t, s, "ALTER TABLE ledger_audit_log RENAME TO away")
	var reject *httpapi.RejectError
	if _, err := svc.Resolve(r, user("jia", "UTC"), true); err == nil || errors.As(err, &reject) {
		t.Errorf("稽核失敗應是伺服器錯誤，得到 %v", err)
	}
	leave()
}

// 20 個請求同時建立個人帳本，不能重複也不能失敗。
func TestEnsurePersonalConcurrently(t *testing.T) {
	t.Parallel()
	s := testdb.NewSize(t, testdb.Workers)
	svc := newService(t, s, nil)
	testdb.User(t, s, "safe")
	testdb.User(t, s, "unsafe")
	testdb.Warm(t, s, testdb.Workers)

	// 對照組：先查再寫，沒有交給主鍵處理衝突。
	var failed atomic.Int32
	testdb.Together(testdb.Workers, func(int) {
		var exists bool
		if err := s.Pool.QueryRow(t.Context(), "SELECT EXISTS (SELECT FROM financial_ledgers WHERE id = 'personal:unsafe')").Scan(&exists); err != nil {
			t.Error(err)
		}
		time.Sleep(20 * time.Millisecond)
		if !exists {
			if _, err := s.Pool.Exec(t.Context(), `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id)
				VALUES ('personal:unsafe', 'Personal ledger', 'unsafe', 'unsafe')`); store.IsUnique(err) {
				failed.Add(1)
			}
		}
	})
	if failed.Load() == 0 {
		t.Error("對照組沒有重現同時建立的衝突")
	}

	testdb.Together(testdb.Workers, func(int) {
		if id, err := svc.EnsurePersonal(t.Context(), "safe"); err != nil || id != "personal:safe" {
			t.Errorf("得到 %q (%v)", id, err)
		}
	})
	got := testdb.One[string](t, s, `SELECT string_agg(concat_ws(' ', l.name, l.owner_user_id, l.data_owner_id, l.is_shared, l.timezone, l.created_at, m.role, m.joined_at), ',')
		FROM financial_ledgers l JOIN ledger_members m ON m.ledger_id = l.id WHERE l.id = 'personal:safe'`)
	if want := "Personal ledger safe safe 0 Asia/Taipei 1797998400000 owner 1797998400000"; got != want {
		t.Errorf("得到 %q，應為 %q", got, want)
	}
}

func TestEnsurePersonalWhileUserIsDeleted(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	svc := newService(t, s, nil)
	testdb.User(t, s, "leaving")
	done := make(chan error, 1)
	err := s.InTx(t.Context(), func(tx pgx.Tx) error {
		if _, err := tx.Exec(t.Context(), "DELETE FROM users WHERE id = 'leaving'"); err != nil {
			return err
		}
		go func() { _, err := svc.EnsurePersonal(t.Context(), "leaving"); done <- err }()
		waitForLock(t, s)
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if err := <-done; err != nil {
		t.Errorf("使用者剛被刪除時不應失敗：%v", err)
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM financial_ledgers"); n != 0 {
		t.Errorf("替已刪除的使用者建立了 %d 本帳本", n)
	}
}

func TestScope(t *testing.T) {
	t.Parallel()
	s, svc := household(t)
	ctx := t.Context()
	for _, c := range []struct {
		name, user, ledger string
		write              bool
		want               Scope
		err                error
	}{
		{"沒有指定用個人帳本", "jia", "", true, Scope{"personal:jia", "jia", auth.RoleOwner, false, "Personal ledger", "Asia/Taipei"}, nil},
		{"前後有空白", " jia ", " A ", true, Scope{"A", "data-A", auth.RoleEditor, true, "帳本 A", "Pacific/Honolulu"}, nil},
		{"檢視者讀取", "jia", "B", false, Scope{"B", "data-B", auth.RoleViewer, true, "帳本 B", "UTC"}, nil},
		{"檢視者寫入，帳本只給稽核用", "jia", "B", true, Scope{"B", "data-B", auth.RoleViewer, true, "帳本 B", "UTC"}, ErrReadOnly},
		{"別人的個人帳本", "jia", "personal:yi", false, Scope{}, ErrNotMember},
		{"不存在", "jia", "missing", false, Scope{}, ErrNotMember},
		{"極長字串", "jia", strings.Repeat("x", 100_000), false, Scope{}, ErrNotMember},
		{"沒有使用者", " ", "A", false, Scope{}, ErrNotFound},
		{"使用者不存在", "ghost", "", false, Scope{}, ErrNotMember},
	} {
		if got, err := svc.ResolveScope(ctx, c.user, c.ledger, c.write); !errors.Is(err, c.err) || got != c.want {
			t.Errorf("%s 得到 %+v (%v)，應為 %+v (%v)", c.name, got, err, c.want, c.err)
		}
	}

	for _, c := range []struct {
		user, ledger string
		owner        string
		err          error
	}{{"yi", "A", "data-A", nil}, {"jia", "A", "", ErrNotOwner}, {"jia", "B", "", ErrNotOwner}, {"jia", "", "jia", nil}, {"stranger", "A", "", ErrNotMember}} {
		if got, err := svc.ResolveBundle(ctx, c.user, c.ledger); !errors.Is(err, c.err) || got.OwnerID != c.owner {
			t.Errorf("備份 %s %q 得到 %+v (%v)", c.user, c.ledger, got, err)
		}
	}

	testdb.Exec(t, s, "UPDATE financial_ledgers SET created_at = 2 WHERE id = 'B'")
	list := func() string {
		rows, err := svc.ListAuthorized(ctx, "jia")
		if err != nil {
			t.Fatal(err)
		}
		var ids []string
		for _, l := range rows {
			ids = append(ids, l.LedgerID+"="+string(l.Role))
		}
		return strings.Join(ids, " ")
	}
	if got := list(); got != "B=viewer A=editor personal:jia=owner" {
		t.Errorf("帳本清單 %q", got)
	}
	if _, err := svc.AuthorizeRecipient(ctx, "jia", "A"); err != nil {
		t.Errorf("仍是成員時可以收到通知：%v", err)
	}
	removeMember(t, s, "A", "jia")
	if _, err := svc.AuthorizeRecipient(ctx, "jia", "A"); !errors.Is(err, ErrNotMember) {
		t.Errorf("移除後不可再收到通知：%v", err)
	}
	if got := list(); got != "B=viewer personal:jia=owner" {
		t.Errorf("移除後的帳本清單 %q", got)
	}
	if rows, err := svc.ListAuthorized(ctx, ""); err != nil || rows == nil || len(rows) != 0 {
		t.Errorf("沒有使用者時應是空清單：%v (%v)", rows, err)
	}
}

func TestWriteAuditMetadata(t *testing.T) {
	t.Parallel()
	s, _ := household(t)
	ordered := struct {
		Email string    `json:"email"`
		Role  auth.Role `json:"role"`
		Extra string    `json:"a"`
	}{"<a&b>@example.test", auth.RoleViewer, "中文"}
	err := s.InTx(t.Context(), func(tx pgx.Tx) error {
		return WriteAudit(t.Context(), tx, 5, AuditEntry{LedgerID: "A", ActorID: "jia", ActorRole: auth.RoleEditor, Action: "member.invite", Result: "success", Metadata: ordered})
	})
	if err != nil {
		t.Fatal(err)
	}
	if got := auditRows(t, s)[0][10]; got != `{"email":"<a&b>@example.test","role":"viewer","a":"中文"}` {
		t.Errorf("metadata 是 %s", got)
	}
	if err := WriteAudit(t.Context(), s.Pool, 5, AuditEntry{LedgerID: "missing"}); err == nil {
		t.Error("寫入失敗要回傳錯誤")
	}
}
