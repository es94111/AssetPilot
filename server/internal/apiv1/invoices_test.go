package apiv1

import (
	"fmt"
	"strings"
	"testing"
)

func (e *env) invoice(id, owner string, total int, transaction any) {
	e.t.Helper()
	e.exec(`INSERT INTO expense_invoices (id, user_id, invoice_number, issue_date, issued_at, period, seller_name, seller_id, invoice_total, details_discount_total,
		transaction_id, bound_amount, auto_match_blocked, fully_voucher_covered, allocation_method)
		VALUES ($1, $2, $1, '2026-11-05', '2026-11-05T00:00:00Z', '11512', '商店', '1', $3, '0', $4, NULL, true, false, 'proportional')`, id, owner, total, transaction)
	e.exec(`INSERT INTO expense_invoice_items (id, user_id, invoice_id, position, name, subtotal, adjusted_subtotal) VALUES ($1 || '-item', $2, $1, 0, '食材', $3, $3)`, id, owner, fmt.Sprint(total))
}

// 對應 invoiceIntegration.test.ts 的公開 API 部分。計算與綁定的細節在 invoices 套件測試。
func TestInvoices(t *testing.T) {
	e := setup(t)
	e.basics("u", "")
	e.invoice("AB1", "u", 120, nil)
	e.invoice("CD1", "other", 50, nil)
	e.spend("pay", "u", "expense", 120, "2026-11-05", 1, "lunch", "bank", "午餐")
	list := e.read(200, "u", "GET", "/invoices", "")
	if invoices := list["invoices"].([]any); len(invoices) != 1 || invoices[0].(obj)["id"] != "AB1" || list["counts"].(obj)["total"] != 1.0 {
		t.Errorf("得到 %v", list)
	}
	e.want("u", "GET", "/invoices?page=0", "", 400, failure("ValidationError", "頁碼或每頁筆數無效"))
	missing := failure("NotFound", "找不到這張發票")
	e.want("u", "GET", "/invoices/CD1", "", 404, missing)
	e.want("u", "GET", "/invoices/CD1/candidates", "", 404, missing)
	e.want("u", "PATCH", "/invoices/CD1", `{"transactionId":null}`, 404, missing)
	// 候選支出不含帳戶名稱。
	e.want("u", "GET", "/invoices/AB1/candidates", "", 200, `{"candidates":[{"id":"pay","date":"2026-11-05","amount":120,"note":"午餐"}]}`)
	e.want("u", "GET", "/invoices/AB1/candidates?date=bad", "", 400, failure("ValidationError", "日期格式無效"))

	// 公開 API 遇到綁定混著其他欄位時，錯誤文字和站內不同。
	e.want("u", "PATCH", "/invoices/AB1", `{"transactionId":"pay","itemCategories":null}`, 400, failure("ValidationError", "請分開更新發票綁定與品項設定"))
	e.want("u", "PATCH", "/invoices/AB1", `{"items":[],"itemCategories":[]}`, 400, failure("ValidationError", "請分開更新發票綁定、品項分類與分攤設定"))
	for _, id := range []string{"null", "5", "[]"} {
		e.want("u", "PATCH", "/invoices/AB1", `{"transactionId":"pay","ledgerId":`+id+`}`, 400, failure("ValidationError", "ledgerId 必須為字串"))
	}
	e.want("u", "PATCH", "/invoices/AB1", `{"transactionId":"pay","ledgerId":"shared"}`, 403, failure("PersonalLedgerRequired", "請切換到個人帳本使用發票功能"))
	if got := e.read(200, "u", "PATCH", "/invoices/AB1", `{"transactionId":"pay","ledgerId":""}`); got["transactionId"] != "pay" || got["bindingStatus"] != "linked" {
		t.Errorf("得到 %v", got)
	}
}

// 任何回應都不能出現發票存摺的金鑰、密文或版本。
func TestInvoiceSecretsStayInside(t *testing.T) {
	e := setup(t)
	const secret, revision = "Y2lwaGVydGV4dA", "revision-not-public"
	e.exec("INSERT INTO invos_connections (user_id, token_ciphertext, revision) VALUES ('u', $1, $2)", secret, revision)
	for _, c := range []struct {
		method, path, body string
		status             int
	}{
		{"GET", "/invoices/settings", "", 200}, {"GET", "/invoices", "", 200}, {"PUT", "/invoices/settings", `{"allocationMethod":"manual"}`, 200},
		{"PUT", "/invoices/settings", `{"allocationMethod":"manual","token":"bad-token-value"}`, 400}, {"POST", "/invoices/sync", "", 409},
		{"POST", "/invoices/sync", `{"period":"11513"}`, 400}, {"DELETE", "/invoices/settings", "", 200},
	} {
		w := e.do("u", c.method, c.path, c.body)
		if w.Code != c.status {
			t.Errorf("%s %s 得到 %d %s", c.method, c.path, w.Code, w.Body)
		}
		for _, private := range []string{secret, revision, "bad-token-value", "ciphertext", "revision"} {
			if strings.Contains(w.Body.String(), private) {
				t.Errorf("%s %s 的回應含有 %s", c.method, c.path, private)
			}
		}
		if c.method == "GET" && c.path == "/invoices/settings" {
			e.want("u", c.method, c.path, "", 200, `{"configured":true,"connected":false,"allocationMethod":"proportional"}`)
		}
	}
	if e.count("invos_connections") != 0 {
		t.Error("中斷連線後仍保留密文")
	}
}
