// Package apitoken 處理第三方整合用的 API Token：建立、清單、撤銷，以及 /api/v1 的
// 權杖驗證、額度與帳本選擇。對應 lib/apiTokenCore.ts（Webhook 除外）、lib/apiTokenAuth.ts
// 與 lib/apiTokenRequestAuth.ts。
//
// /api/v1 的路由這樣登記，檢查順序就會和 requireApiToken 相同：
//
//	tokens := apitoken.From(d)
//	rt.API("v1", "GET /api/v1/accounts", tokens.LedgerGuard(list, apitoken.AccountsRead))
//	rt.API("v1", "GET /api/v1/ledgers", tokens.Guard(ledgers)) // 任一有效權杖
//
// 帳本要從本文決定時，依 Node 的順序自己呼叫：
//
//	rt.API("v1", "PATCH /api/v1/accounts/{id}", tokens.Guard(update, apitoken.AccountsWrite))
//
//	body, err := apitoken.ReadBody(r)
//	scope, err := tokens.Ledger(r, token, body, true)
package apitoken

import (
	"slices"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// Scope 是一個 API Token 的權限範圍。
type Scope string

const (
	TransactionsRead      Scope = "transactions:read"
	TransactionsWrite     Scope = "transactions:write"
	AccountsRead          Scope = "accounts:read"
	AccountsWrite         Scope = "accounts:write"
	CategoriesRead        Scope = "categories:read"
	CategoriesWrite       Scope = "categories:write"
	InvoicesRead          Scope = "invoices:read"
	InvoicesWrite         Scope = "invoices:write"
	InvoicesSync          Scope = "invoices:sync"
	InvoicesSettingsWrite Scope = "invoices:settings:write"
	WebhooksManage        Scope = "webhooks:manage"
	PlanningRead          Scope = "planning:read"
	PlanningWrite         Scope = "planning:write"
	ActivityRead          Scope = "activity:read"
	ActivityWrite         Scope = "activity:write"
	RecurringWrite        Scope = "recurring:write"
	InvestmentsRead       Scope = "investments:read"
	InvestmentsWrite      Scope = "investments:write"
	ReportsRead           Scope = "reports:read"
	RatesRead             Scope = "rates:read"
	RatesWrite            Scope = "rates:write"
	ReconciliationRead    Scope = "reconciliation:read"
	ReconciliationWrite   Scope = "reconciliation:write"
	BatchWrite            Scope = "batch:write"
	FilesRead             Scope = "attachments:read"
	FilesWrite            Scope = "attachments:write"
	ExportRead            Scope = "exports:read"
	ReceiptsRecognize     Scope = "receipts:recognize"
)

// Scopes 對應 API_TOKEN_SCOPES，順序也相同。
func Scopes() []Scope {
	return []Scope{
		TransactionsRead, TransactionsWrite, AccountsRead, AccountsWrite, CategoriesRead, CategoriesWrite,
		InvoicesRead, InvoicesWrite, InvoicesSync, InvoicesSettingsWrite, WebhooksManage,
		PlanningRead, PlanningWrite, ActivityRead, ActivityWrite,
		RecurringWrite, InvestmentsRead, InvestmentsWrite, ReportsRead,
		RatesRead, RatesWrite, ReconciliationRead, ReconciliationWrite,
		BatchWrite, FilesRead, FilesWrite, ExportRead, ReceiptsRecognize,
	}
}

// HasScope 對應 hasScope。
func HasScope(granted []Scope, required Scope) bool { return slices.Contains(granted, required) }

// ParseScopes 對應 parseApiTokenScopes。raw 是 JSON 解析後的值，錯誤的型別是 *Error。
//
// 沒有送 scopes 或送 null 時 Node 回傳空清單，不算錯誤，會建立沒有任何權限的權杖。
func ParseScopes(raw any) ([]Scope, error) {
	list := []string{} // 沒有送權限時也要拒絕，否則會建立一個什麼都不能做的 Token
	if raw != nil {
		list = ParseList(raw)
	}
	if len(list) == 0 {
		return nil, Invalid("至少需要一個權限範圍（scope）")
	}
	out := make([]Scope, len(list))
	for i, s := range list {
		if out[i] = Scope(s); !slices.Contains(Scopes(), out[i]) {
			return nil, &Error{Message: "不支援的權限範圍：" + s, Status: 400, Code: "InvalidScope"}
		}
	}
	return out, nil
}

// ParseList 是 parseApiTokenScopes 與 parseWebhookEvents 共同的拆解方式：陣列逐項轉成文字，
// 其他值轉成文字後以空白或逗號分開，再去除前後空白、空項與重複。
func ParseList(raw any) []string {
	var parts []string
	if items, ok := raw.([]any); ok {
		for _, item := range items {
			parts = append(parts, jsin.Trim(jsString(item)))
		}
	} else {
		parts = strings.FieldsFunc(jsString(raw), func(r rune) bool { return r == ',' || jsin.IsSpace(r) })
	}
	out := []string{}
	for _, part := range parts {
		if part != "" && !slices.Contains(out, part) {
			out = append(out, part)
		}
	}
	return out
}

// storedScopes 對應 parseScopesColumn。不檢查名稱，資料庫裡的舊值原樣保留。
func storedScopes(column string) []Scope {
	out := []Scope{}
	for _, s := range strings.FieldsFunc(column, jsin.IsSpace) {
		out = append(out, Scope(s))
	}
	return out
}

func joinScopes(scopes []Scope) string {
	parts := make([]string, len(scopes))
	for i, s := range scopes {
		parts[i] = string(s)
	}
	return strings.Join(parts, " ")
}

// jsString 對應 String(v)。jsin.String 對應的是 String(v || "")，0、false 和物件的結果不同。
func jsString(v any) string {
	switch x := v.(type) {
	case nil:
		return "null"
	case string:
		return x
	case bool:
		if x {
			return "true"
		}
		return "false"
	case float64:
		return string(store.JSNumber(x))
	case []any:
		parts := make([]string, len(x))
		for i, item := range x {
			if item != nil {
				parts[i] = jsString(item)
			}
		}
		return strings.Join(parts, ",")
	}
	return "[object Object]"
}
