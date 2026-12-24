package imports

import (
	"strings"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

// nameKey 是一個收支類型底下的分類名稱。
type nameKey struct{ kind, name string }

// lookup 用檔案裡的名稱找出分類與帳戶的 ID。
type lookup struct {
	categories map[nameKey]string // 名稱是「上層 > 名稱」或只有名稱
	parents    map[nameKey]string // 只有父分類
	accounts   map[string]string
}

// newLookup 只寫名稱時先找父分類，沒有才找第一個同名的子分類，匯出檔裡的父分類就是這樣寫。同名帳戶取最後一個。
// 名稱不看前後的空白，舊資料可能有，網頁讀取檔案時會去掉。
func newLookup(categories []dbq.ImportsCategoriesRow, accounts []dbq.ImportsAccountsRow) lookup {
	l := lookup{make(map[nameKey]string, 2*len(categories)), map[nameKey]string{}, make(map[string]string, len(accounts))}
	names := make(map[string]string, len(categories))
	for _, c := range categories {
		names[c.ID] = jsin.Trim(c.Name)
	}
	for _, c := range categories {
		c.Name = names[c.ID]
		k := nameKey{c.Type, c.Name}
		if _, child := names[c.ParentID]; !child && l.parents[k] == "" {
			l.parents[k], l.categories[k] = c.ID, c.ID
		}
	}
	for _, c := range categories {
		c.Name = names[c.ID]
		if parent, child := names[c.ParentID]; child {
			l.categories[nameKey{c.Type, parent + categorySeparator + c.Name}] = c.ID
			if k := (nameKey{c.Type, c.Name}); l.categories[k] == "" {
				l.categories[k] = c.ID
			}
		}
	}
	for _, a := range accounts {
		l.accounts[jsin.Trim(a.Name)] = a.ID
	}
	return l
}

// canonical 列出帳本的每個分類與帳戶對應匯入時會找到的那一個，同名的會是同一個。
func (l lookup) canonical(categories []dbq.ImportsCategoriesRow, accounts []dbq.ImportsAccountsRow) map[string]string {
	names, same := make(map[string]string, len(categories)), make(map[string]string, len(categories)+len(accounts))
	for _, c := range categories {
		names[c.ID] = jsin.Trim(c.Name)
	}
	for _, c := range categories {
		name := names[c.ID]
		if parent, child := names[c.ParentID]; child {
			name = parent + categorySeparator + name
		}
		same[c.ID] = l.categories[nameKey{c.Type, name}]
	}
	for _, a := range accounts {
		same[a.ID] = l.accounts[jsin.Trim(a.Name)]
	}
	return same
}

// category 找出收支類型相同的分類。other 是另一種類型的同名分類，舊資料可能掛在那裡。
func (l lookup) category(kind, name string) (id, other string) {
	if kind == "income" {
		return l.categories[nameKey{"income", name}], l.categories[nameKey{"expense", name}]
	}
	return l.categories[nameKey{"expense", name}], l.categories[nameKey{"income", name}]
}

const categorySeparator = " > "

// newCategories 收集自動建立的分類。
type newCategories struct {
	rows  []categoryRow
	names []string // 回應列出的名稱
	order int64
}

func (n *newCategories) add(kind, name, shown, parentID string) string {
	n.order++
	c := categoryRow{id: ids.New(), name: name, kind: kind, parentID: parentID, sortOrder: n.order, color: autoColors[len(n.rows)%len(autoColors)]}
	n.rows, n.names = append(n.rows, c), append(n.names, shown)
	return c.id
}

// create 建立檔案裡的分類並加進 l。「餐飲 > 午餐」會建立兩層，已經有的父分類直接沿用。
//
// 新建的子分類只能用完整的寫法找到。同一份檔案另外寫的「午餐」是父分類，不能掛到這個子分類。
func (n *newCategories) create(l lookup, kind, text string) {
	parent, name, _ := strings.Cut(text, categorySeparator)
	parent, name = jsin.Trim(parent), jsin.Trim(name)
	if parent == "" || name == "" {
		id := n.add(kind, text, text, "")
		l.parents[nameKey{kind, text}], l.categories[nameKey{kind, text}] = id, id
		return
	}
	top := nameKey{kind, parent}
	if l.parents[top] == "" {
		id := n.add(kind, parent, parent, "")
		l.parents[top], l.categories[top] = id, id
	}
	l.categories[nameKey{kind, text}] = n.add(kind, name, text, l.parents[top])
}
