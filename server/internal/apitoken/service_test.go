package apitoken

import (
	"context"
	"errors"
	"net/http"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const (
	badToken = `{"error":"API Token 無效、已過期或已撤銷","code":"Unauthorized"}`
	noToken  = `{"error":"請以 Authorization: Bearer <API Token> 呼叫","code":"Unauthorized"}`
	tooMany  = `{"error":"請求過於頻繁，請稍後再試","code":"RateLimited"}`
)

func ok(*http.Request, Token) (*httpapi.Response, error) { return JSON(200, "ok") }

// INT-01、INT-02：既有權杖可以直接使用，無效的權杖一律回相同的 401。
func TestRequireToken(t *testing.T) {
	f := setup(t, testdb.New(t))
	s, now := f.d.Store, start.UnixMilli()
	for _, id := range []string{"u1", "off", "unknown"} {
		testdb.User(t, s, id)
	}
	testdb.Exec(t, s, "UPDATE users SET is_active = 0 WHERE id = 'off'")
	testdb.Exec(t, s, "UPDATE users SET is_active = NULL WHERE id = 'unknown'")
	for _, c := range []struct {
		id, user         string
		expires, revoked any
		status           int
	}{
		{"forever", "u1", 0, 0, 200}, {"null", "u1", nil, nil, 200}, {"expiring", "u1", now, 0, 200}, {"expired", "u1", now - 1, 0, 401},
		{"revoked", "u1", 0, 1, 401}, {"disabled", "off", 0, 0, 401}, {"disabled-null", "unknown", 0, 0, 401},
	} {
		token := "ap_api_" + c.id
		f.insertToken(c.id, c.user, token, "accounts:read", c.expires, c.revoked)
		r := bearerRequest("GET", "/api/v1/me", token, "")
		w := f.serve(From(f.d).Guard(ok, AccountsRead), r)
		if c.status == 200 {
			check(t, c.id, w, 200, `"ok"`)
		} else {
			check(t, c.id, w, 401, badToken)
			if got := headerOf(w, "WWW-Authenticate", "Cache-Control"); got != "Bearer|no-store" {
				t.Errorf("%s：標頭是 %s", c.id, got)
			}
		}
		if used := f.lastUsed(c.id); (used == now) != (c.status == 200) {
			t.Errorf("%s：last_used_at 是 %d", c.id, used)
		}
	}
	for header, body := range map[string]string{"": noToken, "Basic x": noToken, "bearer ap_api_forever": noToken, "Bearer   ": noToken, "Bearer ap_api_nope": badToken, "Bearer forever": badToken} {
		r := newRequest("GET", "/api/v1/me", "", "")
		r.Header.Set("Authorization", header)
		check(t, header, f.serve(From(f.d).Guard(ok), r), 401, body)
	}
	// 每次通過都更新時間，與 Node 相同。
	f.advance(time.Millisecond)
	f.serve(From(f.d).Guard(ok), bearerRequest("GET", "/", "ap_api_forever", ""))
	if used := f.lastUsed("forever"); used != now+1 {
		t.Errorf("last_used_at 是 %d", used)
	}
}

func TestRequireRejectsRepeatedAuthorization(t *testing.T) {
	f := setup(t, testdb.New(t))
	testdb.User(t, f.d.Store, "u1")
	f.insertToken("t1", "u1", "one", "accounts:read", 0, 0)
	r := bearerRequest("GET", "/api/v1/me", "one", "")
	r.Header.Add("Authorization", "Bearer two")
	check(t, "重複的 Authorization", f.serve(From(f.d).Guard(ok), r), 401, noToken)
	if f.lastUsed("t1") != 0 {
		t.Error("不應採用第一個權杖")
	}
}

// 順序：來源額度 → 權杖 → 權限範圍 → 權杖額度。
func TestLimitsAndOrder(t *testing.T) {
	rule := func(n int) httpapi.Rule { return httpapi.Rule{Limit: n, Window: 5 * time.Minute} }
	f := setup(t, testdb.New(t), httpapi.APIRules{TokenRead: rule(2), TokenWrite: rule(1), IP: rule(11)})
	testdb.User(t, f.d.Store, "u1")
	f.insertToken("t1", "u1", "one", "accounts:read accounts:write", 0, 0)
	f.insertToken("t2", "u1", "two", "accounts:read", 0, 0)
	s := From(f.d)
	call := func(token string, scopes ...Scope) func() (int, string, string) {
		return func() (int, string, string) {
			w := f.serve(s.Guard(ok, scopes...), bearerRequest("GET", "/", token, ""))
			return w.Code, w.Body.String(), headerOf(w, "RateLimit-Limit", "RateLimit-Remaining", "Retry-After", "Cache-Control")
		}
	}
	missing := `{"error":"此 API Token 缺少必要權限範圍：transactions:read","code":"InsufficientScope"}`
	plain := "|||no-store"
	for i, c := range []struct {
		call         func() (int, string, string)
		status       int
		body, header string
	}{
		{call("one", AccountsRead, AccountsWrite), 200, `"ok"`, plain}, // 只要有寫入權限就用寫入額度
		{call("one", AccountsWrite), 429, tooMany, "1|0|300|no-store"},
		{call("one", AccountsRead), 200, `"ok"`, plain},
		{call("one"), 200, `"ok"`, plain}, // 沒有指定權限時用讀取額度
		{call("one", AccountsRead), 429, tooMany, "2|0|300|no-store"},
		{call("one", AccountsRead, TransactionsRead), 403, missing, plain}, // 權限在權杖額度之前
		{call("two", TransactionsRead), 403, missing, plain},               // 缺少權限不消耗權杖額度
		{call("two", TransactionsRead), 403, missing, plain},
		{call("two", AccountsRead), 200, `"ok"`, plain}, // 額度屬於權杖，不屬於使用者
		{call("two", AccountsRead), 200, `"ok"`, plain},
		{call("guess"), 401, badToken, plain},
		{call("guess"), 429, tooMany, "11|0|300|no-store"}, // 亂猜也消耗來源額度
		{call("one"), 429, tooMany, "11|0|300|no-store"},
	} {
		if status, body, header := c.call(); status != c.status || body != c.body || header != c.header {
			t.Errorf("第 %d 次得到 %d %s %s，應為 %d %s %s", i+1, status, body, header, c.status, c.body, c.header)
		}
	}
	f.advance(5 * time.Minute)
	if status, body, _ := call("one", AccountsWrite)(); status != 200 {
		t.Errorf("時間窗過後得到 %d %s", status, body)
	}
	if Limits(f.d) != s.limits || From(f.d) != s {
		t.Error("額度與 Service 整個程式只能有一份")
	}
}

func TestLedgerGuard(t *testing.T) {
	f := setup(t, testdb.New(t))
	s := f.d.Store
	for _, id := range []string{"owner", "u1", "read-data", "edit-data", "hidden-data"} {
		testdb.User(t, s, id)
	}
	f.insertToken("t1", "u1", "one", "accounts:read accounts:write", 0, 0)
	for _, c := range []struct{ id, role string }{{"read", "viewer"}, {"edit", "editor"}, {"hidden", ""}} {
		testdb.Exec(t, s, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at) VALUES ($1, $1, 'owner', $1 || '-data', 'Asia/Tokyo', 1, 1)`, c.id)
		if c.role != "" {
			testdb.Exec(t, s, "INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ($1, 'u1', $2)", c.id, c.role)
		}
	}
	tokens := From(f.d)
	reveal := func(_ *http.Request, token Token, scope ledger.Scope) (*httpapi.Response, error) {
		return JSON(200, token.UserID+" "+scope.OwnerID+" "+scope.Timezone)
	}
	fromBody := tokens.Guard(func(r *http.Request, token Token) (*httpapi.Response, error) {
		body, err := ReadBody(r)
		if err != nil {
			return nil, err
		}
		scope, err := tokens.Ledger(r, token, body, true)
		if err != nil {
			return nil, err
		}
		return reveal(r, token, scope)
	}, AccountsWrite)
	read, write := tokens.LedgerGuard(reveal, AccountsRead), tokens.LedgerGuard(reveal, AccountsWrite)
	const (
		readOnly = `{"error":"此帳本為唯讀，無法修改資料","code":"Forbidden"}`
		missing  = `{"error":"找不到帳本或沒有存取權","code":"NotFound"}`
		viewed   = `"u1 read-data Asia/Tokyo"`
		edited   = `"u1 edit-data Asia/Tokyo"`
	)
	for _, c := range []struct {
		name                string
		h                   httpapi.Handler
		header, query, body string
		status              int
		want                string
	}{
		{"個人帳本", read, "", "", "", 200, `"u1 u1 Asia/Taipei"`},
		{"唯讀成員讀取", read, "read", "", "", 200, viewed},
		{"唯讀成員寫入", write, "", "?ledgerId=read", "", 403, readOnly},
		{"可編輯成員寫入", write, "", "?ledgerId=edit", "", 200, edited},
		{"不是成員", read, "hidden", "", "", 404, missing},
		{"不存在", read, "nope", "", "", 404, missing},
		{"標頭優先於網址", write, "edit", "?ledgerId=read", "", 200, edited},
		{"標頭優先，不能用網址繞過唯讀", write, "read", "?ledgerId=edit", "", 403, readOnly},
		{"網址優先於本文", fromBody, "", "?ledgerId=edit", `{"ledgerId":"read"}`, 200, edited},
		{"本文指定唯讀帳本", fromBody, "", "", `{"ledgerId":" read "}`, 403, readOnly},
		{"沒有讀本文時忽略本文", write, "", "", `{"ledgerId":"read"}`, 200, `"u1 u1 Asia/Taipei"`},
		{"本文格式錯誤先回報", fromBody, "nope", "", `[]`, 400, `{"error":"JSON 格式無效","code":"ValidationError"}`},
	} {
		r := bearerRequest("POST", "/api/v1/accounts"+c.query, "one", c.body)
		r.Header.Set("X-Ledger-Id", c.header)
		w := f.serve(c.h, r)
		check(t, c.name, w, c.status, c.want)
		if w.Header().Get("Cache-Control") != "no-store" {
			t.Errorf("%s：沒有 no-store", c.name)
		}
	}
	// 失去成員資格後，下一個請求就不能再讀。
	testdb.Exec(t, s, "DELETE FROM ledger_members WHERE ledger_id = 'read'")
	r := bearerRequest("GET", "/?ledgerId=read", "one", "")
	check(t, "被移出帳本", f.serve(read, r), 404, missing)
	if err := errors.New("其他"); !errors.Is(LedgerError(err), err) || LedgerError(nil) != nil {
		t.Error("其他錯誤要原樣回傳")
	}
}

// 有人占住同一個權杖的資料列時，請求不能排隊等待。
func TestLastUsedDoesNotWait(t *testing.T) {
	s := testdb.NewSize(t, testdb.Workers+1)
	f := setup(t, s)
	testdb.User(t, s, "u1")
	f.insertToken("t1", "u1", "one", "", 0, 0)
	testdb.Warm(t, s, testdb.Workers+1)
	tx, err := s.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = tx.Rollback(context.WithoutCancel(t.Context())) }()
	if _, err := tx.Exec(t.Context(), "UPDATE api_tokens SET name = name WHERE id = 't1'"); err != nil {
		t.Fatal(err)
	}
	// 對照組：一般的 UPDATE 會一直等到對方結束。
	ctx, cancel := context.WithTimeout(t.Context(), 300*time.Millisecond)
	defer cancel()
	if _, err := s.Pool.Exec(ctx, "UPDATE api_tokens SET last_used_at = 1 WHERE id = 't1'"); err == nil {
		t.Fatal("對照組沒有等待，這個測試沒有意義")
	}
	h := httpapi.Serve(f.d.Log, From(f.d).Guard(ok))
	responses := testdb.Contend(t, s, h, func(int) *http.Request {
		ctx, cancel := context.WithTimeout(t.Context(), 10*time.Second)
		t.Cleanup(cancel)
		return bearerRequest("GET", "/", "one", "").WithContext(ctx)
	})
	if codes := testdb.Statuses(responses); codes[200] != testdb.Workers {
		t.Errorf("狀態碼 %v", codes)
	}
}

func TestOnRequest(t *testing.T) {
	f := setup(t, testdb.New(t))
	testdb.User(t, f.d.Store, "u1")
	f.insertToken("t1", "u1", "one", "", 0, 0)
	s := From(f.d)
	call := func(token string) {
		f.serve(s.Guard(ok), bearerRequest("GET", "/", token, ""))
		f.d.Tasks.Wait()
	}
	call("one") // 沒掛上時不做事
	var runs atomic.Int64
	s.OnRequest(func(context.Context) error { runs.Add(1); return errors.New("投遞失敗") })
	call("nope")
	if runs.Load() != 0 {
		t.Error("沒通過檢查的請求不應觸發")
	}
	for i, c := range []struct {
		wait time.Duration
		want int64
	}{{0, 1}, {0, 1}, {drainCooldown - time.Millisecond, 1}, {time.Millisecond, 2}} {
		f.advance(c.wait)
		if call("one"); runs.Load() != c.want {
			t.Errorf("第 %d 次後執行了 %d 次，應為 %d", i+1, runs.Load(), c.want)
		}
	}
}

// 啟動檢查還沒通過時回 503，不能當成權杖無效。
func TestNotReady(t *testing.T) {
	f := setup(t, testdb.New(t))
	f.d.Access.Ready = func() error { return store.ErrUnavailable }
	if w := f.serve(From(f.d).Guard(ok), bearerRequest("GET", "/", "x", "")); w.Code != 503 {
		t.Errorf("得到 %d %s", w.Code, w.Body)
	}
}

func TestMeFallbacks(t *testing.T) {
	f := setup(t, testdb.New(t))
	testdb.User(t, f.d.Store, "u1")
	testdb.Exec(t, f.d.Store, "UPDATE users SET display_name = '', timezone = ''")
	f.insertToken("t1", "u1", "one", "", 0, 0)
	check(t, "空白的名稱與時區", send(f.site(), bearerRequest("GET", "/api/v1/me", "one", "")), 200,
		`{"user":{"id":"u1","email":"u1@example.test","displayName":null,"timezone":"Asia/Taipei"},"token":{"id":"t1","name":"t1","scopes":[]}}`)
}
