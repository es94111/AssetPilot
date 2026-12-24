package apiv1

import (
	"fmt"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 用 API Token 寫入共用帳本時要留下帳本稽核，和網頁相同，擁有者在帳本管理頁才看得到是誰改的。
func TestSharedLedgerAudit(t *testing.T) {
	e := setup(t)
	e.basics("home", "h-")
	made := e.read(201, "u", "POST", "/transactions", `{"type":"expense","amount":10,"date":"2026-01-01","ledgerId":"shared"}`)
	id := made["transaction"].(obj)["id"].(string)
	e.read(200, "u", "PATCH", "/transactions/"+id, `{"type":"expense","amount":20,"date":"2026-01-01","ledgerId":"shared"}`)
	e.read(200, "u", "DELETE", "/transactions/"+id, `{"ledgerId":"shared"}`)
	e.do("u", "POST", "/transactions", `{"type":"expense","amount":-1,"ledgerId":"shared"}`)
	e.do("u", "POST", "/transactions", `{"type":"expense","amount":1}`) // 個人帳本不記
	e.read(200, "u", "GET", "/transactions?ledgerId=shared", "")        // 讀取不記
	got := testdb.One[string](t, e.s, "SELECT string_agg(concat_ws(' ', actor_user_id, actor_email, actor_role, action, resource_type, resource_id, result), E'\\n' ORDER BY created_at, result DESC, action DESC) FROM ledger_audit_log WHERE ledger_id = 'shared'")
	for _, want := range []string{
		"u u@example.test editor POST /api/v1/transactions transactions  success", "u u@example.test editor PATCH /api/v1/transactions/" + id + " transactions " + id + " success",
		"u u@example.test editor DELETE /api/v1/transactions/" + id + " transactions " + id + " success", "u u@example.test editor POST /api/v1/transactions transactions  failed",
	} {
		if !strings.Contains(got, want) {
			t.Errorf("缺少 %s\n%s", want, got)
		}
	}
	if n := e.count("ledger_audit_log"); n != 4 {
		t.Errorf("稽核有 %d 筆，應為 4", n)
	}

	// 唯讀成員的寫入被拒絕，也要讓擁有者看得到。
	e.exec("UPDATE ledger_members SET role = 'viewer' WHERE ledger_id = 'shared' AND user_id = 'u'")
	e.read(403, "u", "POST", "/transactions", `{"type":"expense","amount":1,"ledgerId":"shared"}`)
	e.read(403, "u", "DELETE", "/accounts/h-bank?ledgerId=shared", "")
	if n := e.count("ledger_audit_log WHERE ledger_id = 'shared' AND actor_user_id = 'u' AND actor_role = 'viewer' AND result = 'denied_read_only'"); n != 2 {
		t.Errorf("被拒絕的寫入記了 %d 筆，應為 2", n)
	}
}

// 被移出帳本的人，手上的權杖下一個請求就要失效，讀寫都不行。
func TestRemovedMember(t *testing.T) {
	e := setup(t)
	e.basics("home", "h-")
	e.exec("DELETE FROM ledger_members WHERE ledger_id = 'shared' AND user_id = 'u'")
	for _, c := range [][3]string{{"GET", "/transactions?ledgerId=shared", ""}, {"GET", "/accounts?ledgerId=shared", ""}, {"POST", "/transactions", `{"type":"expense","amount":1,"ledgerId":"shared"}`}, {"POST", "/accounts", `{"name":"偷","category":"bank","ledgerId":"shared"}`}} {
		if w := e.do("u", c[0], c[1], c[2]); w.Code != 403 && w.Code != 404 {
			t.Errorf("%s %s 得到 %s", c[0], c[1], fmt.Sprint(w.Code, w.Body))
		}
	}
	if n := e.count("transactions") + e.count("accounts WHERE name = '偷'"); n != 0 {
		t.Errorf("寫入了 %d 筆", n)
	}
}
