package mcpauth

import (
	"net/url"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 8.1.0 審查：Node 時期註冊、已經連線的 AI 工具，升級後要能照常換發與中斷。
func TestReview810ExistingClients(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	s := newSite(t, db)
	newUsers(t, db, "u1")
	for _, method := range []string{"none", "client_secret_basic", "client_secret_post"} {
		client := s.newClient(t, object{"token_endpoint_auth_method": method})
		id, secret := client["client_id"].(string), client["client_secret"].(string)
		// 4.98.2 以前註冊的，後來才補上的欄位是 NULL。大小寫和空白以前也接受。
		testdb.Exec(t, db, `UPDATE mcp_oauth_clients SET token_endpoint_auth_method = ' ' || upper(token_endpoint_auth_method) || ' ',
			client_secret_expires_at = NULL, jwks_uri = NULL, token_endpoint_auth_signing_alg = NULL, client_uri = NULL, logo_uri = NULL WHERE client_id = $1`, id)
		for _, way := range []string{"Basic", "POST", "none"} {
			if way == "none" && method != "none" {
				continue
			}
			send := func(form url.Values, kind string) (int, object) {
				r := newRequest("POST", "/api/oauth/token", "", form)
				r.Header.Set("Content-Type", kind)
				if way == "Basic" {
					r.SetBasicAuth(id, secret)
				}
				status, body, _ := s.send(t, r)
				return status, body
			}
			with := func(form url.Values) url.Values {
				if way == "POST" {
					form.Set("client_secret", secret)
				}
				return form
			}
			status, tokens := send(with(codeGrantForm(id, s.newCode(t, "u1", id))), "application/x-www-form-urlencoded")
			if status != 200 {
				t.Errorf("%s 用 %s 兌換：%d %v", method, way, status, tokens)
				continue
			}
			// AI 工具常見的寫法。
			for _, kind := range []string{"application/x-www-form-urlencoded;charset=UTF-8", "application/x-www-form-urlencoded; charset=utf-8",
				"Application/X-WWW-Form-Urlencoded", "application/x-www-form-urlencoded;"} {
				status, next := send(with(refreshForm(id, tokens["refresh_token"])), kind)
				if status != 200 {
					t.Errorf("%s 用 %s 換發（%s）：%d %v", method, way, kind, status, next)
					continue
				}
				tokens = next
			}
			if s.works(t, tokens["access_token"]) == nil {
				t.Errorf("%s 用 %s：權杖不能用", method, way)
			}
		}
	}
}

// 個人憑證的時間欄位是 NULL 時，看得到、能用、能改權限、能撤銷，撤銷後立刻不能用。
func TestReview810CredentialWithNullTimes(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	s := newSite(t, db)
	newUsers(t, db, "u1")
	_, body, _ := s.send(t, newRequest("POST", "/api/user/mcp-credentials", "u1", object{"name": "舊的"}))
	token, id := body["token"].(string), body["credential"].(object)["id"].(string)
	testdb.Exec(t, db, "UPDATE mcp_credentials SET revoked_at = NULL, expires_at = NULL, last_used_at = NULL")
	if c, err := s.VerifyToken(t.Context(), token); err != nil || c == nil {
		t.Fatalf("舊憑證不能用：%v %v", c, err)
	}
	if status, _, w := s.send(t, newRequest("PATCH", "/api/user/mcp-credentials/"+id, "u1", object{"allowCreate": true})); status != 200 {
		t.Errorf("改權限：%d %s", status, w.Body)
	}
	if status, _, w := s.send(t, newRequest("DELETE", "/api/user/mcp-credentials/"+id, "u1", nil)); status != 200 {
		t.Errorf("撤銷：%d %s", status, w.Body)
	}
	if c, err := s.VerifyToken(t.Context(), token); err != nil || c != nil {
		t.Errorf("撤銷後還能用：%v %v", c, err)
	}
}

// 這一版讓個人憑證與 API Token 的 NULL 等於沒有撤銷，OAuth 權杖只改了一部分的查詢。
// 正常寫入一定是 0，只有手動改過或匯入的資料會是 NULL。
func TestReview810OAuthTokenWithNullRevokedAt(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	s := newSite(t, db)
	newUsers(t, db, "u1")
	id := s.newClient(t, nil)["client_id"].(string)
	tokens := s.newTokens(t, "u1", id)
	testdb.Exec(t, db, "UPDATE mcp_oauth_tokens SET revoked_at = NULL")
	if s.works(t, tokens["access_token"]) == nil {
		t.Skip("NULL 已經視為無效")
	}
	if status, _, w := s.send(t, newRequest("POST", "/api/oauth/revoke", "", url.Values{"client_id": {id}, "token": {tokens["access_token"].(string)}})); status != 200 {
		t.Fatalf("撤銷：%d %s", status, w.Body)
	}
	if s.works(t, tokens["access_token"]) != nil {
		t.Error("AI 工具呼叫 /api/oauth/revoke 得到 200，權杖卻還能用")
	}
}
