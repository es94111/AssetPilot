package imports

import (
	"context"
	"regexp"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
)

const defaultCategoryColor = "#6366f1"

var hexColor = regexp.MustCompile(`^#[0-9A-Fa-f]{6}$`)

type categoryRow struct {
	idx                 int
	kind, name, parent  string
	id, color, parentID string
	sortOrder           int64
}

// categoryKey 是同名判斷，和站內新增相同：不同父分類底下可以有同名的子分類。
type categoryKey struct{ kind, parentID, name string }

// importCategories 對應 POST /api/categories/import。先寫完所有父分類，再處理子分類。
func importCategories(ctx context.Context, tx pgx.Tx, j *job) (result, error) {
	if err := store.LockOwner(ctx, tx, "categories", j.ownerID); err != nil {
		return result{}, err
	}
	q := dbq.New(tx)
	existing, err := q.ImportsCategories(ctx, j.ownerID)
	if err != nil {
		return result{}, err
	}
	byKey, known := make(map[categoryKey]string, len(existing)), make(map[string]bool, len(existing))
	for _, c := range existing {
		known[c.ID] = true
	}
	for _, c := range existing {
		if !known[c.ParentID] {
			c.ParentID = "" // 上層已經不在，匯出時也沒有上層
		}
		byKey[categoryKey{c.Type, c.ParentID, jsin.Trim(c.Name)}] = c.ID
	}
	var bad rejected
	parents, children, err := parseCategories(j.rows, &bad)
	if err != nil {
		return result{}, err
	}

	j.stage = PhaseWriting
	order, err := q.ImportsCategoryMaxOrder(ctx, j.ownerID)
	if err != nil {
		return result{}, err
	}
	var rows []categoryRow
	add := func(c categoryRow) {
		k := categoryKey{c.kind, c.parentID, c.name}
		if byKey[k] != "" {
			bad.skipped++
			return
		}
		order++
		c.id, c.sortOrder = ids.New(), order
		byKey[k] = c.id
		rows = append(rows, c)
	}
	for _, c := range parents {
		add(c)
	}
	for _, c := range children {
		if c.parentID = byKey[categoryKey{c.kind, "", c.parent}]; c.parentID == "" {
			bad.add(c.idx, "找不到上層分類「"+c.parent+"」")
			continue
		}
		add(c)
	}
	err = j.inBatches(len(rows), func(lo, hi int) error { return insertCategories(ctx, q, j.ownerID, rows[lo:hi]) })
	return simpleResult(len(j.rows), len(rows), &bad), err
}

func insertCategories(ctx context.Context, q *dbq.Queries, ownerID string, rows []categoryRow) error {
	return q.ImportsInsertCategories(ctx, dbq.ImportsInsertCategoriesParams{
		UserID:     ownerID,
		Ids:        column(rows, func(c categoryRow) string { return c.id }),
		Names:      column(rows, func(c categoryRow) string { return c.name }),
		Types:      column(rows, func(c categoryRow) string { return c.kind }),
		Colors:     column(rows, func(c categoryRow) string { return c.color }),
		ParentIds:  column(rows, func(c categoryRow) string { return c.parentID }),
		SortOrders: column(rows, func(c categoryRow) int64 { return c.sortOrder }),
	})
}

func parseCategories(rows []any, bad *rejected) (parents, children []categoryRow, err error) {
	for i, row := range rows {
		if row == nil {
			return nil, nil, nullRowError{"type"}
		}
		rawKind, kind := cell(row, "type", "類型"), ""
		switch rawKind {
		case "收入", "income":
			kind = "income"
		case "支出", "expense":
			kind = "expense"
		}
		c := categoryRow{
			idx: i, kind: kind,
			name:   jsin.Trim(jsin.Text(cell(row, "name", "分類名稱"))),
			parent: jsin.Trim(jsin.Text(cell(row, "parent", "上層分類"))),
			color:  textOr(cell(row, "color", "顏色"), defaultCategoryColor),
		}
		switch {
		case kind == "":
			bad.add(i, "未知類型「"+jsin.Text(rawKind)+"」")
		case c.name == "":
			bad.add(i, "分類名稱為空")
		case !hexColor.MatchString(c.color):
			bad.add(i, "顏色格式必須為 #RRGGBB")
		case c.parent != "":
			children = append(children, c)
		default:
			parents = append(parents, c)
		}
	}
	return parents, children, nil
}
