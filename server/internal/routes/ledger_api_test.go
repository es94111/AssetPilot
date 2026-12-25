package routes_test

import (
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 網頁授權、舊 Token 與新 Token 的權限不能混用，尤其複合資料與寫入。
func TestLedgerAPIGrants(t *testing.T) {
	v := isoNew(t)
	token := isoToken(t, v.s, "jia", 99)
	call := func(method, path, body string, want int, extra ...string) {
		t.Helper()
		headers := append([]string{"Authorization", "Bearer " + token}, extra...)
		w := v.Do("jia", method, "/api/v1/ledger/"+path, []byte(body), headers...)
		if w.Code != want || !strings.Contains(w.Header().Get("Cache-Control"), "no-store") {
			t.Errorf("%s %s: %d (%s), want %d, no-store", method, path, w.Code, w.Body, want)
		}
	}
	grant := func(scopes string) {
		testdb.Exec(t, v.s, "UPDATE api_tokens SET scopes = $1 WHERE id = 'iso-token-jia-99'", scopes)
	}
	grant("accounts:read transactions:read transactions:write categories:read")
	call("GET", "goals", "", 403)
	call("POST", "budgets", `{"amount":321}`, 403)
	call("GET", "stocks", "", 403)
	call("GET", "home", "", 403)
	call("POST", "transactions", "{}", 403)
	call("POST", "categories/restore-defaults", "{}", 403)
	grant("attachments:read")
	call("POST", "transactions/receipt-ocr", "{}", 403)
	grant("receipts:recognize")
	call("POST", "transactions/receipt-ocr", "{}", 403)
	grant("receipts:recognize attachments:read")
	call("POST", "transactions/receipt-ocr", `{"imageBase64":"aGVsbG8=","mimeType":"text/plain"}`, 200)
	grant("rates:write")
	call("PUT", "exchange-rates/settings", "{}", 400)
	call("PUT", "exchange-rates/settings", `{"autoUpdate":"false"}`, 400)
	call("PUT", "exchange-rates/settings", `{"autoUpdate":false}`, 200)
	call("PUT", "exchange-rates", `{"rates":[]}`, 403)
	grant("investments:read")
	call("GET", "stock-performance?format=XLSX", "", 403)
	call("GET", "stock-performance?format=csv", "", 403)
	// 預算清單有支出合計，儲蓄目標的回應有帳戶餘額，只有規劃權限都不能看。
	grant("planning:read planning:write")
	call("GET", "budgets", "", 403)
	call("POST", "goals", `{"name":"旅費","targetAmount":5000,"targetDate":"2030-01-01"}`, 403)
	call("PUT", "goals/savings_goals-id-jia", "{}", 403)
	grant("reports:read transactions:read accounts:read investments:read invoices:read")
	for _, page := range []string{"home", "dashboard", "calendar"} { // 有預算、儲蓄目標與固定收支
		call("GET", page, "", 403)
	}
	grant("planning:read planning:write transactions:read")
	call("GET", "budgets?ledgerId=%EF%BB%BF", "", 400)
	call("GET", "budgets?ledgerId=personal:jia&ledgerId=personal:jia", "", 400)
	call("POST", "budgets", `{"amount":321,"yearMonth":"2030-01"}`, 415, "Content-Type", "text/plain")
	call("GET", "budgets", "", 200)
	call("GET", "budgets?ledgerId=ledger-yishared", "", 404)
	call("GET", "budgets?ledgerId=personal:jia", "", 400, "X-Ledger-Id", "ledger-yishared")
	call("POST", "budgets", `{"amount":321,"ledgerId":"ledger-yishared"}`, 400)
	call("POST", "budgets", `{"amount":321,"amount":500}`, 400)
	call("POST", "budgets", `{"amount":321,"yearMonth":"2030-01"}`, 200)
	testdb.Exec(t, v.s, "INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES ('ledger-yishared','jia','viewer',1)")
	call("GET", "budgets?ledgerId=ledger-yishared", "", 200)
	call("POST", "budgets", `{"amount":333}`, 403, "X-Ledger-Id", "ledger-yishared")
	testdb.Exec(t, v.s, "UPDATE ledger_members SET role='editor' WHERE user_id='jia' AND ledger_id='ledger-yishared'")
	call("POST", "budgets", `{"amount":333,"yearMonth":"2030-01"}`, 200, "X-Ledger-Id", "ledger-yishared")
	if n := testdb.One[int](t, v.s, "SELECT count(*) FROM budgets WHERE user_id='yishared' AND amount=333"); n != 1 {
		t.Errorf("共用帳本新增 %d 筆", n)
	}
	if n := testdb.One[int](t, v.s, "SELECT count(*) FROM ledger_audit_log WHERE actor_user_id='jia' AND ledger_id='ledger-yishared' AND result IN ('success','denied_read_only')"); n != 2 {
		t.Errorf("稽核 %d 筆", n)
	}
	testdb.Exec(t, v.s, "UPDATE api_tokens SET revoked_at=2 WHERE id='iso-token-jia-99'")
	call("GET", "budgets", "", 401)
}

// 即使同時送登入 Cookie，舊版所有權限合在一起也不能啟用新的操作。
// 新版權限全開但帳本為唯讀時，每一個寫入都要先被擋下。
func TestLedgerAPIBoundaries(t *testing.T) {
	v := isoNew(t)
	old := isoToken(t, v.s, "jia", 98)
	viewer := isoToken(t, v.s, "jia", 97)
	testdb.Exec(t, v.s, "UPDATE api_tokens SET scopes=$1 WHERE id='iso-token-jia-98'",
		"transactions:read transactions:write accounts:read accounts:write categories:read categories:write invoices:read invoices:write invoices:sync invoices:settings:write webhooks:manage")
	testdb.Exec(t, v.s, "INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES ('ledger-yishared','jia','viewer',1)")
	var total, writes int
	for _, op := range v.Router.Owned() {
		method, path, _ := strings.Cut(op, " ")
		if !strings.HasPrefix(path, "/api/v1/ledger/") {
			continue
		}
		total++
		target := isoParam.ReplaceAllString(path, "sample")
		if w := v.Do("jia", method, target, nil, "Authorization", "Bearer "+old); w.Code != 403 || !strings.Contains(w.Body.String(), "InsufficientScope") {
			t.Errorf("%s 舊 Token 得到 %d %s", op, w.Code, w.Body)
		}
		if method != "GET" {
			writes++
			w := v.Do("jia", method, target, nil, "Authorization", "Bearer "+viewer, "X-Ledger-Id", "ledger-yishared")
			if w.Code != 403 || strings.Contains(w.Body.String(), "InsufficientScope") {
				t.Errorf("%s 唯讀帳本得到 %d %s", op, w.Code, w.Body)
			}
		}
	}
	if total == 0 || writes == 0 {
		t.Fatal("沒有涵蓋任何帳本讀寫操作")
	}
	t.Logf("核對 %d 個新操作的舊權限與 %d 個寫入操作的唯讀角色", total, writes)
}
