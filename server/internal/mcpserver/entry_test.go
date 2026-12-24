package mcpserver_test

import (
	"net/http"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 經過正式的組裝與入口檢查：不需要登入 Cookie，有 Cookie 也不能代替憑證，OAuth 權杖只能用在這個網址。
func TestThroughEntry(t *testing.T) {
	const origin = "https://assets.example.test"
	db := testdb.New(t)
	testdb.User(t, db, "u")
	app := testapp.New(t, db, testapp.Options{Env: map[string]string{"APP_URL": origin}})
	insert := func(token, resource string, revoked int) {
		testdb.Exec(t, db, `INSERT INTO mcp_oauth_tokens (token_hash, token_type, family_id, user_id, client_id, client_name, resource, scope, issued_at, expires_at, revoked_at)
			VALUES (encode(sha256(convert_to($1, 'UTF8')), 'hex'), 'access', $1, 'u', 'client', '工具', $2, 'mcp:read', 1, $3, $4)`, token, resource, int64(1)<<50, revoked)
	}
	token := func(c string) string { return "ap_mcp_oauth_access_" + strings.Repeat(c, 42) + "A" }
	insert(token("a"), origin+"/api/mcp", 0)
	insert(token("b"), "https://other.example.test/api/mcp", 0)
	insert(token("c"), origin+"/api/mcp", 5)
	testdb.Exec(t, db, `INSERT INTO mcp_oauth_connections (user_id, client_id, client_name, allow_create, allow_update_note, first_connected_at, last_used_at) VALUES ('u', 'client', '工具', 1, 0, 1, 1)`)

	list := map[string]any{"jsonrpc": "2.0", "id": 1, "method": "tools/list"}
	send := func(user, bearer string) (int, http.Header, string) {
		h := []string{"Origin", origin, "Accept", "application/json, text/event-stream", "Content-Type", "application/json", "Accept-Encoding", "gzip"}
		if bearer != "" {
			h = append(h, "Authorization", "Bearer "+bearer)
		}
		w := app.Do(user, http.MethodPost, "/api/mcp", list, h...)
		return w.Code, w.Header(), w.Body.String()
	}
	code, header, body := send("", token("a"))
	if code != http.StatusOK || !strings.Contains(body, "create_transaction") || strings.Contains(body, "update_transaction_note") {
		t.Errorf("得到 %d %.300s", code, body)
	}
	if header.Get("Content-Encoding") != "" || header.Get("Content-Type") != "text/event-stream" {
		t.Errorf("事件串流不能壓縮：%v", header)
	}
	for name, c := range map[string]struct{ user, bearer string }{
		"只有登入 Cookie": {"u", ""}, "發給其他網址": {"", token("b")}, "已撤銷": {"", token("c")}, "不存在": {"", token("d")}, "登入中但憑證無效": {"u", token("d")},
	} {
		code, header, body := send(c.user, c.bearer)
		if code != http.StatusUnauthorized || !strings.Contains(header.Get("WWW-Authenticate"), origin+"/.well-known/oauth-protected-resource/api/mcp") {
			t.Errorf("%s：得到 %d %s", name, code, body)
		}
	}
}
