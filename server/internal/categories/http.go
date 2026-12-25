package categories

import (
	"math"
	"net/http"
	"regexp"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/userdefaults"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const maxBody = 10 << 20

type handlers struct{ d *core.Deps }

// Register 登記 /api/categories，屬於 categories 群組。
func Register(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d}
	rt.API("categories", "GET /api/categories", d.Access.User(h.list))
	rt.API("categories", "POST /api/categories", d.Access.LedgerWrite(h.create))
	rt.API("categories", "GET /api/categories/{id}", d.Access.User(h.get))
	rt.API("categories", "PUT /api/categories/{id}", d.Access.LedgerWrite(h.update))
	rt.API("categories", "DELETE /api/categories/{id}", d.Access.LedgerWrite(h.remove))
	rt.API("categories", "POST /api/categories/reorder", d.Access.LedgerWrite(h.reorder))
	rt.API("categories", "POST /api/categories/restore-defaults", d.Access.LedgerWrite(h.restoreDefaults))

	apitoken.BindLedger(rt, d, "POST /api/categories/restore-defaults", h.restoreDefaults, apitoken.BatchWrite, apitoken.CategoriesWrite)
	apitoken.BindLedger(rt, d, "GET /api/categories/{id}", h.get, apitoken.ActivityRead, apitoken.CategoriesRead)
	apitoken.BindLedger(rt, d, "POST /api/categories/reorder", h.reorder, apitoken.ActivityWrite, apitoken.CategoriesWrite)
}

// siteCategory 是站內 API 的格式：父分類的 parentId 是空字串，不是 null。
// 清單照資料庫原值輸出顏色與排序，所以可能是 null。
type siteCategory struct {
	ID        string  `json:"id"`
	Name      string  `json:"name"`
	Type      string  `json:"type"`
	Color     *string `json:"color"`
	IsDefault bool    `json:"isDefault"`
	SortOrder *int64  `json:"sortOrder"`
	ParentID  string  `json:"parentId"`
}

// usedCategory 只在 usage=1 時使用。兩個數字都不含子分類，由畫面自己加總。
type usedCategory struct {
	siteCategory
	UsedCount    int64 `json:"usedCount"`
	UsedThisYear int64 `json:"usedThisYear"`
}

func (h handlers) list(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	if r.URL.Query().Get("usage") == "1" {
		return h.listUsed(r, id)
	}
	rows, err := dbq.New(h.d.Store.Pool).CategoriesList(r.Context(), id.OwnerID)
	if err != nil {
		return nil, err
	}
	out := make([]siteCategory, len(rows))
	for i, c := range rows {
		out[i] = siteCategory{c.ID, c.Name, c.Type, c.Color, c.IsDefault != nil && *c.IsDefault != 0, c.SortOrder, deref(c.ParentID)}
	}
	return httpapi.JSON(http.StatusOK, out)
}

// listUsed 的今年照帳本的時區，範圍和交易頁的日期篩選相同，點過去看到的筆數才會一樣。
func (h handlers) listUsed(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	today, err := usertime.Today(h.d.Now(), id.Timezone)
	if err != nil {
		return nil, err
	}
	year := today[:4]
	rows, err := dbq.New(h.d.Store.Pool).CategoriesListUsed(r.Context(), dbq.CategoriesListUsedParams{
		UserID: id.OwnerID, DateFrom: year + "-01-01", DateTo: year + "-12-31",
	})
	if err != nil {
		return nil, err
	}
	out := make([]usedCategory, len(rows))
	for i, c := range rows {
		out[i] = usedCategory{
			siteCategory{c.ID, c.Name, c.Type, c.Color, c.IsDefault != nil && *c.IsDefault != 0, c.SortOrder, deref(c.ParentID)},
			c.UsedCount, c.UsedThisYear,
		}
	}
	return httpapi.JSON(http.StatusOK, out)
}

func (h handlers) get(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	c, err := Get(r.Context(), h.d.Store.Pool, id.OwnerID, r.PathValue("id"))
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, siteCategory{c.ID, c.Name, c.Type, &c.Color, c.IsDefault, &c.SortOrder, deref(c.ParentID)})
}

func (h handlers) create(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	var c Category
	err := h.d.Store.InTx(r.Context(), func(tx pgx.Tx) error {
		var err error
		c, err = Create(r.Context(), tx, id.OwnerID, body)
		return err
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		ID string `json:"id"`
	}{c.ID})
}

func (h handlers) update(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body, categoryID := jsin.Read(r.Body, maxBody), r.PathValue("id")
	err := h.d.Store.InTx(r.Context(), func(tx pgx.Tx) error {
		_, err := Update(r.Context(), tx, id.OwnerID, categoryID, body, false)
		return err
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		OK bool   `json:"ok"`
		ID string `json:"id"`
	}{true, categoryID})
}

func (h handlers) remove(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	var deleted []string
	err := h.d.Store.InTx(r.Context(), func(tx pgx.Tx) error {
		var err error
		deleted, err = Delete(r.Context(), tx, id.OwnerID, r.PathValue("id"))
		return err
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		OK         bool     `json:"ok"`
		DeletedIDs []string `json:"deletedIds"`
	}{true, deleted})
}

// JavaScript 的 . 不含換行、U+2028 與 U+2029。
var scopePattern = regexp.MustCompile(`^(parents:(expense|income)|children:[^\n\r\x{2028}\x{2029}]+)$`)

func (h handlers) reorder(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	scope, _ := body["scope"].(string)
	if !scopePattern.MatchString(scope) {
		return nil, httpapi.Reject(http.StatusBadRequest, "scope 不合法")
	}
	items, _ := body["items"].([]any)
	if len(items) == 0 {
		return nil, httpapi.Reject(http.StatusBadRequest, "items 不可為空")
	}
	order := dbq.CategoriesSetOrderParams{UserID: id.OwnerID}
	valid := true
	for _, item := range items {
		fields, _ := item.(map[string]any)
		if !jsin.Truthy(fields["id"]) || jsin.Text(fields["id"]) == "" {
			return nil, httpapi.Reject(http.StatusBadRequest, "item.id 不可為空")
		}
		position := 0.0
		if raw, ok := fields["sortOrder"]; ok {
			if position = jsin.Number(raw); math.IsNaN(position) {
				position = 0
			}
		}
		valid = valid && position == math.Trunc(position) && math.Abs(position) < 1<<63
		order.Ids = append(order.Ids, jsin.Text(fields["id"]))
		if valid {
			order.SortOrders = append(order.SortOrders, int64(position))
		}
	}
	err := h.d.Store.InTx(r.Context(), func(tx pgx.Tx) error {
		if err := store.LockOwner(r.Context(), tx, "categories", id.OwnerID); err != nil {
			return err
		}
		if err := checkScope(r, tx, id.OwnerID, scope, order.Ids); err != nil {
			return err
		}
		if !valid { // 小數或過大的數字存不進整數欄位，Node 要到寫入時才發現而回 500
			return httpapi.Reject(http.StatusBadRequest, "sortOrder 必須為整數")
		}
		return dbq.New(tx).CategoriesSetOrder(r.Context(), order)
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		OK      bool `json:"ok"`
		Updated int  `json:"updated"`
	}{true, len(items)})
}

// checkScope 確認要排序的分類都在同一層、同一種收支類型。
func checkScope(r *http.Request, tx pgx.Tx, ownerID, scope string, ids []string) error {
	q := dbq.New(tx)
	rows, err := q.CategoriesByIDs(r.Context(), dbq.CategoriesByIDsParams{UserID: ownerID, Ids: ids})
	if err != nil {
		return err
	}
	if len(rows) != len(ids) { // 重複的 ID 也在這裡拒絕
		return httpapi.Reject(http.StatusBadRequest, "部分分類不存在或無權限")
	}
	parentID, isChildren := strings.CutPrefix(scope, "children:")
	kind := strings.TrimPrefix(scope, "parents:")
	if isChildren {
		parents, err := q.CategoriesByIDs(r.Context(), dbq.CategoriesByIDsParams{UserID: ownerID, Ids: []string{parentID}})
		switch {
		case err != nil:
			return err
		case len(parents) == 0:
			return httpapi.Reject(http.StatusBadRequest, "父分類不存在")
		case deref(parents[0].ParentID) != "":
			return httpapi.Reject(http.StatusBadRequest, "scope 對應的父分類不合法")
		}
		kind = parents[0].Type
	} else {
		parentID = ""
	}
	for _, row := range rows {
		if deref(row.ParentID) != parentID {
			return httpapi.Reject(http.StatusBadRequest, "所有分類必須屬於同一 scope（不可跨層）")
		}
		if row.Type != kind {
			return httpapi.Reject(http.StatusBadRequest, "所有分類必須屬於同一 type")
		}
	}
	return nil
}

func (h handlers) restoreDefaults(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	var restored int
	err := h.d.Store.InTx(r.Context(), func(tx pgx.Tx) error {
		if err := store.LockOwner(r.Context(), tx, "categories", id.OwnerID); err != nil {
			return err
		}
		if err := dbq.New(tx).CategoriesForgetDeletedDefaults(r.Context(), id.OwnerID); err != nil {
			return err
		}
		var err error
		restored, err = userdefaults.Backfill(r.Context(), tx, id.OwnerID)
		return err
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		OK       bool `json:"ok"`
		Restored int  `json:"restored"`
	}{true, restored})
}
