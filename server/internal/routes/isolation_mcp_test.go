package routes_test

import (
	"encoding/json"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// AI 工具用自己的憑證，不在逐一送出的操作裡，所以另外核對：甲的憑證帶著乙的識別碼時讀不到也改不到，
// 資料庫裡已經有指向乙的資料列時，也不會顯示乙的名稱。
func TestMCPStaysInsideOwnLedger(t *testing.T) {
	t.Parallel()
	v := isoNew(t)
	v.addForeignRows()
	testdb.Exec(t, v.s, `INSERT INTO mcp_credentials (id, user_id, name, token_hash, created_at, last_used_at, expires_at, revoked_at, allow_create, allow_update_note)
		VALUES ('mcp-jia', 'jia', 'x', encode(sha256('ap_mcp_jia'), 'hex'), 1, 0, 0, 0, 1, 1)`)
	call := func(tool string, args map[string]any) (sent, reply string) {
		t.Helper()
		if args == nil {
			args = map[string]any{}
		}
		b, err := json.Marshal(map[string]any{"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": map[string]any{"name": tool, "arguments": args}})
		if err != nil {
			t.Fatal(err)
		}
		w := v.send("", "POST /api/mcp", "/api/mcp", string(b), "Origin", "", "Authorization", "Bearer ap_mcp_jia", "Accept", "application/json, text/event-stream", "Content-Type", "application/json")
		if w.Code != 200 || !strings.Contains(w.Body.String(), `"content"`) {
			t.Fatalf("%s 沒有執行：%d %s", tool, w.Code, w.Body)
		}
		return string(b), w.Body.String()
	}
	ledger := testdb.One[string](t, v.s, "SELECT id FROM financial_ledgers WHERE data_owner_id = 'yi' AND is_shared = 0")
	before := isoVictim(t, v.s)
	seen := map[string]bool{}
	for _, c := range []struct {
		tool string
		args map[string]any
	}{
		{"list_ledgers", nil}, {"list_transactions", nil}, {"list_accounts", nil}, {"list_categories", nil}, {"list_budgets", map[string]any{"yearMonth": "2026-12"}},
		{"list_recurring", nil}, {"list_stock_holdings", nil}, {"list_stock_transactions", nil}, {"list_stock_dividends", nil}, {"list_stock_recurring", nil},
		{"get_stock_realized_pl", nil}, {"get_transactions_summary", nil}, {"list_credit_card_repayments", nil},
		{"list_tags", nil}, {"list_goals", nil}, {"list_repayment_plans", nil},
		{"list_tags", map[string]any{"ledgerId": ledger}}, {"list_goals", map[string]any{"ledgerId": ledger}}, {"list_repayment_plans", map[string]any{"ledgerId": ledger}},
		{"list_transactions", map[string]any{"ledgerId": ledger}}, {"list_accounts", map[string]any{"ledgerId": ledger}},
		{"list_transactions", map[string]any{"categoryId": "categories-id-yi"}}, {"list_transactions", map[string]any{"accountId": "accounts-id-yi"}},
		{"list_stock_transactions", map[string]any{"stockId": "stocks-id-yi"}}, {"list_stock_dividends", map[string]any{"stockId": "stocks-id-yi"}},
		{"get_stock_realized_pl", map[string]any{"stockId": "stocks-id-yi"}},
		{"get_credit_card_repayment_preview", map[string]any{"fromAccountId": "accounts-id-yi", "totalAmount": 100}},
		{"create_credit_card_repayment", map[string]any{"fromAccountId": "accounts-id-yi", "totalAmount": 100}},
		{"create_transaction", map[string]any{"type": "expense", "amount": 1, "accountId": "accounts-id-yi"}},
		{"create_transaction", map[string]any{"type": "expense", "amount": 1, "accountId": "accounts-id-jia", "categoryId": "categories-id-yi"}},
		{"create_transaction", map[string]any{"type": "transfer", "amount": 1, "fromAccountId": "accounts-id-jia", "toAccountId": "accounts-id-yi"}},
		{"create_transaction", map[string]any{"type": "expense", "amount": 1, "accountId": "accounts-id-yi", "ledgerId": ledger}},
		{"update_transaction_note", map[string]any{"transactionId": "transactions-id-yi", "note": "改掉"}},
	} {
		seen[c.tool] = true
		sent, reply := call(c.tool, c.args)
		var names []string
		for _, leak := range isoLeaks(reply, sent) {
			// 甲自己的資料列指向乙的識別碼，會原樣回來。名稱才是外洩。
			if !strings.Contains(leak, "-id-") && !strings.Contains(leak, "-broker-") && !strings.Contains(leak, "-parent-") {
				names = append(names, leak)
			}
		}
		if len(names) > 0 {
			t.Errorf("%s %v 讓甲看到乙的 %q", c.tool, c.args, names)
		}
	}
	if gone, added := isoDiff(before, isoVictim(t, v.s)); len(gone)+len(added) > 0 {
		t.Errorf("乙的資料改變：%q %q", gone, added)
	}
	// 之後新增的工具也要列進來。
	w := v.send("", "POST /api/mcp", "/api/mcp", `{"jsonrpc":"2.0","id":1,"method":"tools/list"}`, "Origin", "", "Authorization", "Bearer ap_mcp_jia", "Accept", "application/json, text/event-stream", "Content-Type", "application/json")
	data, _, _ := strings.Cut(strings.TrimPrefix(w.Body.String(), "event: message\ndata: "), "\n")
	var list struct {
		Result struct {
			Tools []struct {
				Name string `json:"name"`
			} `json:"tools"`
		} `json:"result"`
	}
	if err := json.Unmarshal([]byte(data), &list); err != nil || len(list.Result.Tools) != 20 {
		t.Fatalf("工具清單 %d 個 %v", len(list.Result.Tools), err)
	}
	for _, tool := range list.Result.Tools {
		if !seen[tool.Name] {
			t.Errorf("%s 沒有隔離測試", tool.Name)
		}
	}
}
