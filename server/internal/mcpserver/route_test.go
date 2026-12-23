package mcpserver

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 正式環境沒有設定 APP_URL 時不提供 OAuth，但個人存取憑證仍可使用。
func TestWithoutAppURL(t *testing.T) {
	s := setup(t, testdb.New(t))
	s.d.Env = config.FromMap(map[string]string{"NODE_ENV": "production"})
	rt := httpapi.NewRouter("mcp", http.NotFoundHandler())
	Register(rt, s.d)
	send := func(method string, headers map[string]string) *httptest.ResponseRecorder {
		w := httptest.NewRecorder()
		rt.ServeHTTP(w, request(method, `{"jsonrpc":"2.0","id":1,"method":"ping"}`, headers))
		return w
	}
	if w := send("POST", headers("read")); w.Code != http.StatusOK {
		t.Errorf("個人存取憑證得到 %d %s", w.Code, w.Body)
	}
	w := send("POST", headers(""))
	want := `{"error":"authorization_required","error_description":"MCP 連線需要授權；請登入 AssetPilot 並完成授權。","action":"reauthorize"}`
	if w.Code != http.StatusUnauthorized || w.Header().Get("WWW-Authenticate") != `Bearer scope="mcp:read"` || w.Body.String() != want {
		t.Errorf("沒有憑證得到 %d %v %s", w.Code, w.Header(), w.Body)
	}
	if w := send("POST", headers("oauth_access_"+strings.Repeat("a", 42)+"A")); w.Code != http.StatusUnauthorized {
		t.Errorf("OAuth 權杖得到 %d", w.Code)
	}
	if w := send("OPTIONS", map[string]string{"Origin": "https://evil.example.test"}); w.Code != http.StatusForbidden {
		t.Errorf("陌生來源得到 %d", w.Code)
	}
}

// 轉帳的兩筆各有自己的備註，改其中一筆不影響另一筆。連續修改只保留前一版。稽核不含備註內容。
func TestUpdateNote(t *testing.T) {
	s := setup(t, testdb.New(t))
	seed(s)
	pair := s.must("u", "create_transaction", obj{"type": "transfer", "amount": 5, "fromAccountId": "bank", "toAccountId": "card1", "note": "轉帳備註"})
	out, in := pair["transferOut"].(obj)["id"], pair["transferIn"].(obj)["id"]
	state := func(id any) string {
		return s.text("SELECT note || '/' || pre_ai_note || '/' || note_ai_modified || '/' || ai_created FROM transactions WHERE id = $1", id)
	}
	for _, note := range []string{"第一次", "第二次"} {
		got := s.must("u", "update_transaction_note", obj{"transactionId": out, "note": note})
		if tx := got["transaction"].(obj); got["ok"] != true || tx["note"] != note || tx["amount"] != 5.0 || tx["type"] != "transfer_out" {
			t.Errorf("得到 %v", got)
		}
	}
	if got := state(out); got != "第二次/第一次/1/1" {
		t.Errorf("轉出是 %s", got)
	}
	if got := state(in); got != "轉帳備註//0/1" {
		t.Errorf("轉入是 %s", got)
	}
	metadata := s.text("SELECT string_agg(metadata, '') FROM data_operation_audit_log WHERE action = 'mcp_update_transaction_note'")
	if strings.Contains(metadata, "第") || !strings.Contains(metadata, out.(string)) {
		t.Errorf("稽核內容是 %s", metadata)
	}
}
