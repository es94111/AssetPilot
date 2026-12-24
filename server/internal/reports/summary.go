package reports

import (
	"cmp"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"iter"
	"slices"
	"strconv"
)

// Buckets 是依名稱分組的結果，順序和 JavaScript 物件相同：像 "2026" 這樣的整數名稱
// 由小到大排在最前面，其餘依加入的先後。換算幣別時，捨入差額相同就依這個順序分配。
// 零值可以直接使用。
type Buckets[V any] struct {
	names  []string
	values map[string]V
}

// Set 加入或取代一組。取代時維持原本的位置。
func (b *Buckets[V]) Set(name string, v V) {
	if b.values == nil {
		b.values = map[string]V{}
	}
	if _, ok := b.values[name]; !ok {
		b.names = append(b.names, name)
	}
	b.values[name] = v
}

// Get 取得一組，沒有時第二個值是 false。
func (b Buckets[V]) Get(name string) (V, bool) { v, ok := b.values[name]; return v, ok }

// Len 是組數。
func (b Buckets[V]) Len() int { return len(b.names) }

// All 依 JavaScript 物件的順序列出每一組。
func (b Buckets[V]) All() iter.Seq2[string, V] {
	names := slices.Clone(b.names)
	slices.SortStableFunc(names, func(x, y string) int { return cmp.Compare(arrayIndex(x), arrayIndex(y)) })
	return func(yield func(string, V) bool) {
		for _, name := range names {
			if !yield(name, b.values[name]) {
				return
			}
		}
	}
}

const notIndex = 1<<32 - 1

// arrayIndex 是 JavaScript 的陣列索引（0 到 2³²−2，沒有多餘的 0），其他名稱一律是 notIndex。
func arrayIndex(s string) uint64 {
	n, err := strconv.ParseUint(s, 10, 32)
	if err != nil || strconv.FormatUint(n, 10) != s {
		return notIndex
	}
	return n
}

// MarshalJSONTo 依 All 的順序輸出成 JSON 物件。
func (b Buckets[V]) MarshalJSONTo(enc *jsontext.Encoder) error {
	if err := enc.WriteToken(jsontext.BeginObject); err != nil {
		return err
	}
	for name, v := range b.All() {
		if err := enc.WriteToken(jsontext.String(name)); err != nil {
			return err
		}
		if err := json.MarshalEncode(enc, v); err != nil {
			return err
		}
	}
	return enc.WriteToken(jsontext.EndObject)
}

// CategoryTotal 是一個分類名稱的合計。
type CategoryTotal struct {
	Total float64 `json:"total"`
	Color string  `json:"color"`
}

// Summary 對應 TransactionsSummaryResult，是一段期間的收支彙總。金額是台幣，
// 用 ConvertSummary 換成其他幣別。
type Summary struct {
	PeriodStart       string                 `json:"periodStart"`
	PeriodEnd         string                 `json:"periodEnd"`
	CatMap            Buckets[CategoryTotal] `json:"catMap"`
	CategoryBreakdown []CategoryNode         `json:"categoryBreakdown"`
	DailyMap          Buckets[float64]       `json:"dailyMap"`
	MonthlyMap        Buckets[float64]       `json:"monthlyMap"`
	Total             float64                `json:"total"`
}
