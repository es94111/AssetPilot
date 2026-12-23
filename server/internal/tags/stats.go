package tags

import (
	"cmp"
	"context"
	"slices"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/dbq"
)

// StatLink 是一個「交易×標籤」，對應 TagStatLink。CategoryID 是 nil 代表沒有分類。
type StatLink struct {
	TxID       string  `json:"txId"`
	TagID      string  `json:"tagId"`
	Type       string  `json:"type"`
	Amount     float64 `json:"amount"`
	Month      string  `json:"month"`
	CategoryID *string `json:"categoryId"`
}

// Totals 是收支金額與筆數。
type Totals struct {
	Expense float64 `json:"expense"`
	Income  float64 `json:"income"`
	Count   int64   `json:"count"`
}

func (t *Totals) add(l StatLink) {
	if l.Type == "expense" {
		t.Expense += l.Amount
	} else {
		t.Income += l.Amount
	}
	t.Count++
}

// TagTotals 是一個標籤的小計。
type TagTotals struct {
	TagID string `json:"tagId"`
	Totals
}

// CrossTotals 是某個月份、某個分類的小計。
type CrossTotals struct {
	Month      string  `json:"month"`
	CategoryID *string `json:"categoryId"`
	Totals
}

// Stats 對應 TagStatsResult。Combined 與 Cross 每筆交易只計一次。
type Stats struct {
	PerTag   []TagTotals   `json:"perTag"`
	Combined Totals        `json:"combined"`
	Cross    []CrossTotals `json:"crossAnalysis"`
}

// Aggregate 對應 aggregateTagStats。links 已排除不列入統計與非收支的交易。
// 每個標籤的小計不受 mode 影響，合計只含符合 selected 與 mode 的交易。
func Aggregate(links []StatLink, selected []string, mode Mode) Stats {
	out := Stats{PerTag: []TagTotals{}, Cross: []CrossTotals{}}
	type entry struct {
		link StatLink
		tags map[string]bool
	}
	var transactions []*entry // 保留首次出現的順序，小數相加的結果才會和 Node 相同
	byTx, byTag := map[string]*entry{}, map[string]int{}
	for _, l := range links {
		if !Taggable(l.Type) {
			continue
		}
		if len(selected) == 0 || slices.Contains(selected, l.TagID) {
			i, ok := byTag[l.TagID]
			if !ok {
				i = len(out.PerTag)
				byTag[l.TagID] = i
				out.PerTag = append(out.PerTag, TagTotals{TagID: l.TagID})
			}
			out.PerTag[i].add(l)
		}
		e := byTx[l.TxID]
		if e == nil {
			e = &entry{l, map[string]bool{}}
			byTx[l.TxID] = e
			transactions = append(transactions, e)
		}
		e.tags[l.TagID] = true
	}
	type slot struct{ month, category string }
	cross := map[slot]int{}
	for _, e := range transactions {
		if !matches(e.tags, selected, mode) {
			continue
		}
		out.Combined.add(e.link)
		key := slot{month: e.link.Month}
		if e.link.CategoryID != nil {
			key.category = *e.link.CategoryID
		}
		i, ok := cross[key]
		if !ok {
			i = len(out.Cross)
			cross[key] = i
			out.Cross = append(out.Cross, CrossTotals{Month: e.link.Month, CategoryID: e.link.CategoryID})
		}
		out.Cross[i].add(e.link)
	}
	// 月份與識別碼只有數字和小寫字母，直接比字串就和 localeCompare 相同。沒有分類時 Node 比的是 "null"。
	slices.SortStableFunc(out.Cross, func(a, b CrossTotals) int {
		return cmp.Or(strings.Compare(a.Month, b.Month), strings.Compare(categoryKey(a), categoryKey(b)))
	})
	return out
}

func categoryKey(c CrossTotals) string {
	if c.CategoryID == nil {
		return "null"
	}
	return *c.CategoryID
}

func matches(tags map[string]bool, selected []string, mode Mode) bool {
	if len(selected) == 0 {
		return true
	}
	n := 0
	for _, id := range selected {
		if tags[id] {
			n++
		}
	}
	return n == len(selected) || mode != ModeAll && n > 0
}

func loadStatLinks(ctx context.Context, db dbq.DBTX, ownerID, from, to string) ([]StatLink, error) {
	rows, err := dbq.New(db).TagsStatLinks(ctx, dbq.TagsStatLinksParams{UserID: ownerID, DateFrom: from, DateTo: to})
	if err != nil {
		return nil, err
	}
	out := make([]StatLink, len(rows))
	for i, r := range rows {
		out[i] = StatLink{TxID: r.TxID, TagID: r.TagID, Type: r.Type, Amount: r.Amount, Month: r.Month}
		if r.CategoryID != "" {
			out[i].CategoryID = &r.CategoryID
		}
	}
	return out, nil
}
