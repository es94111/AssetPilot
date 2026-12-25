package mcpserver

import (
	"context"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/mcpauth"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const (
	noLedger = "找不到帳本或沒有存取權"
	readOnly = "此帳本為唯讀，你的角色為檢視者，無法新增或修改資料"
)

// sample 是每個工具一組可以成功的參數，資料來自 seed 的共用帳本。
func sample(t *tool) arguments {
	args := map[string]arguments{
		"get_credit_card_repayment_preview": {"fromAccountId": "h-bank", "totalAmount": 100.0},
		"create_transaction":                {"type": "income", "amount": 1.0, "accountId": "h-bank"},
		"create_credit_card_repayment":      {"fromAccountId": "h-bank", "totalAmount": 100.0},
		"update_transaction_note":           {"transactionId": "h-tx01", "note": "改"},
	}[t.name]
	if args == nil {
		args = arguments{}
	}
	args["ledgerId"] = "shared"
	return args
}

// digest 是所有可能被工具改到的資料，用來確認被拒絕的請求沒有留下任何東西。
func (s *site) digest() string {
	s.t.Helper()
	out := ""
	for _, table := range []string{"transactions", "credit_card_repayment_summaries", "mcp_transaction_idempotency", "data_operation_audit_log"} {
		out += s.text("SELECT md5(COALESCE(string_agg(t::text, ',' ORDER BY t.id), '')) FROM " + table + " t")
	}
	return out
}

func TestReadToolSelection(t *testing.T) {
	var names []string
	for _, tool := range catalog {
		if tool.needs == canRead {
			names = append(names, tool.name)
		}
	}
	if !slices.Equal(names, mcpauth.ReadToolNames) {
		t.Fatal("設定頁與工具清單不符")
	}
	for _, name := range names {
		who := &mcpauth.Credential{ReadTools: &[]string{name}}
		if tools := visible(who); len(tools) != 1 || tools[0].name != name {
			t.Errorf("只允許 %s", name)
		}
	}
	who := &mcpauth.Credential{ReadTools: &[]string{}}
	if len(visible(who)) != 0 {
		t.Fatal("停用查詢後仍有工具")
	}
}

// 清單沒有列出來還不夠，工具本身也要檢查權限。這裡跳過清單，直接執行。
func TestEveryToolChecksPermission(t *testing.T) {
	s := setup(t, testdb.New(t))
	seed(s)
	before := s.digest()
	r := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/api/mcp", nil)
	writes := 0
	for _, tool := range catalog {
		if tool.needs == canRead {
			continue
		}
		writes++
		for _, who := range []mcpauth.Credential{
			{ID: "cred-read", UserID: "u"},
			{ID: "cred-read", UserID: "u", AllowCreate: tool.needs != canCreate, AllowUpdateNote: tool.needs != canUpdateNote}, // 只開了另一項
		} {
			if text, failed := (&caller{s.d, &who}).run(r, tool, sample(tool)); !failed || text != errNotPermitted.Error() {
				t.Errorf("%s 沒有權限時得到 %v %s", tool.name, failed, text)
			}
		}
	}
	if writes != 3 {
		t.Errorf("有 %d 個會寫入的工具，應為 3 個", writes)
	}
	if s.digest() != before {
		t.Error("被拒絕的請求改動了資料")
	}
}

// 不是成員就讀不到也寫不進，檢視者只能讀。每個可以指定帳本的工具都要試過。
func TestLedgersAreIsolated(t *testing.T) {
	s := setup(t, testdb.New(t))
	seed(s)
	before := s.digest()
	for _, tool := range catalog {
		if len(tool.params) == 0 {
			continue // list_ledgers 沒有參數
		}
		args := obj(sample(tool))
		for _, ledger := range []string{"shared", "personal:u", "personal:home", "missing"} {
			args["ledgerId"] = ledger
			s.refuse("other", tool.name, args, noLedger)
		}
		args["ledgerId"] = "shared"
		if tool.needs != canRead {
			s.refuse("viewer", tool.name, args, readOnly)
			// 沒有指定帳本時是自己的帳本，別人的帳戶與交易等同不存在。
			delete(args, "ledgerId")
			if text, failed := s.call("other", tool.name, args); !failed {
				t.Errorf("%s 動到了別人的資料：%s", tool.name, text)
			}
		}
	}
	if s.digest() != before {
		t.Error("被拒絕的請求改動了資料")
	}
	for _, tool := range catalog {
		if tool.needs == canRead && len(tool.params) > 0 {
			s.must("viewer", tool.name, obj(sample(tool)))
		}
	}
	if list := s.must("other", "list_ledgers", nil)["items"].([]any); len(list) != 1 {
		t.Errorf("other 應只看到自己的帳本，得到 %v", list)
	}
}

// 移出、降級、撤銷、到期、停用都在下一個請求就生效，連先前的冪等結果也讀不到。
func TestAccessEndsImmediately(t *testing.T) {
	s := setup(t, testdb.New(t))
	seed(s)
	create := obj{"type": "income", "amount": 1, "accountId": "h-bank", "ledgerId": "shared", "idempotencyKey": "k"}
	pay := obj{"fromAccountId": "h-bank", "totalAmount": 10, "ledgerId": "shared", "idempotencyKey": "p"}
	s.must("u", "create_transaction", create)
	s.must("u", "create_credit_card_repayment", pay)

	s.exec("UPDATE ledger_members SET role = 'viewer' WHERE user_id = 'u' AND ledger_id = 'shared'")
	s.must("u", "list_accounts", obj{"ledgerId": "shared"})
	s.refuse("u", "create_transaction", create, readOnly)
	s.refuse("u", "create_credit_card_repayment", pay, readOnly)
	s.refuse("u", "update_transaction_note", obj{"transactionId": "h-tx01", "note": "x", "ledgerId": "shared"}, readOnly)
	s.exec("DELETE FROM ledger_members WHERE user_id = 'u' AND ledger_id = 'shared'")
	s.refuse("u", "list_accounts", obj{"ledgerId": "shared"}, noLedger)
	s.refuse("u", "create_transaction", create, noLedger)
	s.refuse("u", "create_credit_card_repayment", pay, noLedger)

	status := func(token string) (int, string) {
		w := httptest.NewRecorder()
		s.ServeHTTP(w, request(http.MethodPost, callBody("list_accounts", nil), headers(token)))
		return w.Code, w.Header().Get("WWW-Authenticate")
	}
	for token, sql := range map[string]string{
		"create": "UPDATE mcp_credentials SET revoked_at = 5 WHERE id = 'cred-create'",
		"note":   "UPDATE mcp_credentials SET expires_at = 5 WHERE id = 'cred-note'",
		"viewer": "UPDATE users SET is_active = 0 WHERE id = 'viewer'",
	} {
		if code, _ := status(token); code != http.StatusOK {
			t.Fatalf("%s 原本應可使用，得到 %d", token, code)
		}
		s.exec(sql)
		if code, challenge := status(token); code != http.StatusUnauthorized || !strings.Contains(challenge, `error="invalid_token"`) {
			t.Errorf("%s 失效後得到 %d %s", token, code, challenge)
		}
	}

	// 關閉寫入權限後，工具從清單消失，直接呼叫也當成不存在。
	s.exec("UPDATE mcp_credentials SET allow_create = 0, allow_update_note = 0 WHERE id = 'cred-u'")
	s.refuse("u", "create_transaction", obj{"type": "income", "amount": 1, "accountId": "bank"}, "MCP error -32602: Tool create_transaction not found")
}

// 預期外的錯誤只寫進紀錄。Node 會把資料庫的訊息原樣送給 AI 工具。
func TestErrorsHideDetails(t *testing.T) {
	const generic = "伺服器發生錯誤，請稍後再試"
	s := setup(t, testdb.New(t))
	seed(s)
	before := s.digest()
	s.refuse("u", "create_transaction", obj{"type": "income", "amount": 1, "accountId": "bank", "note": "a\x00b", "idempotencyKey": "k"}, generic)
	s.refuse("u", "update_transaction_note", obj{"transactionId": "tx01", "note": "a\x00b"}, generic)
	s.refuse("u", "list_transactions", obj{"keyword": "\x00"}, generic)
	if s.digest() != before {
		t.Error("失敗的請求留下了資料")
	}
	s.exec("ALTER TABLE budgets RENAME TO budgets_away")
	s.refuse("u", "list_budgets", nil, generic)
	if !strings.Contains(s.log.String(), "budgets") {
		t.Error("紀錄裡應有真正的原因")
	}

	r := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/api/mcp", nil)
	c := &caller{s.d, &mcpauth.Credential{ID: "cred-u", UserID: "u"}}
	broken := &tool{name: "broken", run: func(*caller, context.Context, arguments) (outcome, error) { panic("秘密") }}
	if text, failed := c.run(r, broken, nil); !failed || text != generic {
		t.Errorf("異常中止時得到 %v %s", failed, text)
	}
	s.db.Pool.Close()
	if text, failed := c.run(r, catalog[3], arguments{}); !failed || strings.Contains(text, "pool") {
		t.Errorf("資料庫關閉時得到 %v %s", failed, text)
	}
}
