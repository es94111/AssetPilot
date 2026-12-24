package apiv1

import (
	"net/http"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/invoices"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

type invoiceAction func(r *http.Request, ownerID string, body jsin.Body) (*httpapi.Response, error)

func (h handlers) registerInvoices(on func(string, httpapi.Handler)) {
	s := h.invoices
	read := func(next func(*http.Request, string) (*httpapi.Response, error)) invoiceAction {
		return func(r *http.Request, ownerID string, _ jsin.Body) (*httpapi.Response, error) { return next(r, ownerID) }
	}
	one := func(next httpapi.Handler) httpapi.Handler { return except(next, "settings", "sync") }

	on("GET /api/v1/invoices", h.invoice(read(s.List), apitoken.InvoicesRead))
	on("GET /api/v1/invoices/settings", h.invoice(read(s.Settings), apitoken.InvoicesRead))
	on("PUT /api/v1/invoices/settings", h.invoice(func(r *http.Request, ownerID string, body jsin.Body) (*httpapi.Response, error) {
		return s.SaveSettings(r, ownerID, body)
	}, apitoken.InvoicesSettingsWrite))
	on("DELETE /api/v1/invoices/settings", h.invoice(read(s.Disconnect), apitoken.InvoicesSettingsWrite))
	on("POST /api/v1/invoices/sync", h.invoice(func(r *http.Request, ownerID string, body jsin.Body) (*httpapi.Response, error) {
		return s.Sync(r, ownerID, body)
	}, apitoken.InvoicesSync))
	on("GET /api/v1/invoices/{id}", one(h.invoice(func(r *http.Request, ownerID string, _ jsin.Body) (*httpapi.Response, error) {
		return s.Detail(r, ownerID, r.PathValue("id"))
	}, apitoken.InvoicesRead)))
	on("PATCH /api/v1/invoices/{id}", one(h.invoice(h.changeInvoice, apitoken.InvoicesWrite)))
	on("GET /api/v1/invoices/{id}/candidates", h.invoice(h.invoiceCandidates, apitoken.InvoicesRead, apitoken.TransactionsRead))
}

// invoice 對應 invoiceToken。第一個權限可以寫入時，連 DELETE 也會讀本文。
func (h handlers) invoice(next invoiceAction, scopes ...apitoken.Scope) httpapi.Handler {
	write := httpapi.IsWriteScope(string(scopes[0]))
	return h.tokens.Guard(func(r *http.Request, token apitoken.Token) (*httpapi.Response, error) {
		body := jsin.Body{}
		if write {
			var err error
			if body, err = apitoken.ReadBody(r); err != nil {
				return nil, err
			}
		}
		if id, sent := body["ledgerId"]; sent {
			if _, text := id.(string); !text {
				return nil, invalid("", "ledgerId 必須為字串")
			}
		}
		scope, err := h.tokens.Ledger(r, token, body, write)
		if err != nil {
			return nil, err
		}
		if !invoices.CanUsePersonalInvoices(scope.OwnerID, token.UserID, scope.Shared) {
			return nil, invoices.PersonalLedgerRequired()
		}
		return next(r, token.UserID, body)
	}, scopes...)
}

func (h handlers) changeInvoice(r *http.Request, ownerID string, body jsin.Body) (*httpapi.Response, error) {
	if _, binding := body["transactionId"]; binding {
		for _, key := range []string{"allocationMethod", "voucherAmount", "fullyVoucherCovered", "items", "itemCategories"} {
			if _, sent := body[key]; sent {
				return nil, invoices.Invalid("請分開更新發票綁定與品項設定")
			}
		}
	}
	return h.invoices.Change(r, ownerID, r.PathValue("id"), body)
}

type invoiceCandidate struct {
	ID     string  `json:"id"`
	Date   string  `json:"date"`
	Amount float64 `json:"amount"`
	Note   string  `json:"note"`
}

// invoiceCandidates 不輸出帳戶名稱，因為權杖不一定有帳戶的權限。
func (h handlers) invoiceCandidates(r *http.Request, ownerID string, _ jsin.Body) (*httpapi.Response, error) {
	candidates, err := h.invoices.Candidates(r, ownerID, r.PathValue("id"))
	if err != nil {
		return nil, err
	}
	out := make([]invoiceCandidate, len(candidates))
	for i, c := range candidates {
		out[i] = invoiceCandidate{c.ID, c.Date, c.Amount, c.Note}
	}
	return ok(map[string][]invoiceCandidate{"candidates": out})
}
