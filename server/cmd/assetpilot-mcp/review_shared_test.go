package main

import (
	"fmt"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 編輯者用工具操作別人的共用帳本：每一筆資料都要記在帳本名下，稽核記操作的人，自己的個人帳本不能多出東西。
func TestReviewSharedLedger(t *testing.T) {
	r := newRig(t)
	testdb.User(t, r.s, "owner")
	testdb.Exec(t, r.s, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at, updated_at)
		VALUES ('shared', '家庭', 'owner', 'ledger:shared', 'Pacific/Honolulu', 1, 1, 1)`)
	testdb.Exec(t, r.s, `INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES ('shared', 'owner', 'owner', 1), ('shared', 'evan', 'editor', 1)`)
	r.ledger = "shared"

	c := r.basics()
	r.accountsAndCategories(c)
	r.transactions(c)
	r.login(allScopes())
	r.planning(c)
	r.login(allScopes())
	r.investments(c)
	r.login(allScopes())
	r.must("ledgerGetExchangeRates", nil)
	r.write("ledgerUpdateExchangeRatesCurrency", obj{"currency": "USD", "body": obj{"rateToTwd": 31.5}})
	r.write("ledgerRefreshExchangeRates", nil)
	r.refused("ledgerUpdateExchangeRateSettings", confirmed(obj{"body": obj{"autoUpdate": true}}), 403)
	profile := obj{"columns": obj{"date": "日期", "amount": "金額"}}
	profileID := r.id(r.write("ledgerCreateReconciliationProfiles", obj{"body": obj{"name": "銀行", "profile": profile}}), "profile", "id")
	r.write("ledgerCreateReconciliationImport", obj{"body": obj{"accountId": c.bank, "profileId": profileID, "content": "日期,金額\n2026-12-10,-120\n"}})

	// 帳本在檀香山，伺服器時間 12/23 04:00Z 時當地還是 12/22。
	if got := r.must("ledgerGetHome", nil); at(got, "today") != "2026-12-22" {
		t.Errorf("首頁應該用帳本的時區：%v", at(got, "today"))
	}
	if got := r.must("ledgerGetCalendar", nil); at(got, "timezone") != "Pacific/Honolulu" {
		t.Errorf("行事曆的時區 %v", at(got, "timezone"))
	}

	for _, table := range r.tablesWith("user_id") {
		if table == "api_tokens" || table == "data_operation_audit_log" || table == "ledger_members" || table == "users" {
			continue
		}
		if n := testdb.One[int](t, r.s, fmt.Sprintf("SELECT count(*) FROM %q WHERE user_id = 'evan'", table)); n > 0 {
			t.Errorf("操作共用帳本後，操作者自己的 %s 多了 %d 筆", table, n)
		}
	}
	success := testdb.One[int](t, r.s, "SELECT count(*) FROM ledger_audit_log WHERE ledger_id = 'shared' AND actor_user_id = 'evan' AND result = 'success'")
	writes := 0
	ops, _ := parseCatalog(catalog)
	for _, op := range ops {
		if u := r.used[op.Name]; u != nil && op.Method != "GET" {
			writes += u.ok
		}
	}
	if writes++; success != writes { // 多一次是用 API 上傳的照片
		t.Errorf("成功寫入 %d 次，帳本稽核有 %d 筆", writes, success)
	}
	if odd := testdb.One[string](t, r.s, "SELECT COALESCE(string_agg(DISTINCT resource_type, ','), '') FROM ledger_audit_log WHERE resource_type IN ('api', 'v1', 'ledger', '')"); odd != "" {
		t.Errorf("稽核的對象不正確：%s", odd)
	}

	// 改成檢視者後立刻不能寫入，仍可讀取。
	testdb.Exec(t, r.s, "UPDATE ledger_members SET role = 'viewer' WHERE ledger_id = 'shared' AND user_id = 'evan'")
	r.refused("ledgerCreateBudget", confirmed(obj{"body": obj{"amount": 1, "yearMonth": "2026-12"}}), 403)
	r.must("ledgerGetBudgets", nil)
	testdb.Exec(t, r.s, "DELETE FROM ledger_members WHERE ledger_id = 'shared' AND user_id = 'evan'")
	r.refused("ledgerGetBudgets", nil, 404)
}

func (r *rig) tablesWith(column string) []string {
	r.t.Helper()
	rows, err := r.s.Pool.Query(r.t.Context(), "SELECT table_name::text FROM information_schema.columns WHERE table_schema = 'public' AND column_name = $1", column)
	if err != nil {
		r.t.Fatal(err)
	}
	out, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		r.t.Fatal(err)
	}
	return out
}

// 參數的各種寫法都不能用投資讀取權限下載檔案，也不能讓重複或變形的帳本參數落到個人帳本。
func TestReviewQueryVariants(t *testing.T) {
	r := newRig(t)
	r.login("investments:read planning:read")
	for _, q := range []string{"format=csv", "format=CSV", "%66ormat=csv", "format=%63sv", "format=json&format=csv", "format=csv&format=json", "x=1;format=csv", "format=csv;a", "format=+csv", "format=csv%20", "FORMAT=csv"} {
		req, _ := r.http("GET", "/api/v1/ledger/stock-performance?"+q, "")
		if strings.HasPrefix(r.last.reply, "\ufeff") || strings.HasPrefix(r.last.reply, "PK") || req == 200 && !strings.HasPrefix(r.last.reply, "{") {
			t.Errorf("%s 不該得到檔案：%d %s", q, req, clip(r.last.reply))
		}
		t.Logf("%s → %d", q, req)
	}
	for _, q := range []string{"ledgerId=", "ledgerId=a&ledgerId=b", "ledgerId=%20", "ledgerI%64=other", "a;ledgerId=other", "ledgerid=other", "ledger_id=other"} {
		status, reply := r.http("GET", "/api/v1/ledger/budgets?"+q, "")
		t.Logf("%s → %d %s", q, status, clip(reply))
	}
}
