package apiv1

import (
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/categories"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/tags"
)

func (h handlers) categories(r *http.Request, _ apitoken.Token, scope ledger.Scope) (*httpapi.Response, error) {
	list, err := categories.List(r.Context(), h.d.Store.Pool, scope.OwnerID)
	if err != nil {
		return nil, err
	}
	return ok(map[string][]categories.Category{"categories": list})
}

type categoryBody struct {
	Category categories.Category `json:"category"`
}

func (h handlers) createCategory(r *http.Request, scope ledger.Scope, body jsin.Body) (*httpapi.Response, error) {
	var out categoryBody
	err := h.inTx(r.Context(), func(tx pgx.Tx) (err error) {
		out.Category, err = categories.Create(r.Context(), tx, scope.OwnerID, body)
		return err
	})
	if err != nil {
		return nil, err
	}
	return apitoken.JSON(http.StatusCreated, out)
}

// updateCategory 只改有送的欄位，站內的 PUT 則是整份覆寫。
func (h handlers) updateCategory(r *http.Request, scope ledger.Scope, body jsin.Body) (*httpapi.Response, error) {
	var out categoryBody
	err := h.inTx(r.Context(), func(tx pgx.Tx) (err error) {
		out.Category, err = categories.Update(r.Context(), tx, scope.OwnerID, r.PathValue("id"), body, true)
		return err
	})
	if err != nil {
		return nil, err
	}
	return ok(out)
}

func (h handlers) deleteCategory(r *http.Request, scope ledger.Scope, _ jsin.Body) (*httpapi.Response, error) {
	out := struct {
		OK         bool     `json:"ok"`
		DeletedIDs []string `json:"deletedIds"`
	}{OK: true}
	err := h.inTx(r.Context(), func(tx pgx.Tx) (err error) {
		out.DeletedIDs, err = categories.Delete(r.Context(), tx, scope.OwnerID, r.PathValue("id"))
		return err
	})
	if err != nil {
		return nil, err
	}
	return ok(out)
}

func (h handlers) tags(r *http.Request, _ apitoken.Token, scope ledger.Scope) (*httpapi.Response, error) {
	list, err := tags.List(r.Context(), h.d.Store.Pool, scope.OwnerID)
	if err != nil {
		return nil, err
	}
	return ok(map[string][]tags.Usage{"tags": list})
}

type tagBody struct {
	Tag tags.Tag `json:"tag"`
}

func (h handlers) createTag(r *http.Request, scope ledger.Scope, body jsin.Body) (*httpapi.Response, error) {
	var out tagBody
	err := h.inTx(r.Context(), func(tx pgx.Tx) error {
		name, err := tags.ValidateName(body["name"])
		if err != nil {
			return err
		}
		color, err := tags.NewColor(body["color"])
		if err != nil {
			return err
		}
		out.Tag, err = tags.Create(r.Context(), tx, scope.OwnerID, name, color, h.d.NowMS())
		return err
	})
	if err != nil {
		return nil, err
	}
	return apitoken.JSON(http.StatusCreated, out)
}

func (h handlers) updateTag(r *http.Request, scope ledger.Scope, body jsin.Body) (*httpapi.Response, error) {
	var out tagBody
	err := h.inTx(r.Context(), func(tx pgx.Tx) error {
		var patch tags.Patch
		if raw, sent := body["name"]; sent {
			name, err := tags.ValidateName(raw)
			if err != nil {
				return err
			}
			patch.Name = &name
		}
		if raw, sent := body["color"]; sent {
			color, err := tags.ValidateColor(raw)
			if err != nil {
				return err
			}
			patch.Color = &color
		}
		if raw, sent := body["isActive"]; sent {
			patch.IsActive = new(jsin.Truthy(raw))
		}
		var err error
		out.Tag, err = tags.Update(r.Context(), tx, scope.OwnerID, r.PathValue("id"), patch, h.d.NowMS())
		return err
	})
	if err != nil {
		return nil, err
	}
	return ok(out)
}

func (h handlers) deleteTag(r *http.Request, scope ledger.Scope, _ jsin.Body) (*httpapi.Response, error) {
	out := struct {
		OK       bool  `json:"ok"`
		Unlinked int64 `json:"unlinked"`
	}{OK: true}
	err := h.inTx(r.Context(), func(tx pgx.Tx) (err error) {
		out.Unlinked, err = tags.Delete(r.Context(), tx, scope.OwnerID, r.PathValue("id"))
		return err
	})
	if err != nil {
		return nil, err
	}
	return ok(out)
}
