package reports

import (
	"cmp"
	"slices"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
)

// CategoryRow 對應 DashboardCategoryAggregateRow。兩個 ID 與金額接收 JSON
// 解碼後的字串、數字（float64）或 null，與 Node 版相同。
type CategoryRow struct {
	CategoryID  any    `json:"category_id"`
	Name        string `json:"cat_name"`
	Color       string `json:"cat_color"`
	ParentID    any    `json:"cat_parent_id"`
	ParentName  string `json:"cat_parent_name"`
	ParentColor string `json:"cat_parent_color"`
	Amount      any    `json:"amount"`
}

type CategoryNode struct {
	CategoryID   *string `json:"categoryId"`
	Name         string  `json:"name"`
	Color        string  `json:"color"`
	ParentID     string  `json:"parentId"`
	ParentName   string  `json:"parentName"`
	ParentColor  string  `json:"parentColor"`
	Total        float64 `json:"total"`
	IsOtherGroup bool    `json:"isOtherGroup"`
}

type category struct {
	id, name, color string
	total           apd.Decimal
}

type parentCategory struct {
	category
	children []*category
	byID     map[string]*category
	direct   apd.Decimal
}

// BuildCategoryAggregateNodes 對應 lib/dashboardHelpers.ts 的同名彙整。
// 用 map 查找，用切片保留首次出現的順序和名稱，金額相同時維持原順序。
func BuildCategoryAggregateNodes(rows []CategoryRow) ([]CategoryNode, error) {
	parents := make([]*parentCategory, 0)
	byID := make(map[string]*parentCategory)
	c := apd.MakeErrDecimal(money.Default)
	for _, row := range rows {
		amount, _, err := apd.NewFromString(jsin.String(row.Amount))
		if err != nil || amount.Form != apd.Finite || amount.Sign() <= 0 {
			continue
		}
		id := jsin.String(row.CategoryID)
		name := cmp.Or(row.Name, "未分類")
		color := cmp.Or(row.Color, "#94a3b8")
		parentID := jsin.String(row.ParentID)
		key := cmp.Or(parentID, id, "__uncategorized__")
		p := byID[key]
		if p == nil {
			p = &parentCategory{category: category{id: key, name: name, color: color}, byID: make(map[string]*category)}
			if parentID != "" {
				p.name = cmp.Or(row.ParentName, "未分類")
				p.color = cmp.Or(row.ParentColor, color)
			}
			parents = append(parents, p)
			byID[key] = p
		}
		c.Add(&p.total, &p.total, amount)
		if parentID == "" {
			c.Add(&p.direct, &p.direct, amount)
			continue
		}
		childKey := cmp.Or(id, "name:"+name)
		child := p.byID[childKey]
		if child == nil {
			child = &category{id: id, name: name, color: color}
			p.children = append(p.children, child)
			p.byID[childKey] = child
		}
		c.Add(&child.total, &child.total, amount)
	}
	if err := c.Err(); err != nil {
		return nil, err
	}

	slices.SortStableFunc(parents, func(a, b *parentCategory) int { return b.total.Cmp(&a.total) })
	nodes := make([]CategoryNode, 0, len(rows))
	for _, p := range parents {
		slices.SortStableFunc(p.children, func(a, b *category) int { return b.total.Cmp(&a.total) })
		for _, child := range p.children {
			total, err := child.total.Float64()
			if err != nil {
				return nil, err
			}
			nodes = append(nodes, CategoryNode{
				CategoryID: &child.id, Name: child.name, Color: child.color, Total: total,
				ParentID: p.id, ParentName: p.name, ParentColor: p.color,
			})
		}
		// 直接計在父分類的支出固定在子分類之後，categoryId 為 null。
		if p.direct.Sign() > 0 {
			total, err := p.direct.Float64()
			if err != nil {
				return nil, err
			}
			nodes = append(nodes, CategoryNode{
				Name: "（其他）", Color: p.color, Total: total, IsOtherGroup: true,
				ParentID: p.id, ParentName: p.name, ParentColor: p.color,
			})
		}
	}
	return nodes, nil
}
