package mcpserver

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/mcpauth"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 一個請求最多可以放 100 個工具呼叫，次數限制卻以請求計算（每個來源 15 分鐘 600 次）。
// 這張表不會自動清理，所以相同的人、工具與結果每分鐘最多記一筆，擁有者才看得到其他紀錄。
func TestBatchDoesNotFloodAudit(t *testing.T) {
	s := setup(t, testdb.New(t))
	batch := make([]obj, maxBatch)
	for i := range batch {
		batch[i] = obj{"jsonrpc": "2.0", "id": i, "method": "tools/call", "params": obj{
			"name": "create_transaction", "arguments": obj{"type": "expense", "amount": 1, "ledgerId": "shared"}}}
	}
	body, err := json.Marshal(batch)
	if err != nil {
		t.Fatal(err)
	}
	w := httptest.NewRecorder()
	s.ServeHTTP(w, request(http.MethodPost, string(body), headers("viewer")))
	if w.Code != http.StatusOK {
		t.Fatal(w.Code, w.Body)
	}
	if n := s.count("ledger_audit_log WHERE result = 'denied_read_only'"); n != 1 {
		t.Errorf("唯讀成員的一個請求寫入 %d 筆帳本稽核", n)
	}
}

// 工具執行途中，成員被移出或降為唯讀，之後因為別的原因失敗。這次嘗試仍要記成 failed，
// 角色是當時的 editor，和網頁、公開 API 相同。
func TestFailureKeepsRoleAtStart(t *testing.T) {
	for name, change := range map[string]string{
		"移出": "DELETE FROM ledger_members WHERE ledger_id = 'shared' AND user_id = 'u'",
		"降級": "UPDATE ledger_members SET role = 'viewer' WHERE ledger_id = 'shared' AND user_id = 'u'",
	} {
		t.Run(name, func(t *testing.T) {
			s := setup(t, testdb.New(t))
			slow := &tool{name: "create_transaction", needs: canCreate, run: func(c *caller, ctx context.Context, args arguments) (outcome, error) {
				if _, err := c.scope(ctx, args, true); err != nil {
					return outcome{}, err
				}
				s.exec(change)
				return outcome{}, refused("帳戶不存在")
			}}
			c := &caller{s.d, &mcpauth.Credential{ID: "cred-u", UserID: "u", AllowCreate: true}}
			r := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/api/mcp", nil)
			if text, failed := c.run(r, slow, arguments{"ledgerId": "shared"}); !failed || text != "帳戶不存在" {
				t.Fatal(text, failed)
			}
			got := s.text("SELECT COALESCE(string_agg(actor_role || ' ' || result, ','), '沒有紀錄') FROM ledger_audit_log")
			if got != "editor failed" {
				t.Errorf("稽核是 %s，應為 editor failed", got)
			}
		})
	}
}
