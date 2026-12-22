package store_test

import (
	"cmp"
	"encoding/json/v2"
	"maps"
	"os"
	"slices"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/store"
)

type category struct {
	ID, Name string
}

type collationCase struct {
	Scenario, Locale string
	Input, Out       []string
	Suggestion       *struct {
		Request struct {
			Categories []category
			Limit      int
		}
		IDs []string
	}
}

// Compare ordering only. No production query or category scoring is changed.
// Each locale is one round trip, not one query per comparison.
func TestNodeCollation(t *testing.T) {
	data, err := os.ReadFile("../../testdata/golden/collate.json")
	if err != nil {
		t.Fatal(err)
	}
	var cases []collationCase
	if err := json.Unmarshal(data, &cases, json.MatchCaseInsensitiveNames(true)); err != nil {
		t.Fatal(err)
	}
	collations := map[string]string{
		"zh-Hant": "zh-Hant-x-icu", "zh-TW": "zh-Hant-TW-x-icu",
		"zh-Hans": "zh-Hans-x-icu", "en-US": "en-US-x-icu",
	}
	labels := make(map[string]map[string]int64)
	for _, c := range cases {
		if collations[c.Locale] == "" || len(c.Input) == 0 {
			t.Fatalf("invalid collation input for %q", c.Locale)
		}
		if labels[c.Locale] == nil {
			labels[c.Locale] = make(map[string]int64)
		}
		for _, name := range c.Input {
			labels[c.Locale][name] = 0
		}
	}
	if len(cases) < 2000 || len(labels) != len(collations) {
		t.Fatalf("incomplete reference: %d cases, %d locales", len(cases), len(labels))
	}
	s := open(t)
	for locale, names := range labels {
		loadRanks(t, s, collations[locale], names)
	}
	suggestions := 0
	for i, c := range cases {
		rank := labels[c.Locale]
		got := slices.Clone(c.Input)
		slices.SortStableFunc(got, func(a, b string) int { return cmp.Compare(rank[a], rank[b]) })
		if !slices.Equal(got, c.Out) {
			t.Fatalf("case %d %s %s: got %q, want %q", i, c.Locale, c.Scenario, got, c.Out)
		}
		if c.Suggestion == nil {
			continue
		}
		suggestions++
		req := c.Suggestion.Request
		for _, cat := range req.Categories {
			if rank[cat.Name] == 0 {
				t.Fatalf("%s: missing rank for %q", c.Scenario, cat.Name)
			}
		}
		// suggestCategories breaks ties by ID only for identical names.
		// Different spellings with equal weights keep their insertion order.
		slices.SortStableFunc(req.Categories, func(a, b category) int {
			if a.Name == b.Name {
				return cmp.Compare(a.ID, b.ID)
			}
			return cmp.Compare(rank[a.Name], rank[b.Name])
		})
		if req.Limit < 1 || req.Limit > len(req.Categories) {
			t.Fatalf("%s: invalid limit", c.Scenario)
		}
		ids := make([]string, req.Limit)
		for j, cat := range req.Categories[:req.Limit] {
			ids[j] = cat.ID
		}
		if !slices.Equal(ids, c.Suggestion.IDs) {
			t.Fatalf("%s: got IDs %q, want %q", c.Scenario, ids, c.Suggestion.IDs)
		}
	}
	if suggestions != 12 {
		t.Fatalf("expected 12 equal-score cases, got %d", suggestions)
	}
	t.Logf("verified %d orders and %d equal-score suggestions", len(cases), suggestions)
}

func loadRanks(t *testing.T, s *store.Store, collation string, ranks map[string]int64) {
	t.Helper()
	// Deterministic ICU collations compare bytes when weights tie. NFC makes
	// canonical equivalents tie while retaining the original label as the key.
	query := `SELECT label, dense_rank() OVER (ORDER BY normalize(label, NFC) COLLATE ` +
		pgx.Identifier{"pg_catalog", collation}.Sanitize() + `)
		FROM unnest($1::text[]) AS names(label)`
	rows, err := s.Pool.Query(t.Context(), query, slices.Collect(maps.Keys(ranks)))
	if err != nil {
		t.Fatal(err)
	}
	var name string
	var rank int64
	tag, err := pgx.ForEachRow(rows, []any{&name, &rank}, func() error {
		ranks[name] = rank
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if tag.RowsAffected() != int64(len(ranks)) {
		t.Fatalf("%s: got %d ranks, want %d", collation, tag.RowsAffected(), len(ranks))
	}
}
