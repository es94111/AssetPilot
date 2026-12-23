package login

import (
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 使用者懷疑帳號被盜而走復原流程時，只有登入會全部撤銷。盜用者先前建立的 API Token、
// MCP 憑證、OAuth 連線與推播訂閱仍然有效，可以繼續讀寫記帳資料。
func TestReview47RecoveryLeavesOtherAccess(t *testing.T) {
	t.Skip("等 Evan 決定")
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	code := f.codes(t, f.session(t, "u1"))[0]
	testdb.Exec(t, f.db, `INSERT INTO api_tokens (id, user_id, name, token_hash, token_prefix, scopes, created_at, last_used_at, expires_at, revoked_at)
		VALUES ('t', 'u1', 'x', 'h', 'x', 'transactions:write', 1, 0, 0, 0)`)
	testdb.Exec(t, f.db, "INSERT INTO mcp_credentials (id, user_id, name, token_hash, created_at, last_used_at, expires_at, revoked_at) VALUES ('c', 'u1', 'x', 'h', 1, 0, 0, 0)")
	testdb.Exec(t, f.db, `INSERT INTO mcp_oauth_tokens (token_hash, token_type, family_id, user_id, client_id, client_name, resource, scope, issued_at, expires_at, revoked_at)
		VALUES ('h', 'refresh', 'f', 'u1', 'c', 'x', 'r', 'mcp:read', 1, 9999999999999, 0)`)

	recovery := f.beginRecovery(t, "u1@example.test", code)
	body := f.completeBody(t, recovery, newDevice(t))
	body["removeOtherPasskeys"] = true
	if w := f.do(t, "POST", "/api/auth/recovery/complete", recovery, body); w.Code != 200 {
		t.Fatalf("復原沒有成功：%d %s", w.Code, w.Body)
	}
	for _, table := range []string{"api_tokens", "mcp_credentials", "mcp_oauth_tokens"} {
		if count(t, f.db, table+" WHERE user_id = 'u1' AND revoked_at = 0") != 0 {
			t.Errorf("復原之後 %s 仍然有效", table)
		}
	}
}
