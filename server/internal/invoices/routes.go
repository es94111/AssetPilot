package invoices

import (
	"net/http"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

// Register 登記網頁登入使用的發票 API，群組名稱 invoices。
func Register(rt *httpapi.Router, d *core.Deps) {
	s := From(d)
	session := func(pattern string, h action) { rt.API("invoices", pattern, d.Access.User(personal(h))) }
	one := func(pattern string, h action) { rt.API("invoices", pattern, notFixed(d.Access.User(personal(h)))) }

	session("GET /api/invoices", func(r *http.Request, owner string, _ map[string]any) (*httpapi.Response, error) {
		return s.List(r, owner)
	})
	session("GET /api/invoices/settings", func(r *http.Request, owner string, _ map[string]any) (*httpapi.Response, error) {
		return s.Settings(r, owner)
	})
	session("PUT /api/invoices/settings", s.SaveSettings)
	session("DELETE /api/invoices/settings", func(r *http.Request, owner string, _ map[string]any) (*httpapi.Response, error) {
		return s.Disconnect(r, owner)
	})
	session("POST /api/invoices/sync", s.Sync)
	one("GET /api/invoices/{id}", func(r *http.Request, owner string, _ map[string]any) (*httpapi.Response, error) {
		return s.Detail(r, owner, r.PathValue("id"))
	})
	one("PATCH /api/invoices/{id}", func(r *http.Request, owner string, body map[string]any) (*httpapi.Response, error) {
		return s.Change(r, owner, r.PathValue("id"), body)
	})
	session("GET /api/invoices/{id}/candidates", func(r *http.Request, owner string, _ map[string]any) (*httpapi.Response, error) {
		candidates, err := s.Candidates(r, owner, r.PathValue("id"))
		if err != nil {
			return nil, err
		}
		return apitoken.JSON(http.StatusOK, struct {
			Candidates []Candidate `json:"candidates"`
		}{candidates})
	})
}

type action func(r *http.Request, ownerID string, body map[string]any) (*httpapi.Response, error)

// personal 對應 invoiceSession 通過登入之後的部分：先檢查帳本，再讀本文。DELETE 不讀本文。
func personal(h action) access.Handler {
	return func(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
		if !CanUsePersonalInvoices(id.OwnerID, id.ActorID, id.Ledger != nil && id.Ledger.Shared) {
			return nil, PersonalLedgerRequired()
		}
		body := map[string]any{}
		switch r.Method {
		case http.MethodPost, http.MethodPut, http.MethodPatch:
			var err error
			if body, err = apitoken.ReadBody(r); err != nil {
				return nil, err
			}
		}
		return h(r, id.OwnerID, body)
	}
}

// notFixed 不讓 {id} 接走 settings 與 sync 沒有的方法。Next.js 的固定路徑優先，會回沒有本文的 405。
func notFixed(h httpapi.Handler) httpapi.Handler {
	return func(r *http.Request) (*httpapi.Response, error) {
		if id := r.PathValue("id"); id == "settings" || id == "sync" {
			return httpapi.Empty(http.StatusMethodNotAllowed), nil
		}
		return h(r)
	}
}
