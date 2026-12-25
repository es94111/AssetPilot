package apitoken

import (
	"fmt"
	"net/http"
	"net/http/httptest"
	"regexp"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const tokensPath = "/api/user/api-tokens"

// 對應 apiTokenWebhook.test.ts「createApiToken 僅以雜湊儲存」與「撤銷後立即失效」。
func TestTokenLifecycle(t *testing.T) {
	f := setup(t, testdb.New(t))
	s := f.d.Store
	testdb.User(t, s, "u1")
	testdb.User(t, s, "u2")
	h := f.site()
	check(t, "沒有權杖", send(h, newRequest("GET", tokensPath, "u1", "")), 200, `{"tokens":[]}`)
	check(t, "未登入", send(h, newRequest("GET", tokensPath, "", "")), 401, `{"error":"請先登入"}`)

	w := send(h, newRequest("POST", tokensPath, "u1", `{"name":" 我的腳本 ","scopes":["transactions:read","accounts:write","transactions:read"]}`))
	c := decode[created](t, w)
	if !regexp.MustCompile(`^ap_api_[A-Za-z0-9_-]{43}$`).MatchString(c.Secret) {
		t.Fatalf("權杖格式錯誤（%d 字）", len(c.Secret))
	}
	check(t, "建立", w, 201, fmt.Sprintf(`{"token":{"id":%q,"name":"我的腳本","status":"active","scopes":["transactions:read","accounts:write"],"prefix":%q,`+
		`"createdAt":"2026-12-23T06:00:00.000Z","lastUsedAt":null,"expiresAt":"2027-03-23T06:00:00.000Z"},"secret":%q}`, c.Token.ID, c.Secret[:14], c.Secret))
	if w.Header().Get("Cache-Control") != "" {
		t.Error("站內 API 不加 Cache-Control，與 Node 相同")
	}
	if got := testdb.One[string](t, s, "SELECT token_hash || '|' || token_prefix || '|' || scopes || '|' || last_used_at || '|' || revoked_at FROM api_tokens"); got !=
		hashToken(c.Secret)+"|"+c.Secret[:14]+"|transactions:read accounts:write|0|0" {
		t.Errorf("資料庫內容是 %s", got)
	}

	f.advance(time.Second)
	me := send(h, bearerRequest("GET", "/api/v1/me", c.Secret, ""))
	check(t, "me", me, 200, fmt.Sprintf(`{"user":{"id":"u1","email":"u1@example.test","displayName":"u1","timezone":"Asia/Taipei"},`+
		`"token":{"id":%q,"name":"我的腳本","scopes":["transactions:read","accounts:write"]}}`, c.Token.ID))
	if me.Header().Get("Cache-Control") != "no-store" || me.Header().Get("RateLimit-Limit") != "" {
		t.Errorf("me 的標頭是 %v，成功時不帶額度標頭", me.Header())
	}
	list := decode[struct{ Tokens []summary }](t, send(h, newRequest("GET", tokensPath, "u1", ""))).Tokens
	if len(list) != 1 || list[0].LastUsedAt == nil || *list[0].LastUsedAt != "2026-12-23T06:00:01.000Z" {
		t.Errorf("清單是 %+v", list)
	}

	// 舊版資料可能用 NULL 表示尚未撤銷。
	testdb.Exec(t, s, "UPDATE api_tokens SET revoked_at=NULL WHERE id=$1", c.Token.ID)
	check(t, "別人的權杖", send(h, newRequest("DELETE", tokensPath+"/"+c.Token.ID, "u2", "")), 404, `{"error":"找不到此 API Token"}`)
	check(t, "撤銷", send(h, newRequest("DELETE", tokensPath+"/"+c.Token.ID, "u1", "")), 200, fmt.Sprintf(`{"success":true,"token":{"id":%q,"name":"我的腳本","status":"revoked",`+
		`"scopes":["transactions:read","accounts:write"],"prefix":%q,"createdAt":"2026-12-23T06:00:00.000Z","lastUsedAt":"2026-12-23T06:00:01.000Z","expiresAt":"2027-03-23T06:00:00.000Z"}}`, c.Token.ID, c.Secret[:14]))
	check(t, "重複撤銷", send(h, newRequest("DELETE", tokensPath+"/"+c.Token.ID, "u1", "")), 404, `{"error":"找不到此 API Token"}`)
	if w := send(h, bearerRequest("GET", "/api/v1/me", c.Secret, "")); w.Code != 401 {
		t.Errorf("撤銷後得到 %d", w.Code)
	}

	metadata := fmt.Sprintf(`{"api_token_id":%q,"api_token_name":"我的腳本","api_token_scopes":"transactions:read accounts:write"}`, c.Token.ID)
	for _, action := range []string{"api_token_create", "api_token_revoke"} {
		if got := testdb.One[string](t, s, "SELECT user_id || '|' || role || '|' || result || '|' || metadata FROM data_operation_audit_log WHERE action = $1", action); got != "u1|user|success|"+metadata {
			t.Errorf("%s 的稽核是 %s", action, got)
		}
	}
	// 權杖原文只出現在建立的回應，資料庫和伺服器紀錄都不能有。
	if strings.Contains(f.logs.String(), c.Secret) {
		t.Error("伺服器紀錄含有權杖原文")
	}
	for _, table := range []string{"api_tokens", "data_operation_audit_log"} {
		if testdb.One[int](t, s, "SELECT count(*) FROM "+table+" x WHERE x::text LIKE '%' || $1 || '%'", c.Secret) > 0 {
			t.Errorf("%s 含有權杖原文", table)
		}
	}
}

func TestCreateValidation(t *testing.T) {
	f := setup(t, testdb.New(t))
	testdb.User(t, f.d.Store, "u1")
	h := f.site()
	long := strings.Repeat("🌕", 50)
	badName := `{"error":"名稱必須為 1~100 字元","code":"ValidationError"}`
	for _, c := range []struct{ body, want string }{
		{``, badName}, {`null`, badName}, {`[]`, badName}, {`{"name":0,"scopes":["bad"]}`, badName}, {`{"name":"` + long + `a","scopes":["accounts:read"]}`, badName},
		// 到期時間最先檢查，這兩個錯誤沒有 code。
		{`{"expiresAt":"abc"}`, `{"error":"到期時間格式無效"}`}, {`{"expiresAt":"2026-12-23T06:00:00Z"}`, `{"error":"到期時間必須為未來時間"}`}, {`{"expiresAt":true}`, `{"error":"到期時間必須為未來時間"}`},
		{`{"name":"a","scopes":[]}`, `{"error":"至少需要一個權限範圍（scope）","code":"ValidationError"}`},
		{`{"name":"a"}`, `{"error":"至少需要一個權限範圍（scope）","code":"ValidationError"}`},
		{`{"name":"a","scopes":["accounts:read","nope"]}`, `{"error":"不支援的權限範圍：nope","code":"InvalidScope"}`},
	} {
		check(t, c.body, send(h, newRequest("POST", tokensPath, "u1", c.body)), 400, c.want)
	}
	if n := testdb.One[int](t, f.d.Store, "SELECT count(*) FROM api_tokens"); n != 0 {
		t.Errorf("輸入錯誤時寫入了 %d 筆", n)
	}
	if got := f.issue("u1", `{"name":"`+long+`","scopes":"accounts:read, transactions:read","expiresAt":"2027-01-01T08:00:00+08:00"}`).Token; got.Name != long || len(got.Scopes) != 2 || *got.ExpiresAt != "2027-01-01T00:00:00.000Z" {
		t.Errorf("得到 %+v", got)
	}
	if got := f.issue("u1", `{"name":{},"scopes":"accounts:read","expiresAt":0}`).Token; got.Name != "[object Object]" || len(got.Scopes) != 1 || *got.ExpiresAt != "2027-03-23T06:00:00.000Z" {
		t.Errorf("得到 %+v", got)
	}
}

// 對應「已撤銷的 Token 不佔用啟用上限」與「超過啟用上限時拋出 TokenLimitReached」。
func TestActiveLimit(t *testing.T) {
	f := setup(t, testdb.New(t))
	s, now := f.d.Store, start.UnixMilli()
	testdb.User(t, s, "u1")
	testdb.User(t, s, "u2")
	for i := range maxActive - 1 {
		f.insertToken(fmt.Sprint("t", i), "u1", fmt.Sprint("x", i), "", 0, 0)
	}
	f.insertToken("revoked", "u1", "r", "", 0, 1)
	f.insertToken("expired", "u1", "e", "", now, 0) // 剛好到期就不佔名額
	f.insertToken("other", "u2", "o", "", 0, 0)
	body := `{"name":"a","scopes":["accounts:read"]}`
	last := f.issue("u1", body)
	full := `{"error":"啟用中的 API Token 已達上限（20 組），請先撤銷既有 Token 再新增","code":"TokenLimitReached"}`
	h := f.site()
	check(t, "第 21 組", send(h, newRequest("POST", tokensPath, "u1", body)), 400, full)
	if w := send(h, newRequest("POST", tokensPath, "u1", `{"name":"a","scopes":["nope"]}`)); !strings.Contains(w.Body.String(), "InvalidScope") {
		t.Errorf("名額已滿時仍先回報輸入錯誤，得到 %s", w.Body)
	}
	if w := send(h, newRequest("DELETE", tokensPath+"/"+last.Token.ID, "u1", "")); w.Code != 200 {
		t.Fatal(w.Code)
	}
	f.issue("u1", body)
}

func TestListOrderAndStatus(t *testing.T) {
	f := setup(t, testdb.New(t))
	testdb.User(t, f.d.Store, "u1")
	now := start.UnixMilli()
	for i, c := range []struct{ expires, revoked any }{{0, 0}, {now, 0}, {now - 1, 0}, {now - 1, 5}, {nil, nil}} {
		id := fmt.Sprint("t", i)
		f.insertToken(id, "u1", id, "accounts:read  legacy:scope", c.expires, c.revoked)
		testdb.Exec(t, f.d.Store, "UPDATE api_tokens SET created_at = $2, last_used_at = NULL WHERE id = $1", id, i+1)
	}
	var got []string
	for _, x := range decode[struct{ Tokens []summary }](t, send(f.site(), newRequest("GET", tokensPath, "u1", ""))).Tokens {
		got = append(got, fmt.Sprintf("%s %s %q %v %v", x.ID, x.Status, x.Scopes, x.LastUsedAt == nil, x.ExpiresAt == nil))
	}
	want := []string{`t4 active ["accounts:read" "legacy:scope"] true true`, `t3 revoked ["accounts:read" "legacy:scope"] true false`, `t2 expired ["accounts:read" "legacy:scope"] true false`,
		`t1 active ["accounts:read" "legacy:scope"] true false`, `t0 active ["accounts:read" "legacy:scope"] true true`}
	if !slices.Equal(got, want) {
		t.Errorf("得到 %q", got)
	}
}

// 已有 15 組，20 個請求同時建立，最後只能有 20 組。
func TestConcurrentCreate(t *testing.T) {
	testdb.LockCases(t, []string{"api_tokens"}, func(t *testing.T, s *store.Store, locked bool) {
		f := setup(t, s)
		testdb.User(t, s, "u1")
		for i := range 15 {
			f.insertToken(fmt.Sprint("t", i), "u1", fmt.Sprint("x", i), "", 0, 0)
		}
		responses := testdb.Contend(t, s, f.site(), func(int) *http.Request {
			return newRequest("POST", tokensPath, "u1", `{"name":"a","scopes":["accounts:read"]}`)
		})
		total, codes := testdb.One[int](t, s, "SELECT count(*) FROM api_tokens"), testdb.Statuses(responses)
		if locked && (total != maxActive || codes[201] != 5 || codes[400] != 15) {
			t.Errorf("上鎖後有 %d 組，狀態碼 %v", total, codes)
		}
		if !locked && total <= maxActive {
			t.Errorf("對照組只有 %d 組，沒有重現超過上限", total)
		}
	})
}

// 撤銷用一句 UPDATE 完成，不需要諮詢鎖。20 個請求只有一個成功，也只留一筆稽核。
func TestConcurrentRevoke(t *testing.T) {
	s := testdb.NewSize(t, testdb.Workers)
	f := setup(t, s)
	testdb.User(t, s, "u1")
	f.insertToken("t1", "u1", "x", "", 0, 0)
	testdb.SlowWrites(t, s, "api_tokens")
	testdb.Warm(t, s, testdb.Workers)
	codes := testdb.Statuses(testdb.Contend(t, s, f.site(), func(int) *http.Request { return newRequest("DELETE", tokensPath+"/t1", "u1", "") }))
	if n := testdb.One[int](t, s, "SELECT count(*) FROM data_operation_audit_log"); codes[200] != 1 || codes[404] != 19 || n != 1 {
		t.Errorf("狀態碼 %v，稽核 %d 筆", codes, n)
	}
}

func headerOf(w *httptest.ResponseRecorder, names ...string) string {
	var out []string
	for _, name := range names {
		out = append(out, w.Header().Get(name))
	}
	return strings.Join(out, "|")
}
