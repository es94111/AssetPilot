package apiv1

import (
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
)

type route struct {
	op     string
	body   string // 能通過選帳本之前的檢查
	scopes []apitoken.Scope
	viewer int // 唯讀成員得到的狀態碼，0 代表可以讀取，不核對細節
}

const (
	itemsBody    = `{"items":[{"key":"1","merchant":"店","date":"2026-12-01"}]}`
	categoryEdit = `{"categoryId":"x","expectedCategoryId":null}`
)

func routes() []route {
	one := func(s ...apitoken.Scope) []apitoken.Scope { return s }
	return []route{
		{"GET /accounts", "", one(apitoken.AccountsRead), 0},
		{"POST /accounts", "{}", one(apitoken.AccountsWrite), 403},
		{"PATCH /accounts/{id}", "{}", one(apitoken.AccountsWrite), 403},
		{"DELETE /accounts/{id}", "", one(apitoken.AccountsWrite), 403},
		{"GET /categories", "", one(apitoken.CategoriesRead), 0},
		{"POST /categories", "{}", one(apitoken.CategoriesWrite), 403},
		{"PATCH /categories/{id}", "{}", one(apitoken.CategoriesWrite), 403},
		{"DELETE /categories/{id}", "", one(apitoken.CategoriesWrite), 403},
		{"GET /ledgers", "", nil, 0},
		{"GET /budgets", "", one(apitoken.TransactionsRead), 0},
		{"GET /recurring", "", one(apitoken.TransactionsRead), 0},
		{"GET /stats/summary", "", one(apitoken.TransactionsRead), 0},
		{"GET /tags", "", one(apitoken.TransactionsRead), 0},
		{"POST /tags", "{}", one(apitoken.TransactionsWrite), 403},
		{"PATCH /tags/{id}", "{}", one(apitoken.TransactionsWrite), 403},
		{"DELETE /tags/{id}", "", one(apitoken.TransactionsWrite), 403},
		{"GET /transactions", "", one(apitoken.TransactionsRead), 0},
		{"POST /transactions", `{"type":"expense"}`, one(apitoken.TransactionsWrite), 403},
		{"GET /transactions/{id}", "", one(apitoken.TransactionsRead), 0},
		{"PATCH /transactions/{id}", "{}", one(apitoken.TransactionsWrite), 403},
		{"DELETE /transactions/{id}", "", one(apitoken.TransactionsWrite), 403},
		{"PATCH /transactions/{id}/category", categoryEdit, one(apitoken.TransactionsWrite), 403},
		{"POST /transactions/category-suggestions", itemsBody, one(apitoken.TransactionsRead, apitoken.CategoriesRead), 0},
		{"GET /invoices", "", one(apitoken.InvoicesRead), 0},
		{"GET /invoices/settings", "", one(apitoken.InvoicesRead), 0},
		{"PUT /invoices/settings", "{}", one(apitoken.InvoicesSettingsWrite), 403},
		{"DELETE /invoices/settings", "", one(apitoken.InvoicesSettingsWrite), 403},
		{"POST /invoices/sync", "{}", one(apitoken.InvoicesSync), 403},
		{"GET /invoices/{id}", "", one(apitoken.InvoicesRead), 0},
		{"PATCH /invoices/{id}", "{}", one(apitoken.InvoicesWrite), 403},
		{"GET /invoices/{id}/candidates", "", one(apitoken.InvoicesRead, apitoken.TransactionsRead), 0},
	}
}

func (r route) split() (method, path string) {
	method, path, _ = strings.Cut(r.op, " ")
	return method, strings.ReplaceAll(path, "{id}", "missing")
}

// 每一條路由都要檢查權杖、權限範圍與帳本，順序和 Node 相同。
func TestAccess(t *testing.T) {
	e := setup(t)
	var listed []string
	for _, r := range routes() {
		listed = append(listed, strings.Replace(r.op, " ", " "+base, 1))
	}
	slices.Sort(listed)
	if got := e.rt.Owned(); !slices.Equal(got, listed) {
		t.Fatalf("登記的路由是 %q，測試涵蓋 %q", got, listed)
	}
	for name, change := range map[string]string{
		"expired": "expires_at = 1", "revoked": "revoked_at = 1", "disabled": "user_id = 'gone'",
	} {
		if name == "disabled" {
			e.exec(`INSERT INTO users (id, email, password_hash, display_name, is_admin, admin_role, created_at, is_active) VALUES ('gone', 'gone@example.test', 'disabled', 'gone', 0, '', '2026-01-01T00:00:00.000Z', 0)`)
		}
		e.token(name, "u", apitoken.Scopes()...)
		e.exec("UPDATE api_tokens SET "+change+" WHERE id = $1", name)
	}
	invalidToken := failure("Unauthorized", "API Token 無效、已過期或已撤銷")
	for _, r := range routes() {
		method, path := r.split()
		e.want("", method, path, r.body, 401, failure("Unauthorized", "請以 Authorization: Bearer <API Token> 呼叫"))
		for _, token := range []string{"unknown", "expired", "revoked", "disabled"} {
			e.want(token, method, path, r.body, 401, invalidToken)
		}
		for _, missing := range r.scopes {
			name := "no " + string(missing)
			if e.count("api_tokens WHERE id = $1", name) == 0 {
				e.token(name, "u", slices.DeleteFunc(apitoken.Scopes(), func(s apitoken.Scope) bool { return s == missing })...)
			}
			// 權限在讀本文之前檢查，內容看不懂也先回 403。
			body := ""
			if method != "GET" {
				body = "{"
			}
			e.want(name, method, path, body, 403, failure("InsufficientScope", "此 API Token 缺少必要權限範圍："+string(missing)))
		}
		if r.op == "GET /ledgers" {
			continue
		}
		hidden := failure("NotFound", "找不到帳本或沒有存取權")
		e.want("other", method, path, r.body, 404, hidden, "X-Ledger-Id", "shared")
		e.want("other", method, path+"?ledgerId=absent", r.body, 404, hidden)
		switch invoice := strings.Contains(r.op, "/invoices"); {
		case r.viewer != 0:
			e.want("viewer", method, path+"?ledgerId=shared", r.body, 403, failure("Forbidden", "此帳本為唯讀，無法修改資料"))
		case invoice:
			e.want("viewer", method, path+"?ledgerId=shared", r.body, 403, failure("PersonalLedgerRequired", "請切換到個人帳本使用發票功能"))
		}
	}
}

// Next.js 的固定路徑優先，{id} 不能接走其他方法。
func TestFixedPathsAreNotIDs(t *testing.T) {
	e := setup(t)
	for _, op := range []string{
		"GET /transactions/category-suggestions", "PATCH /transactions/category-suggestions", "DELETE /transactions/category-suggestions",
		"GET /invoices/sync", "PATCH /invoices/sync", "PATCH /invoices/settings",
	} {
		method, path, _ := strings.Cut(op, " ")
		w := e.Do("", method, base+path, "")
		if w.Code != 405 || w.Body.Len() != 0 {
			t.Errorf("%s 得到 %d %s", op, w.Code, w.Body)
		}
	}
}

// 本文的大小與格式在選帳本之前檢查，只有新增帳戶相反。
func TestBodyOrder(t *testing.T) {
	e := setup(t)
	for _, r := range routes() {
		if r.viewer == 0 {
			continue
		}
		method, path := r.split()
		want := failure("ValidationError", "JSON 格式無效")
		if r.op == "POST /accounts" {
			e.want("viewer", method, path+"?ledgerId=shared", "[]", 403, failure("Forbidden", "此帳本為唯讀，無法修改資料"))
		} else {
			e.want("viewer", method, path+"?ledgerId=shared", "[]", 400, want)
		}
		e.want("u", method, path, "[]", 400, want)
		e.want("u", method, path, `{"a":"`+strings.Repeat("a", 64<<10)+`"}`, 413, failure("PayloadTooLarge", "請求內容過大"))
	}
}
