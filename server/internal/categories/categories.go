// Package categories 管理收支分類，對應 lib/categoryWriteCore.ts 與 app/api/categories。
//
// 會寫入的函式都接受呼叫端的交易，並且自己取得需要的鎖。同一個交易還要其他鎖時，
// 照共用順序在呼叫前後取得：accounts → categories → recurring → transactions → stocks → expense-invoices。
// Delete 會取得 categories、transactions 和 expense-invoices，Update 會取得 categories 和 expense-invoices。
package categories

import (
	"context"
	"errors"
	"net/http"
	"regexp"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// Category 對應 CategoryRecord，也是公開 API 的格式。ParentID 是 nil 代表父分類。
type Category struct {
	ID        string  `json:"id"`
	Name      string  `json:"name"`
	Type      string  `json:"type"`
	Color     string  `json:"color"`
	IsDefault bool    `json:"isDefault"`
	SortOrder int64   `json:"sortOrder"`
	ParentID  *string `json:"parentId"`
}

func newCategory(r dbq.CategoriesGetRow) Category {
	c := Category{ID: r.ID, Name: r.Name, Type: r.Type, Color: "null", IsDefault: r.IsDefault != nil && *r.IsDefault == 1}
	if r.Color != nil { // Node 的 String(null) 是 "null"
		c.Color = *r.Color
	}
	if r.SortOrder != nil {
		c.SortOrder = *r.SortOrder
	}
	if deref(r.ParentID) != "" {
		c.ParentID = r.ParentID
	}
	return c
}

func deref(s *string) string {
	if s == nil {
		return ""
	}
	return *s
}

type writeError struct {
	Error string `json:"error"`
	Code  string `json:"code,omitzero"`
	Field string `json:"field,omitzero"`
}

func reject(status int, message, code, field string) error {
	return httpapi.RejectBody(status, writeError{message, code, field})
}

func invalid(field, message string) error {
	return reject(http.StatusBadRequest, message, "ValidationError", field)
}

func notFound() error {
	return reject(http.StatusNotFound, "分類不存在或無權限", "NotFound", "")
}

// List 依排序列出全部分類，格式與公開 API 的 GET /api/v1/categories 相同。
func List(ctx context.Context, db dbq.DBTX, ownerID string) ([]Category, error) {
	rows, err := dbq.New(db).CategoriesList(ctx, ownerID)
	if err != nil {
		return nil, err
	}
	out := make([]Category, len(rows))
	for i, r := range rows {
		out[i] = newCategory(dbq.CategoriesGetRow(r))
	}
	return out, nil
}

// Get 對應 getCategory。找不到時回傳 404 的 httpapi.RejectError。
func Get(ctx context.Context, db dbq.DBTX, ownerID, id string) (Category, error) {
	r, err := dbq.New(db).CategoriesGet(ctx, dbq.CategoriesGetParams{ID: id, UserID: ownerID})
	if errors.Is(err, pgx.ErrNoRows) {
		return Category{}, notFound()
	}
	if err != nil {
		return Category{}, err
	}
	return newCategory(r), nil
}

type fields struct {
	name, kind, color, parentID string
}

func readName(v any) string {
	s, _ := v.(string)
	return jsin.Trim(s)
}

func readParent(v any) string {
	if v == nil {
		return ""
	}
	return jsin.Text(v)
}

var colorPattern = regexp.MustCompile(`^#[0-9A-Fa-f]{6}$`)

func read(body jsin.Body) fields {
	kind, _ := body["type"].(string)
	color, _ := body["color"].(string)
	return fields{name: readName(body["name"]), kind: kind, color: color, parentID: readParent(body["parentId"])}
}

// validate 對應 validateCategoryFields。selfID 是正在修改的分類，新增時是空字串。
// 要先取得 categories 鎖，名稱才不會在檢查後被別人用掉。
func (f fields) validate(ctx context.Context, tx pgx.Tx, ownerID, selfID string) error {
	switch {
	case f.name == "":
		return invalid("name", "分類名稱不可為空")
	case f.kind != "income" && f.kind != "expense":
		return invalid("type", "分類類型不正確")
	case !colorPattern.MatchString(f.color):
		return invalid("color", "顏色格式不正確")
	case selfID != "" && selfID == f.parentID:
		return invalid("parentId", "分類不可設為自己的父分類")
	}
	q := dbq.New(tx)
	if selfID != "" {
		children, err := q.CategoriesChildren(ctx, dbq.CategoriesChildrenParams{UserID: ownerID, ParentID: selfID})
		if err != nil {
			return err
		}
		if len(children) > 0 && f.parentID != "" {
			return invalid("parentId", "已有子分類的分類不可再設為子分類")
		}
		for _, child := range children {
			if child.Type != f.kind {
				return invalid("type", "子分類類型必須與父分類相同")
			}
		}
	}
	duplicate := "同類型下父分類名稱不可重複"
	if f.parentID != "" {
		parent, err := q.CategoriesGet(ctx, dbq.CategoriesGetParams{ID: f.parentID, UserID: ownerID})
		switch {
		case errors.Is(err, pgx.ErrNoRows):
			return invalid("parentId", "父分類不存在")
		case err != nil:
			return err
		case deref(parent.ParentID) != "":
			return invalid("parentId", "不可在子分類底下再新增子分類")
		case parent.Type != f.kind:
			return invalid("type", "子分類類型必須與父分類相同")
		}
		duplicate = "同父分類下名稱不可重複"
	}
	taken, err := q.CategoriesNameTaken(ctx, dbq.CategoriesNameTakenParams{
		UserID: ownerID, Name: f.name, ExceptID: selfID, ParentID: f.parentID, Type: f.kind,
	})
	if err != nil {
		return err
	}
	if taken {
		return invalid("name", duplicate)
	}
	return nil
}

// Create 對應 createCategory。輸入不合規則時回傳 httpapi.RejectError。
func Create(ctx context.Context, tx pgx.Tx, ownerID string, body jsin.Body) (Category, error) {
	if err := store.LockOwner(ctx, tx, "categories", ownerID); err != nil {
		return Category{}, err
	}
	f := read(body)
	if err := f.validate(ctx, tx, ownerID, ""); err != nil {
		return Category{}, err
	}
	id := ids.New()
	if err := dbq.New(tx).CategoriesInsert(ctx, dbq.CategoriesInsertParams{
		ID: id, UserID: ownerID, Name: f.name, Type: f.kind, Color: f.color, ParentID: f.parentID,
	}); err != nil {
		return Category{}, err
	}
	return Get(ctx, tx, ownerID, id)
}

// Update 對應 updateCategory。partial 為 true（公開 API 的 PATCH）時，沒有提供的欄位沿用現值；
// false（站內 PUT）時每個欄位都要提供，沒有 parentId 視為父分類。
func Update(ctx context.Context, tx pgx.Tx, ownerID, id string, body jsin.Body, partial bool) (Category, error) {
	for _, domain := range []string{"categories", "expense-invoices"} {
		if err := store.LockOwner(ctx, tx, domain, ownerID); err != nil {
			return Category{}, err
		}
	}
	old, err := Get(ctx, tx, ownerID, id)
	if err != nil {
		return Category{}, err
	}
	f := read(body)
	if partial {
		if _, ok := body["name"]; !ok {
			f.name = old.Name
		}
		if _, ok := body["type"]; !ok {
			f.kind = old.Type
		}
		if _, ok := body["color"]; !ok {
			f.color = old.Color
		}
		if _, ok := body["parentId"]; !ok {
			f.parentID = deref(old.ParentID)
		}
	}
	if err := f.validate(ctx, tx, ownerID, id); err != nil {
		return Category{}, err
	}
	q := dbq.New(tx)
	if err := q.CategoriesUpdate(ctx, dbq.CategoriesUpdateParams{
		ID: id, UserID: ownerID, Name: f.name, Type: f.kind, Color: f.color, ParentID: f.parentID,
	}); err != nil {
		return Category{}, err
	}
	if old.Type == "expense" && f.kind == "income" { // 發票品項只能用支出分類
		if err := q.CategoriesClearInvoiceItems(ctx, dbq.CategoriesClearInvoiceItemsParams{UserID: ownerID, CategoryID: id}); err != nil {
			return Category{}, err
		}
	}
	return Get(ctx, tx, ownerID, id)
}

// Delete 對應 deleteCategory：連同子分類一起刪除，回傳刪除的 ID，自己排在第一個。
// 自己或子分類已有交易時拒絕。
func Delete(ctx context.Context, tx pgx.Tx, ownerID, id string) ([]string, error) {
	// transactions 擋住正在新增的交易，否則檢查完才存進來的交易會指向已刪除的分類。
	// 刪除分類時資料庫會清掉發票品項的分類，所以也要 expense-invoices。
	for _, domain := range []string{"categories", "transactions", "expense-invoices"} {
		if err := store.LockOwner(ctx, tx, domain, ownerID); err != nil {
			return nil, err
		}
	}
	if _, err := Get(ctx, tx, ownerID, id); err != nil {
		return nil, err
	}
	q := dbq.New(tx)
	used, err := q.CategoriesUsed(ctx, dbq.CategoriesUsedParams{UserID: ownerID, CategoryIds: []string{id}})
	if err != nil {
		return nil, err
	}
	if used {
		return nil, httpapi.Reject(http.StatusBadRequest, "此子分類已有交易紀錄，不可刪除")
	}
	children, err := q.CategoriesChildren(ctx, dbq.CategoriesChildrenParams{UserID: ownerID, ParentID: id})
	if err != nil {
		return nil, err
	}
	deleted := []string{id}
	for _, child := range children {
		deleted = append(deleted, child.ID)
	}
	used, err = q.CategoriesUsed(ctx, dbq.CategoriesUsedParams{UserID: ownerID, CategoryIds: deleted[1:]})
	if err != nil {
		return nil, err
	}
	if used {
		return nil, httpapi.Reject(http.StatusBadRequest, "子分類已有交易紀錄，父分類不可刪除")
	}
	return deleted, q.CategoriesDelete(ctx, dbq.CategoriesDeleteParams{UserID: ownerID, Ids: deleted})
}
