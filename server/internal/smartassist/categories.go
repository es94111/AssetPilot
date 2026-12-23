package smartassist

import (
	"cmp"
	"context"
	"slices"
	"time"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const (
	minScore       = 0.2 // 低於這個分數不提示
	maxCategories  = 3
	fullScoreCount = 3 // 相符的紀錄要有這麼多筆，才能得到完整分數
)

// categorySuggestion 是一個分類建議。Confidence 只代表提示強度，不是正確機率。
type categorySuggestion struct {
	CategoryID   string  `json:"categoryId"`
	CategoryName string  `json:"categoryName"`
	ParentName   *string `json:"parentName"`
	Confidence   float64 `json:"confidence"`
	MatchedCount int     `json:"matchedCount"`
}

// pastNote 是一筆已分類的歷史交易。
type pastNote struct {
	categoryID string
	date       string
	tokens     []string
}

// scorer 用同一份候選分類替一筆或多筆摘要計分，不能同時給多個 goroutine 使用。
type scorer struct {
	categories map[string]dbq.SmartassistCategoriesRow
	decay      decay
	// loadRanks 查出名稱的排序順位，只有同分時才需要。
	loadRanks func(names []string) (map[string]int64, error)
	ranks     map[string]int64
}

// newScorer 對應 listCategorySuggestionCandidates，候選只有子分類。
func newScorer(ctx context.Context, db dbq.DBTX, ownerID, typ string) (*scorer, error) {
	rows, err := dbq.New(db).SmartassistCategories(ctx, dbq.SmartassistCategoriesParams{UserID: ownerID, Type: typ})
	if err != nil {
		return nil, err
	}
	s := &scorer{categories: map[string]dbq.SmartassistCategoriesRow{}, decay: decay{}, loadRanks: nameRanks(ctx, db)}
	for _, row := range rows {
		s.categories[row.ID] = row
	}
	return s, nil
}

func nameRanks(ctx context.Context, db dbq.DBTX) func([]string) (map[string]int64, error) {
	return func(names []string) (map[string]int64, error) {
		rows, err := dbq.New(db).SmartassistNameRanks(ctx, names)
		ranks := make(map[string]int64, len(rows))
		for _, row := range rows {
			ranks[row.Name] = row.Rank
		}
		return ranks, err
	}
}

type score struct {
	id, name string
	value    float64
	matched  int

	weighted, weights float64
}

// suggest 對應 suggestCategories。只有摘要和歷史紀錄有共同詞彙時才會有建議。
func (s *scorer) suggest(note, today string, history []pastNote) ([]categorySuggestion, error) {
	query := map[string]bool{}
	for _, token := range tokenize(note) {
		query[token] = true
	}
	var scores []*score // 保留第一次出現的順序，名稱視為相同時以它為準
	byID := map[string]*score{}
	total := 0
	for _, past := range history {
		category, ok := s.categories[past.categoryID]
		if !ok {
			continue
		}
		like := similarity(query, past.tokens)
		if like == 0 {
			continue
		}
		current := byID[past.categoryID]
		if current == nil {
			current = &score{id: category.ID, name: category.Name}
			byID[past.categoryID] = current
			scores = append(scores, current)
		}
		weight := s.decay.weight(past.date, today)
		// float64(...) 不能省略，原因見 money.Round2。
		current.weighted += float64(like * weight)
		current.weights += weight
		current.matched++
		total++
	}
	for _, c := range scores {
		average := 0.0
		if c.weights > 0 {
			average = c.weighted / c.weights
		}
		share := float64(c.matched) / float64(total)
		evidence := min(1, float64(c.matched)/fullScoreCount)
		c.value = (float64(0.8*average) + float64(0.2*share)) * evidence
	}
	scores = slices.DeleteFunc(scores, func(c *score) bool { return c.value < minScore })
	if err := s.rank(scores); err != nil {
		return nil, err
	}
	out := []categorySuggestion{}
	for _, c := range scores[:min(len(scores), maxCategories)] {
		parent := s.categories[c.id].ParentName
		if parent != nil && *parent == "" {
			parent = nil
		}
		out = append(out, categorySuggestion{c.id, c.name, parent, money.Round2(min(1, c.value)), c.matched})
	}
	return out, nil
}

// rank 依分數由高到低排序，同分依名稱，名稱完全相同才依 ID。
func (s *scorer) rank(scores []*score) error {
	names := map[float64]string{}
	for _, c := range scores {
		if name, ok := names[c.value]; ok && name != c.name && s.ranks == nil {
			all := make([]string, 0, len(s.categories))
			for _, category := range s.categories {
				all = append(all, category.Name)
			}
			var err error
			if s.ranks, err = s.loadRanks(all); err != nil {
				return err
			}
		}
		names[c.value] = c.name
	}
	slices.SortStableFunc(scores, func(a, b *score) int {
		if a.value != b.value {
			return cmp.Compare(b.value, a.value)
		}
		if a.name != b.name {
			return cmp.Compare(s.ranks[a.name], s.ranks[b.name])
		}
		return cmp.Compare(a.id, b.id)
	})
	return nil
}

// categorySuggestions 對應 getCategorySuggestions，不檢查開關。
func categorySuggestions(ctx context.Context, db dbq.DBTX, ownerID, timezone string, now time.Time, typ, note string) ([]categorySuggestion, error) {
	if note = jsin.Trim(note); note == "" {
		return nil, nil
	}
	rows, err := dbq.New(db).SmartassistNotes(ctx, dbq.SmartassistNotesParams{UserID: ownerID, Type: typ})
	if err != nil || len(rows) == 0 {
		return nil, err
	}
	history := make([]pastNote, len(rows))
	for i, row := range rows {
		history[i] = pastNote{deref(row.CategoryID), row.Date, tokenize(deref(row.Note))}
	}
	s, err := newScorer(ctx, db, ownerID, typ)
	if err != nil {
		return nil, err
	}
	today, err := usertime.Today(now, cmp.Or(timezone, usertime.Taipei))
	if err != nil {
		return nil, err
	}
	return s.suggest(note, today, history)
}

func deref(s *string) string {
	if s == nil {
		return ""
	}
	return *s
}
