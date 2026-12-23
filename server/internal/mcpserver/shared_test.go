package mcpserver

import (
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// AI 工具寫入共用帳本時，稽核要記下帳本編號，擁有者才查得到是哪一本。
// PARITY.md 寫「操作稽核記下真正操作的人與共用帳本編號」，網頁的每一種操作都有。
func TestSharedLedgerAudit(t *testing.T) {
	s := setup(t, testdb.New(t))
	s.account("pool", "bank", "bank", "銀行", "TWD", 0, "")
	made := s.must("u", "create_transaction", obj{"type": "expense", "amount": 10, "accountId": "bank", "ledgerId": "shared"})
	s.must("u", "update_transaction_note", obj{"transactionId": made["id"], "note": "改過", "ledgerId": "shared"})
	for _, action := range []string{"mcp_create_transaction", "mcp_update_transaction_note"} {
		got := s.text("SELECT user_id || ' ' || metadata FROM data_operation_audit_log WHERE action = $1", action)
		if !strings.HasPrefix(got, "u ") || !strings.Contains(got, `"ledger_id":"shared"`) {
			t.Errorf("%s 的稽核是 %s，少了共用帳本編號", action, got)
		}
	}
	if n := s.count("ledger_audit_log WHERE ledger_id = 'shared'"); n == 0 {
		t.Error("帳本管理頁的稽核沒有這兩次寫入，擁有者看不到")
	}
}

// 網頁與公開 API 都不能把交易掛在父分類，AI 工具卻可以。之後在網頁編輯這筆交易會存不了。
func TestParentCategoryIsRefused(t *testing.T) {
	s := setup(t, testdb.New(t))
	s.account("u", "bank", "bank", "銀行", "TWD", 0, "")
	s.exec(`INSERT INTO categories (id, user_id, name, type, color, parent_id) VALUES ('food', 'u', '餐飲', 'expense', '#112233', ''), ('lunch', 'u', '午餐', 'expense', '#112233', 'food')`)
	if text, failed := s.call("u", "create_transaction", obj{"type": "expense", "amount": 10, "accountId": "bank", "categoryId": "food"}); !failed {
		t.Errorf("掛在父分類也成功：%s", text)
	}
}
