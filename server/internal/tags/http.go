package tags

import (
	"net/http"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

const maxBody = 10 << 20

type handlers struct{ d *core.Deps }

// Register 登記 /api/tags，屬於 categories 群組。
func Register(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d}
	rt.API("categories", "GET /api/tags", d.Access.User(h.list))
	rt.API("categories", "POST /api/tags", d.Access.LedgerWrite(h.create))
	rt.API("categories", "GET /api/tags/stats", d.Access.User(h.stats))
	rt.API("categories", "PATCH /api/tags/{id}", d.Access.LedgerWrite(h.update))
	rt.API("categories", "PUT /api/tags/{id}", d.Access.LedgerWrite(h.update))
	rt.API("categories", "DELETE /api/tags/{id}", d.Access.LedgerWrite(h.remove))

	apitoken.BindLedger(rt, d, "GET /api/tags/stats", h.stats, apitoken.ActivityRead, apitoken.TransactionsRead)
}

func (h handlers) list(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	tags, err := List(r.Context(), h.d.Store.Pool, id.OwnerID)
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, tags)
}

func (h handlers) create(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	name, err := ValidateName(body["name"])
	if err != nil {
		return nil, err
	}
	color, err := NewColor(body["color"])
	if err != nil {
		return nil, err
	}
	var tag Tag
	err = h.d.Store.InTx(r.Context(), func(tx pgx.Tx) error {
		tag, err = Create(r.Context(), tx, id.OwnerID, name, color, h.d.NowMS())
		return err
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusCreated, tag)
}

func (h handlers) update(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	var patch Patch
	if raw, ok := body["name"]; ok {
		name, err := ValidateName(raw)
		if err != nil {
			return nil, err
		}
		patch.Name = &name
	}
	if raw, ok := body["color"]; ok {
		color, err := ValidateColor(raw)
		if err != nil {
			return nil, err
		}
		patch.Color = &color
	}
	if raw, ok := body["isActive"]; ok {
		patch.IsActive = new(jsin.Truthy(raw))
	}
	var tag Tag
	err := h.d.Store.InTx(r.Context(), func(tx pgx.Tx) error {
		var err error
		tag, err = Update(r.Context(), tx, id.OwnerID, r.PathValue("id"), patch, h.d.NowMS())
		return err
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, tag)
}

func (h handlers) remove(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	var unlinked int64
	err := h.d.Store.InTx(r.Context(), func(tx pgx.Tx) error {
		var err error
		unlinked, err = Delete(r.Context(), tx, id.OwnerID, r.PathValue("id"))
		return err
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		OK       bool  `json:"ok"`
		Unlinked int64 `json:"unlinked"`
	}{true, unlinked})
}

func (h handlers) stats(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	query := r.URL.Query()
	selected, mode := DedupeIDs(strings.Split(query.Get("tagIds"), ",")), ParseMode(query.Get("tagMode"))
	if err := AssertUsable(r.Context(), h.d.Store.Pool, id.OwnerID, selected, false); err != nil {
		return nil, err
	}
	links, err := loadStatLinks(r.Context(), h.d.Store.Pool, id.OwnerID, query.Get("dateFrom"), query.Get("dateTo"))
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		Stats
		Mode Mode   `json:"mode"`
		Note string `json:"note"`
	}{Aggregate(links, selected, mode), mode, "合計為去重後金額（每筆交易只計一次），不等於各標籤小計相加；已排除「排除統計」交易，且不含轉帳、信用卡還款與股利。"})
}
