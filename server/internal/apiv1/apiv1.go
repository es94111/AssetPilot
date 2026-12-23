// Package apiv1 是給外部程式使用的 /api/v1，對應 app/api/v1 與 lib/v1Transactions.ts。
// /api/v1/me 在 apitoken，/api/v1/webhooks 在 webhooks。
//
// 資料的規則都在各領域套件，這裡只有權杖、帳本、檢查順序與對外格式。欄位名稱、型別、null、
// 錯誤代碼和標頭都是對外的約定，不能改。同一個功能和站內 API 可能有細微不同，不要合併。
package apiv1

import (
	"context"
	"errors"
	"math"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/invoices"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/reports"
)

type handlers struct {
	d        *core.Deps
	tokens   *apitoken.Service
	invoices *invoices.Service
	summary  summarizer
}

// summarizer 是 reports.LoadIncomeExpense，測試才會換掉。
type summarizer func(ctx context.Context, db dbq.DBTX, now time.Time, ownerID, from, to, timezone string) (reports.IncomeExpense, error)

// Register 登記 /api/v1 的資源，群組名稱 v1。
func Register(rt *httpapi.Router, d *core.Deps) {
	handlers{d, apitoken.From(d), invoices.From(d), reports.LoadIncomeExpense}.register(rt)
}

func (h handlers) register(rt *httpapi.Router) {
	t := h.tokens
	on := func(pattern string, handler httpapi.Handler) { rt.API("v1", pattern, handler) }

	on("GET /api/v1/accounts", t.LedgerGuard(h.accounts, apitoken.AccountsRead))
	on("POST /api/v1/accounts", t.LedgerGuard(h.createAccount, apitoken.AccountsWrite))
	on("PATCH /api/v1/accounts/{id}", h.write(h.updateAccount, apitoken.AccountsWrite))
	on("DELETE /api/v1/accounts/{id}", h.write(h.deleteAccount, apitoken.AccountsWrite))
	on("GET /api/v1/categories", t.LedgerGuard(h.categories, apitoken.CategoriesRead))
	on("POST /api/v1/categories", h.write(h.createCategory, apitoken.CategoriesWrite))
	on("PATCH /api/v1/categories/{id}", h.write(h.updateCategory, apitoken.CategoriesWrite))
	on("DELETE /api/v1/categories/{id}", h.write(h.deleteCategory, apitoken.CategoriesWrite))

	// 帳本清單只需要有效的權杖。預算、固定收支、統計與標籤沒有專屬的權限，用交易的權限。
	on("GET /api/v1/ledgers", t.Guard(h.ledgers))
	on("GET /api/v1/budgets", t.LedgerGuard(h.budgets, apitoken.TransactionsRead))
	on("GET /api/v1/recurring", t.LedgerGuard(h.recurring, apitoken.TransactionsRead))
	on("GET /api/v1/stats/summary", t.LedgerGuard(h.stats, apitoken.TransactionsRead))
	on("GET /api/v1/tags", t.LedgerGuard(h.tags, apitoken.TransactionsRead))
	on("POST /api/v1/tags", h.write(h.createTag, apitoken.TransactionsWrite))
	on("PATCH /api/v1/tags/{id}", h.write(h.updateTag, apitoken.TransactionsWrite))
	on("DELETE /api/v1/tags/{id}", h.write(h.deleteTag, apitoken.TransactionsWrite))

	suggestions := func(next httpapi.Handler) httpapi.Handler { return except(next, "category-suggestions") }
	on("GET /api/v1/transactions", t.Guard(h.transactions, apitoken.TransactionsRead))
	on("POST /api/v1/transactions", t.Guard(h.createTransaction, apitoken.TransactionsWrite))
	on("GET /api/v1/transactions/{id}", suggestions(t.LedgerGuard(h.transaction, apitoken.TransactionsRead)))
	on("PATCH /api/v1/transactions/{id}", suggestions(t.Guard(h.updateTransaction, apitoken.TransactionsWrite)))
	on("DELETE /api/v1/transactions/{id}", suggestions(t.Guard(h.deleteTransaction, apitoken.TransactionsWrite)))
	on("PATCH /api/v1/transactions/{id}/category", t.Guard(h.setCategory, apitoken.TransactionsWrite))
	on("POST /api/v1/transactions/category-suggestions", t.Guard(h.suggestCategories, apitoken.TransactionsRead))

	h.registerInvoices(on)
}

// except 不讓 {id} 接走固定路徑沒有的方法。Next.js 的固定路徑優先，會回沒有本文的 405。
func except(next httpapi.Handler, fixed ...string) httpapi.Handler {
	return func(r *http.Request) (*httpapi.Response, error) {
		for _, name := range fixed {
			if r.PathValue("id") == name {
				return httpapi.Empty(http.StatusMethodNotAllowed), nil
			}
		}
		return next(r)
	}
}

type writer func(r *http.Request, scope ledger.Scope, body jsin.Body) (*httpapi.Response, error)

// write 依序檢查權杖、讀本文、選定可以寫入的帳本，才執行 next。
// 選帳本之前還有其他檢查的路由，要自己依 Node 的順序呼叫。
func (h handlers) write(next writer, scope apitoken.Scope) httpapi.Handler {
	return h.tokens.Guard(func(r *http.Request, token apitoken.Token) (*httpapi.Response, error) {
		body, err := apitoken.ReadBody(r)
		if err != nil {
			return nil, err
		}
		ledger, err := h.tokens.Ledger(r, token, body, true)
		if err != nil {
			return nil, err
		}
		return next(r, ledger, body)
	}, scope)
}

// inTx 執行一個會寫入的交易。領域套件的拒絕是站內 API 的格式，這裡補上公開 API 的標頭。
func (h handlers) inTx(ctx context.Context, work func(pgx.Tx) error) error {
	err := h.d.Store.InTx(ctx, work)
	rejected, ok := errors.AsType[*httpapi.RejectError](err)
	if !ok {
		return err
	}
	resp := *rejected.Response
	if resp.Header = resp.Header.Clone(); resp.Header == nil {
		resp.Header = http.Header{}
	}
	resp.Header.Set("Cache-Control", "no-store")
	return &httpapi.RejectError{Response: &resp}
}

type fieldError struct {
	Error string `json:"error"`
	Code  string `json:"code"`
	Field string `json:"field,omitzero"`
}

func invalid(field, message string) error {
	return apitoken.RejectBody(http.StatusBadRequest, fieldError{message, "ValidationError", field})
}

func ok(body any) (*httpapi.Response, error) { return apitoken.JSON(http.StatusOK, body) }

// query 對應 searchParams.get(name) || ""。
func query(r *http.Request, name string) string {
	if values := apitoken.QueryValues(r, name); len(values) > 0 {
		return values[0]
	}
	return ""
}

func deref[T any](p *T) T {
	if p == nil {
		var zero T
		return zero
	}
	return *p
}

// presence 對應 value || null：空字串也輸出 null。
func presence(p *string) *string {
	if deref(p) == "" {
		return nil
	}
	return p
}

// finite 對應 JSON.stringify：NaN 與無限大輸出 null。舊資料庫沒有擋下這些值。
func finite(p *float64) *float64 {
	if p == nil || math.IsNaN(*p) || math.IsInf(*p, 0) {
		return nil
	}
	return p
}
