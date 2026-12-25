package mcpserver

import (
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func TestOverviewTools(t *testing.T) {
	s := setup(t, testdb.New(t))
	s.account("pool", "bank", "bank", "銀行", "TWD", 350, "")
	s.exec(`INSERT INTO transaction_tags (id, user_id, name, name_key, created_at, updated_at)
		VALUES ('t1', 'pool', '餐飲', 'a', 1, 1), ('t2', 'pool', '旅遊', 'b', 2, 2), ('t3', 'u', '私人標籤', 'c', 3, 3)`)
	s.exec(`INSERT INTO savings_goals (id, user_id, name, target_amount, start_date, target_date, account_id, created_at, updated_at)
		VALUES ('g1', 'pool', '旅費', 1000, '2026-01-01', '2026-12-31', 'bank', 1, 1),
		       ('g2', 'pool', '預備金', 10000, '2026-01-01', '2027-12-31', '', 2, 2)`)
	s.exec(`INSERT INTO repayment_plans (id, user_id, name, principal, annual_rate, periods, start_date, created_at, updated_at)
		VALUES ('p1', 'pool', '車貸', 12000, 0, 12, '2027-01-01', 1, 1), ('p2', 'pool', '房貸', 24000, 0, 12, '2027-01-01', 2, 2)`)
	s.exec("UPDATE users SET timezone = 'Pacific/Honolulu' WHERE id = 'u'")
	s.exec(`INSERT INTO savings_goals (id, user_id, name, target_amount, start_date, target_date, created_at, updated_at)
		VALUES ('personal', 'u', '個人目標', 1000, '2026-01-01', '2026-12-31', 1, 1)`)
	// 同一時刻個人帳本在 12/22，共用帳本已是 12/23。
	personal := s.must("read", "list_goals", nil)["items"].([]any)
	if len(personal) != 1 || personal[0].(obj)["daysRemaining"] != 9.0 {
		t.Fatalf("個人帳本或時區有誤：%v", personal)
	}
	for _, tool := range []string{"list_tags", "list_goals", "list_repayment_plans"} {
		s.must("read", tool, obj{"ledgerId": "shared"})
	}
	s.exec("DELETE FROM ledger_members WHERE ledger_id = 'shared' AND user_id = 'u'")
	for _, tc := range []struct {
		name, first, second string
		fields              obj
	}{
		{"list_tags", "t1", "t2", obj{"usageCount": 0.0, "name": "餐飲", "isActive": true}},
		{"list_goals", "g1", "g2", obj{"contributedAmount": 350.0, "remainingAmount": 650.0, "daysRemaining": 8.0}},
		{"list_repayment_plans", "p1", "p2", obj{"monthlyPayment": 1000.0, "remainingBalance": 12000.0, "scheduleValid": true}},
	} {
		i := slices.IndexFunc(catalog, func(t *tool) bool { return t.name == tc.name })
		if i < 0 || !catalog[i].descriptor().Annotations.ReadOnly {
			t.Fatalf("缺少唯讀工具 %s", tc.name)
		}
		for index, id := range []string{tc.first, tc.second} {
			out := s.must("viewer", tc.name, obj{"ledgerId": "shared", "page": index + 1, "pageSize": 1})
			items := out["items"].([]any)
			if out["total"] != 2.0 || out["totalPages"] != 2.0 || len(items) != 1 || items[0].(obj)["id"] != id {
				t.Fatalf("%s 分頁錯誤 %v", tc.name, out)
			}
			if index == 0 {
				for field, want := range tc.fields {
					if got := items[0].(obj)[field]; got != want {
						t.Errorf("%s 的 %s 為 %v，預期 %v", tc.name, field, got, want)
					}
				}
			}
		}
		empty := s.must("read", tc.name, obj{"page": 9007199254740991, "pageSize": 200})
		if len(empty["items"].([]any)) != 0 {
			t.Errorf("%s 末頁之後應為空清單，得到 %v", tc.name, empty)
		}
		s.refuse("read", tc.name, obj{"ledgerId": "shared"}, noLedger)
		s.refuse("read", tc.name, obj{"pageSize": 201}, "pageSize 不可超過 200")
	}
	log := s.text("SELECT string_agg(metadata, '') FROM data_operation_audit_log WHERE action = 'mcp_query'")
	for _, name := range []string{"tags_list", "goals_list", "repayment_plans_list"} {
		if !strings.Contains(log, name) {
			t.Errorf("缺少 %s 稽核", name)
		}
	}
	if strings.Contains(log, "車貸") || strings.Contains(log, "旅費") || strings.Contains(log, "餐飲") {
		t.Error("查詢稽核不應包含資料內容")
	}
}

func TestToolDescriptions(t *testing.T) {
	for _, tool := range catalog {
		switch tool.name {
		case "list_accounts":
			if !strings.Contains(tool.description, "初始餘額") || !strings.Contains(tool.description, "不含目前餘額") {
				t.Errorf("帳戶說明沒有區分初始與目前餘額：%s", tool.description)
			}
		case "create_transaction":
			if !slices.Equal(tool.inputSchema().Required, []string{"type", "amount"}) {
				t.Error("新增交易要標出 type、amount 必填")
			}
		}
	}
}

func TestCreateRequiredFieldsAndReplay(t *testing.T) {
	s := setup(t, testdb.New(t))
	s.account("u", "bank", "bank", "銀行", "TWD", 0, "")
	s.refuse("u", "create_transaction", obj{"amount": 5}, "交易類型無效")
	s.refuse("u", "create_transaction", obj{"type": "income"}, "金額必須大於 0")
	first := s.must("u", "create_transaction", obj{"type": "income", "amount": 5, "idempotencyKey": "retry"})
	again := s.must("u", "create_transaction", obj{"idempotencyKey": "retry"})
	if first["id"] != again["id"] || s.count("transactions") != 1 {
		t.Error("舊版用戶端只帶冪等鍵重送時，應回傳原來的交易")
	}
}
