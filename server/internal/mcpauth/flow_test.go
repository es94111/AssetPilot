package mcpauth

import (
	"fmt"
	"net/http"
	"net/url"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func expect(t *testing.T, what string, code int, body object, wantCode int, wantError string) {
	t.Helper()
	if code != wantCode || body["error"] != any(wantError) {
		t.Errorf("%s得到 %d %v，應為 %d %s", what, code, body, wantCode, wantError)
	}
}

// 對應 tests/lib/mcpOAuth.test.ts 的「authorization code 單次兌換、access audience、refresh rotation/replay 與 revoke」。
func TestAuthorizationLifecycle(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	s := newSite(t, db)
	newUsers(t, db, "u1", "u2")
	client := s.newClient(t, nil)
	id := client["client_id"]
	code := s.newCode(t, "u1", id)
	post := func(path string, form url.Values) (int, object) {
		status, body, w := s.send(t, newRequest("POST", path, "", form))
		if w.Header().Get("Cache-Control") != "no-store" || w.Header().Get("Access-Control-Allow-Origin") != "*" {
			t.Errorf("%s 少了標頭：%v", path, w.Header())
		}
		return status, body
	}
	token := func(form url.Values) (int, object) { return post("/api/oauth/token", form) }

	// 檢查不通過時授權碼不會被消耗。
	for name, change := range map[string][3]string{
		"PKCE 不符":     {"code_verifier", strings.Repeat("a", 43), "code_verifier does not match the PKCE challenge"},
		"PKCE 格式錯誤":   {"code_verifier", "short", "code_verifier is invalid"},
		"返回網址不同":      {"redirect_uri", callback + "/", errBadCode.Error()},
		"返回網址大小寫不同":   {"redirect_uri", "https://CLIENT.example/callback", errBadCode.Error()},
		"別的 AI 工具拿來用": {"client_id", s.newClient(t, nil)["client_id"].(string), errBadCode.Error()},
	} {
		form := codeGrantForm(id, code)
		form.Set(change[0], change[1])
		status, body := token(form)
		expect(t, name, status, body, 400, "invalid_grant")
		if body["error_description"] != change[2] {
			t.Errorf("%s的說明是 %v", name, body["error_description"])
		}
	}
	status, first := token(codeGrantForm(id, code))
	if status != 200 || first["token_type"] != "Bearer" || first["expires_in"] != 3600.0 || first["scope"] != "mcp:read" {
		t.Fatalf("兌換得到 %d %v", status, first)
	}
	if got := s.works(t, first["access_token"]); got == nil || got.UserID != "u1" || !strings.HasPrefix(got.ID, "oauth:") || got.AllowCreate {
		t.Errorf("權杖驗證得到 %+v", got)
	}
	if got, err := s.VerifyOAuthAccessToken(t.Context(), first["access_token"].(string), "https://other.example/api/mcp"); got != nil || err != nil {
		t.Errorf("發給別站的權杖得到 %+v %v", got, err)
	}
	if got := s.works(t, first["refresh_token"]); got != nil {
		t.Error("更新權杖不能當成存取權杖")
	}
	status, body := token(codeGrantForm(id, code))
	expect(t, "授權碼重複使用", status, body, 400, "invalid_grant")

	status, second := token(refreshForm(id, first["refresh_token"]))
	if status != 200 || s.works(t, second["access_token"]) == nil {
		t.Fatalf("換發得到 %d %v", status, second)
	}
	status, body = token(refreshForm(id, first["refresh_token"]))
	expect(t, "更新權杖重複使用", status, body, 400, "invalid_grant")
	if body["error_description"] != errReused.Error() {
		t.Errorf("說明是 %v", body["error_description"])
	}
	for _, tokens := range []object{first, second} {
		if s.works(t, tokens["access_token"]) != nil {
			t.Error("重複使用更新權杖後，整組應該都失效")
		}
	}
	status, body = token(refreshForm(id, second["refresh_token"]))
	expect(t, "整組撤銷後換發", status, body, 400, "invalid_grant")

	// 撤銷只影響自己那一組，也只有原本的 AI 工具能撤銷。
	mine, other := s.newTokens(t, "u1", id), s.newTokens(t, "u2", id)
	stranger := s.newClient(t, nil)["client_id"].(string)
	for _, c := range []struct {
		client, token string
		alive         bool
	}{{stranger, mine["access_token"].(string), true}, {id.(string), "看不懂", true}, {id.(string), mine["refresh_token"].(string), false}, {id.(string), mine["refresh_token"].(string), false}} {
		if status, _ := post("/api/oauth/revoke", url.Values{"client_id": {c.client}, "token": {c.token}}); status != 200 {
			t.Errorf("撤銷得到 %d", status)
		}
		if got := s.works(t, mine["access_token"]) != nil; got != c.alive {
			t.Errorf("撤銷後權杖有效：%v，應為 %v", got, c.alive)
		}
	}
	if s.works(t, other["access_token"]) == nil {
		t.Error("撤銷影響到別人的權杖")
	}
	testdb.Exec(t, db, "UPDATE users SET is_active = 0 WHERE id = 'u2'")
	if s.works(t, other["access_token"]) != nil {
		t.Error("停用帳號後權杖仍有效")
	}
	status, body = token(refreshForm(id, other["refresh_token"]))
	expect(t, "停用帳號後換發", status, body, 400, "invalid_grant")

	// 效期：存取權杖 1 小時、授權碼 5 分鐘、更新權杖 30 天。
	live, late := s.newTokens(t, "u1", id), s.newCode(t, "u1", id)
	s.forward(accessTTL - 5*time.Second)
	if s.works(t, live["access_token"]) == nil {
		t.Error("一小時內應有效")
	}
	status, body = token(codeGrantForm(id, late))
	expect(t, "過期的授權碼", status, body, 400, "invalid_grant")
	s.forward(5 * time.Second)
	if s.works(t, live["access_token"]) != nil {
		t.Error("滿一小時應失效")
	}
	if status, live = token(refreshForm(id, live["refresh_token"])); status != 200 {
		t.Fatalf("換發得到 %d", status)
	}
	s.forward(refreshTTL)
	status, body = token(refreshForm(id, live["refresh_token"]))
	expect(t, "過期的更新權杖", status, body, 400, "invalid_grant")
	s.checkSecrets(t)
}

// checkSecrets 確認資料庫和紀錄都沒有憑證原文。
func (s *site) checkSecrets(t *testing.T) {
	t.Helper()
	for _, table := range []string{"mcp_oauth_tokens", "mcp_oauth_authorization_codes", "mcp_oauth_clients", "mcp_credentials"} {
		if n := testdb.One[int](t, s.db, "SELECT count(*) FROM "+table+" x WHERE to_jsonb(x)::text LIKE '%ap_mcp_%'"); n != 0 {
			t.Errorf("%s 有 %d 列存了憑證原文", table, n)
		}
	}
	if strings.Contains(s.log.String(), "ap_mcp_") {
		t.Error("紀錄裡有憑證原文")
	}
}

// INT-05：返回網址不符時絕不轉址，其他錯誤才送回 AI 工具。
func TestAuthorizeNeverRedirectsToUnknown(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	s := newSite(t, db)
	newUsers(t, db, "u1")
	id := s.newClient(t, object{"redirect_uris": []string{callback + "?x=1&code=old", "http://127.0.0.1:1000/cb"}})["client_id"]
	send := func(user string, change map[string]string) (int, object, *url.URL) {
		form := consent(id)
		form.Set("redirect_uri", callback+"?x=1&code=old")
		for k, v := range change {
			form.Set(k, v)
		}
		status, body, w := s.send(t, newRequest("POST", "/api/oauth/authorize", user, form))
		if w.Header().Get("Location") != "" || user != "" && w.Header().Get("Cache-Control") != "no-store" {
			t.Errorf("標頭不正確：%v", w.Header())
		}
		if body != nil {
			if strings.Contains(w.Body.String(), "http") {
				t.Errorf("錯誤回應帶有網址：%s", w.Body)
			}
			return status, body, nil
		}
		return status, nil, returned(t, w)
	}
	if status, _, _ := send("", nil); status != 401 {
		t.Errorf("沒有登入得到 %d", status)
	}
	for _, change := range []map[string]string{
		{"redirect_uri": callback}, {"redirect_uri": ""}, {"redirect_uri": "https://evil.example/callback?x=1&code=old"}, {"redirect_uri": callback + "?x=1&code=old#"},
		{"redirect_uri": "javascript:alert(1)"}, {"redirect_uri": "http://localhost:1000/cb"}, {"redirect_uri": "http://127.0.0.1:1000/cb2"},
		{"client_id": "missing"}, {"client_id": ""}, {"redirect_uri": "https://evil.example/", "decision": "deny"},
	} {
		status, body, target := send("u1", change)
		if status != 400 || body["error"] != "invalid_client" || target != nil {
			t.Errorf("%v 得到 %d %v %v", change, status, body, target)
		}
	}
	for want, change := range map[string]map[string]string{
		"access_denied": {"decision": "deny"}, "unsupported_response_type": {"response_type": "token"}, "invalid_scope": {"scope": "mcp:write"},
		"invalid_request": {"code_challenge_method": "plain"},
	} {
		_, _, target := send("u1", change)
		if q := target.Query(); q.Get("error") != want || q.Get("error_description") == "" || q.Get("state") != "狀態 + 1" || q.Get("iss") != appURL || q.Get("x") != "1" || target.Host != "client.example" {
			t.Errorf("%v 導回 %s", change, target)
		}
	}
	_, _, target := send("u1", nil)
	if q := target.Query(); len(q["code"]) != 1 || !isOpaque(q.Get("code"), codePrefix) || q.Get("error") != "" || q.Get("state") != "狀態 + 1" {
		t.Errorf("同意後導回 %s", target)
	}
	if _, _, target = send("u1", map[string]string{"redirect_uri": "http://127.0.0.1:5555/cb"}); target.Port() != "5555" {
		t.Errorf("本機工具可以換連接埠，得到 %s", target)
	}

	// 瀏覽器也可能用 multipart 送出，其他格式在 Node 是 500。
	r := newRequest("POST", "/api/oauth/authorize", "u1", "--b\r\nContent-Disposition: form-data; name=\"client_id\"\r\n\r\n"+id.(string)+"\r\n--b\r\nContent-Disposition: form-data; name=\"redirect_uri\"\r\n\r\nhttps://evil.example\r\n--b--\r\n")
	r.Header.Set("Content-Type", "multipart/form-data; boundary=b")
	status, body, _ := s.send(t, r)
	expect(t, "multipart ", status, body, 400, "invalid_client")
	if status, _, _ = s.send(t, newRequest("POST", "/api/oauth/authorize", "u1", object{})); status != 500 {
		t.Errorf("JSON 得到 %d", status)
	}
	s.checkSecrets(t)
}

func TestCredentialManagement(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	s := newSite(t, db)
	newUsers(t, db, "u1", "u2")
	const path = "/api/user/mcp-credentials"
	for _, c := range []struct {
		body any
		want string
	}{
		{"{", "名稱必須為 1~100 字元"}, {object{"name": " \u3000"}, "名稱必須為 1~100 字元"}, {object{"name": strings.Repeat("🌕", 51)}, "名稱必須為 1~100 字元"},
		{object{"name": "a", "expiresAt": "abc"}, "到期時間格式無效"}, {object{"name": "a", "expiresAt": "2026-12-23T06:07:18Z"}, "到期時間必須為未來時間"},
		{object{"name": "a", "expiresAt": 5}, "到期時間必須為未來時間"},
	} {
		if status, body, _ := s.send(t, newRequest("POST", path, "u1", c.body)); status != 400 || body["error"] != c.want {
			t.Errorf("%v 得到 %d %v", c.body, status, body)
		}
	}
	expiry := start.Add(time.Hour).Format("2006-01-02T15:04:05.000Z")
	status, body, _ := s.send(t, newRequest("POST", path, "u1", object{"name": " 我的工具 ", "expiresAt": expiry}))
	credential, _ := body["credential"].(object)
	if status != 201 || credential["name"] != "我的工具" || credential["expiresAt"] != expiry || credential["lastUsedAt"] != nil || credential["status"] != "active" ||
		credential["allowCreate"] != false || credential["allowUpdateNote"] != false {
		t.Fatalf("建立得到 %d %v", status, body)
	}
	token, item := body["token"].(string), path+"/"+credential["id"].(string)
	verify := func() *Credential {
		c, err := s.VerifyToken(t.Context(), token)
		if err != nil {
			t.Fatal(err)
		}
		return c
	}
	if got := verify(); got == nil || got.UserID != "u1" || got.AllowCreate || got.AllowUpdateNote {
		t.Errorf("驗證得到 %+v", got)
	}
	_, body, _ = s.send(t, newRequest("GET", path, "u1", nil))
	if list := body["credentials"].([]any); len(list) != 1 || list[0].(object)["lastUsedAt"] == nil {
		t.Errorf("使用後的清單 %v", list)
	}
	if _, body, _ = s.send(t, newRequest("GET", path, "u2", nil)); len(body["credentials"].([]any)) != 0 {
		t.Errorf("看到別人的憑證 %v", body)
	}
	for _, c := range []struct {
		body any
		want string
	}{
		{object{}, "必須提供 allowCreate 或 allowUpdateNote 其中之一"}, {object{"allowCreate": 1}, "allowCreate 必須為布林值"},
		{object{"allowCreate": true, "allowUpdateNote": nil}, "allowUpdateNote 必須為布林值"},
	} {
		if status, body, _ := s.send(t, newRequest("PATCH", item, "u1", c.body)); status != 400 || body["error"] != c.want {
			t.Errorf("%v 得到 %d %v", c.body, status, body)
		}
	}
	// 舊憑證也必須能調整權限與撤銷。
	testdb.Exec(t, db, "UPDATE mcp_credentials SET revoked_at=NULL WHERE id=$1", credential["id"])
	// 兩個權限互相獨立，沒送的維持原狀。
	for _, c := range []struct {
		body         object
		create, note bool
	}{{object{"allowUpdateNote": true}, false, true}, {object{"allowCreate": true}, true, true}, {object{"allowUpdateNote": false}, true, false}, {object{"allowCreate": false, "allowUpdateNote": true}, false, true}} {
		status, body, _ := s.send(t, newRequest("PATCH", item, "u1", c.body))
		got, _ := body["credential"].(object)
		if status != 200 || got["allowCreate"] != c.create || got["allowUpdateNote"] != c.note {
			t.Errorf("%v 得到 %d %v", c.body, status, body)
		}
		if v := verify(); v.AllowCreate != c.create || v.AllowUpdateNote != c.note {
			t.Errorf("驗證結果沒有反映權限 %+v", v)
		}
	}
	testdb.Exec(t, db, "UPDATE users SET is_active = 0 WHERE id = 'u1'")
	if verify() != nil {
		t.Error("停用帳號後憑證仍有效")
	}
	testdb.Exec(t, db, "UPDATE users SET is_active = 1 WHERE id = 'u1'")
	for _, c := range []struct {
		method, user string
		want         int
	}{{"DELETE", "u2", 404}, {"PATCH", "u2", 404}, {"DELETE", "", 401}, {"DELETE", "u1", 200}, {"DELETE", "u1", 404}, {"PATCH", "u1", 404}} {
		if status, body, _ := s.send(t, newRequest(c.method, item, c.user, object{"allowCreate": true})); status != c.want || status == 404 && body["error"] != "找不到此憑證" {
			t.Errorf("%s %s 得到 %d %v", c.user, c.method, status, body)
		}
	}
	if verify() != nil {
		t.Error("撤銷後憑證仍有效")
	}
	if got, err := s.VerifyToken(t.Context(), "ap_mcp_not-a-real-token"); got != nil || err != nil {
		t.Errorf("不存在的憑證得到 %+v %v", got, err)
	}
	s.checkSecrets(t)
}

// 對應 tests/lib/mcpOAuth.test.ts 的兩個 mcp_oauth_connections 測試。
func TestConnections(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	s := newSite(t, db)
	newUsers(t, db, "u1", "u2")
	id := s.newClient(t, nil)["client_id"]
	const path = "/api/user/mcp-oauth-connections"
	list := func() []any {
		_, body, _ := s.send(t, newRequest("GET", path, "u1", nil))
		return body["connections"].([]any)
	}
	patch := func(user, clientID string, body object) (int, object) {
		status, out, _ := s.send(t, newRequest("PATCH", path+"/"+url.PathEscape(clientID), user, body))
		connection, _ := out["connection"].(object)
		return status, connection
	}
	allowed := func(tokens object) [2]bool {
		c := s.works(t, tokens["access_token"])
		return [2]bool{c.AllowCreate, c.AllowUpdateNote}
	}
	first := s.newTokens(t, "u1", id)
	if got := list(); len(got) != 1 || got[0].(object)["clientName"] != "測試工具" || got[0].(object)["allowCreate"] != false || allowed(first) != [2]bool{} {
		t.Errorf("第一次連線 %v", got)
	}
	if status, _ := patch("u2", id.(string), object{"allowCreate": true}); status != 404 {
		t.Errorf("修改別人的連線得到 %d", status)
	}
	if status, got := patch("u1", id.(string), object{"allowCreate": true, "allowUpdateNote": true}); status != 200 || got["allowCreate"] != true || got["allowUpdateNote"] != true || allowed(first) != [2]bool{true, true} {
		t.Errorf("開啟權限得到 %d %v", status, got)
	}
	second := s.newTokens(t, "u1", id) // 授權仍有效，重新連線不重設權限
	if allowed(second) != [2]bool{true, true} {
		t.Error("授權仍有效時重新連線，權限不應重設")
	}
	for _, tokens := range []object{first, second} {
		s.send(t, newRequest("POST", "/api/oauth/revoke", "", url.Values{"client_id": {id.(string)}, "token": {tokens["access_token"].(string)}}))
	}
	if got := list(); len(got) != 0 {
		t.Errorf("全部撤銷後仍列出 %v", got)
	}
	if status, got := patch("u1", id.(string), object{"allowCreate": true}); status != 200 || got["allowCreate"] != true {
		t.Errorf("授權失效的連線仍可修改，得到 %d %v", status, got)
	}
	if third := s.newTokens(t, "u1", id); allowed(third) != [2]bool{} {
		t.Error("撤銷後重新連線，權限要重設")
	}

	// ChatGPT 這類工具的 client_id 是網址，放在路徑裡時斜線會編碼。
	const metadataID = "https://chatgpt.com/oauth/example/client.json"
	testdb.Exec(t, db, "INSERT INTO mcp_oauth_connections (user_id, client_id, client_name, allow_create, allow_update_note, first_connected_at, last_used_at) VALUES ('u1', $1, 'ChatGPT', 0, 0, 1, 2)", metadataID)
	if status, got := patch("u1", metadataID, object{"allowUpdateNote": true}); status != 200 || got["clientId"] != metadataID || got["firstConnectedAt"] != "1970-01-01T00:00:00.001Z" {
		t.Errorf("網址形式的 client_id 得到 %d %v", status, got)
	}
}

// 使用者在設定頁中斷一個 AI 工具：立刻不能再讀，也不能換發，只影響自己的這一個。
func TestDisconnect(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	s := newSite(t, db)
	newUsers(t, db, "u1", "u2")
	id, other := s.newClient(t, nil)["client_id"], s.newClient(t, nil)["client_id"]
	const path = "/api/user/mcp-oauth-connections"
	remove := func(user, clientID string) int {
		status, body, _ := s.send(t, newRequest("DELETE", path+"/"+url.PathEscape(clientID), user, nil))
		if ok := status == 200 && body["ok"] == true; !ok && status != 404 {
			t.Errorf("中斷得到 %d %v", status, body)
		}
		return status
	}
	works := func(tokens object) bool { return s.works(t, tokens["access_token"]) != nil }
	first, second, mine, theirs := s.newTokens(t, "u1", id), s.newTokens(t, "u1", id), s.newTokens(t, "u1", other), s.newTokens(t, "u2", id)
	pending := s.newCode(t, "u1", id)
	if s.send(t, newRequest("PATCH", path+"/"+id.(string), "u1", object{"allowCreate": true})); !works(first) || !works(second) {
		t.Fatal("中斷以前應該能用")
	}
	if remove("u2", other.(string)) != 404 || remove("u1", "沒有這個工具") != 404 || remove("u1", id.(string)) != 200 {
		t.Error("只能中斷自己連過的工具")
	}
	if works(first) || works(second) || !works(mine) || !works(theirs) {
		t.Errorf("中斷後：%v %v，自己的另一個工具 %v，別人的 %v", works(first), works(second), works(mine), works(theirs))
	}
	if status, _, _ := s.send(t, newRequest("POST", "/api/oauth/token", "", refreshForm(id, second["refresh_token"]))); status != 400 {
		t.Errorf("中斷後用更新權杖換發得到 %d", status)
	}
	status, body, _ := s.send(t, newRequest("POST", "/api/oauth/token", "", codeGrantForm(id, pending)))
	expect(t, "中斷後兌換舊授權碼", status, body, 400, "invalid_grant")
	if n := testdb.One[int](t, db, "SELECT count(*) FROM mcp_oauth_connections WHERE user_id = 'u1'"); n != 1 || remove("u1", id.(string)) != 404 {
		t.Errorf("連線紀錄還有 %d 筆", n)
	}
	// 重新授權就能再用，寫入權限回到關閉。
	if c := s.works(t, s.newTokens(t, "u1", id)["access_token"]); c.AllowCreate {
		t.Error("重新連線後不該還有寫入權限")
	}
}

func TestClientAuthenticationFailsClosed(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	s := newSite(t, db)
	newUsers(t, db, "u1")
	client := s.newClient(t, object{"token_endpoint_auth_method": "client_secret_post"})
	id := client["client_id"].(string)
	secret := client["client_secret"].(string)
	form := codeGrantForm(id, s.newCode(t, "u1", id))
	method := func(name string) {
		testdb.Exec(t, db, "UPDATE mcp_oauth_clients SET token_endpoint_auth_method = $1 WHERE client_id = $2", name, id)
	}
	method("unknown")
	status, body, _ := s.send(t, newRequest("POST", "/api/oauth/token", "", form))
	expect(t, "未支援的驗證方式不可當成 none", status, body, 401, "invalid_client")

	method(authPrivateKey)
	form.Set("client_secret", secret)
	status, body, _ = s.send(t, newRequest("POST", "/api/oauth/token", "", form))
	expect(t, "簽章驗證不可接受殘留的共用密鑰", status, body, 401, "invalid_client")

	method("client_secret_post")
	form.Del("client_secret")
	r := newRequest("POST", "/api/oauth/token", "", form)
	r.SetBasicAuth(id, secret)
	r.Header.Add("Authorization", "Basic other")
	status, body, _ = s.send(t, r)
	expect(t, "重複的 Authorization", status, body, 401, "invalid_client")
	r = newRequest("POST", "/api/oauth/token", "", form)
	r.SetBasicAuth(id, secret)
	if status, _, _ := s.send(t, r); status != 200 {
		t.Errorf("只送一個有效的 Basic 憑證應可兌換原授權碼，得到 %d", status)
	}
}

func TestOAuthContentType(t *testing.T) {
	for _, kind := range []string{"application/json", "application/x-www-form-urlencoded"} {
		for _, invalid := range []string{kind + "-extra", "text/plain; note=\"" + kind + "\""} {
			r := newRequest("POST", "/", "", nil)
			r.Header.Set("Content-Type", invalid)
			if hasContentType(r, kind) {
				t.Errorf("%q 不應視為 %s", invalid, kind)
			}
		}
		r := newRequest("POST", "/", "", nil)
		r.Header.Set("Content-Type", strings.ToUpper(kind)+"; charset=UTF-8")
		if !hasContentType(r, kind) {
			t.Errorf("%s 應接受大小寫差異及 charset", kind)
		}
		r.Header.Add("Content-Type", "text/plain")
		if hasContentType(r, kind) {
			t.Error("不應接受多個 Content-Type")
		}
	}
}

// 註冊時清理過期資料，保留還在使用的用戶端，並且遵守總數上限。
func TestRegistrationPrunesAndCaps(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	s := newSite(t, db)
	newUsers(t, db, "u1")
	unused, used := s.newClient(t, nil)["client_id"], s.newClient(t, nil)["client_id"]
	s.forward(unusedRetention - time.Minute)
	tokens := s.newTokens(t, "u1", used)
	s.forward(2 * time.Minute)
	s.newClient(t, nil)
	if n := testdb.One[int](t, db, "SELECT count(*) FROM mcp_oauth_clients WHERE client_id = $1", unused); n != 0 {
		t.Error("三十天沒用過的用戶端應清除")
	}
	if n := testdb.One[int](t, db, "SELECT count(*) FROM mcp_oauth_clients WHERE client_id = $1", used); n != 1 {
		t.Error("使用中的用戶端不可清除")
	}
	if s.works(t, tokens["access_token"]) == nil {
		t.Error("清理影響到有效的權杖")
	}
	testdb.Exec(t, db, `INSERT INTO mcp_oauth_clients (client_id, client_id_issued_at, redirect_uris, client_name, created_at)
		SELECT 'fill-' || i, 0, '[]', 'x', $1 FROM generate_series(1, $2) i`, s.d.NowMS(), maxClients-testdb.One[int](t, db, "SELECT count(*) FROM mcp_oauth_clients"))
	status, body, _ := s.send(t, newRequest("POST", "/api/oauth/register", "", object{"redirect_uris": []string{callback}}))
	expect(t, "超過上限", status, body, 429, "invalid_client_metadata")
}

// 資料庫連不上時用 OAuth 的格式回 500，標頭不能少，內部訊息不能外流。
func TestDatabaseFailure(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	s := newSite(t, db)
	db.Pool.Close()
	for _, path := range []string{"/api/oauth/token", "/api/oauth/revoke"} {
		status, body, w := s.send(t, newRequest("POST", path, "", url.Values{"client_id": {"x"}, "token": {"x"}, "grant_type": {"x"}}))
		if status != 500 || fmt.Sprint(body) != "map[error:server_error error_description:Internal Server Error]" || w.Header().Get("Cache-Control") != "no-store" || w.Header().Get("Access-Control-Allow-Origin") != "*" {
			t.Errorf("%s 得到 %d %v %v", path, status, body, w.Header())
		}
	}
	if !strings.Contains(s.log.String(), "/api/oauth/token") {
		t.Error("沒有留下紀錄")
	}
}

func TestParseDate(t *testing.T) {
	for text, want := range map[any]int64{
		"2027-01-02T03:04:05.678Z": 1798859045678, "2027-01-02T03:04:05.6789Z": 1798859045678, "2027-01-02T03:04+08:00": 1798830240000,
		"2027-01-02": 1798848000000, "2027-01": 1798761600000, "2027": 1798761600000, 1798859045678.9: 1798859045678,
	} {
		if got, ok := parseDate(text); !ok || got != want {
			t.Errorf("%v 得到 %d %v，應為 %d", text, got, ok, want)
		}
	}
	for _, bad := range []any{"", "abc", "2027-13-01", "2027-02-30", "2027-01-02Z", 9e15, []any{}, nil} {
		if got, ok := parseDate(bad); ok {
			t.Errorf("%v 應該無效，得到 %d", bad, got)
		}
	}
	local, _ := parseDate("2027-01-02T03:04:05")
	if want := time.Date(2027, 1, 2, 3, 4, 5, 0, time.Local).UnixMilli(); local != want {
		t.Errorf("沒有時區的時刻得到 %d，應為 %d", local, want)
	}
}

func TestOriginAllowed(t *testing.T) {
	s := newSite(t, nil)
	for origin, want := range map[string]bool{"": true, appURL: true, "https://evil.example": false, "null": false, appURL + "/x": false} {
		r := newRequest(http.MethodPost, "/api/mcp", "", nil)
		if origin != "" {
			r.Header.Set("Origin", origin)
		}
		if got := s.OriginAllowed(r); got != want {
			t.Errorf("來源 %q 得到 %v", origin, got)
		}
	}
}
