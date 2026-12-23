package smartassist

import (
	"fmt"
	"reflect"
	"slices"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func TestTokensMatchNode(t *testing.T) {
	for i, c := range golden.Load[struct {
		Note string
		Out  []string
	}](t, "smart-tokens") {
		got := tokenize(c.Note)
		slices.Sort(got)
		slices.Sort(c.Out)
		if !slices.Equal(got, c.Out) {
			t.Fatalf("第 %d 筆 %q：得到 %q，Node 是 %q", i, c.Note, got, c.Out)
		}
	}
}

type candidate struct {
	ID, Name   string
	ParentName *string
}

type note struct{ CategoryID, Note, Date string }

func TestCategoriesMatchNode(t *testing.T) {
	t.Parallel()
	ranks := nameRanks(t.Context(), testdb.New(t).Pool)
	several, ranked := 0, 0
	for i, c := range golden.Load[struct {
		Note, Today string
		Categories  []candidate
		History     []note
		Out         []categorySuggestion
	}](t, "smart-categories") {
		s := scorer{categories: map[string]dbq.SmartassistCategoriesRow{}, decay: decay{}, loadRanks: ranks}
		for _, category := range c.Categories {
			s.categories[category.ID] = dbq.SmartassistCategoriesRow(category)
		}
		history := make([]pastNote, len(c.History))
		for j, h := range c.History {
			history[j] = pastNote{h.CategoryID, h.Date, tokenize(h.Note)}
		}
		got, err := s.suggest(c.Note, c.Today, history)
		if err != nil {
			t.Fatal(err)
		}
		if !reflect.DeepEqual(got, c.Out) {
			t.Fatalf("第 %d 筆 %q：得到 %+v，Node 是 %+v", i, c.Note, got, c.Out)
		}
		if len(got) > 1 {
			several++
		}
		if s.ranks != nil {
			ranked++
		}
	}
	t.Logf("%d 筆有多個建議，%d 筆用到名稱排序", several, ranked)
	if several < 1000 || ranked < 200 {
		t.Error("案例沒有涵蓋足夠的排序")
	}
}

func TestFrequencyMatchesNode(t *testing.T) {
	for i, c := range golden.Load[struct {
		Days []float64
		Out  *struct {
			Frequency  string
			Confidence float64
		}
	}](t, "smart-frequency") {
		frequency, confidence := matchFrequency(c.Days)
		if c.Out == nil {
			if frequency != "" {
				t.Fatalf("第 %d 筆 %v：得到 %s，Node 沒有結果", i, c.Days, frequency)
			}
		} else if frequency != c.Out.Frequency || confidence != c.Out.Confidence {
			t.Fatalf("第 %d 筆 %v：得到 %s %v，Node 是 %+v", i, c.Days, frequency, confidence, *c.Out)
		}
	}
}

func TestDetectionMatchesNode(t *testing.T) {
	t.Parallel()
	found, several := map[string]int{}, 0
	for i, c := range golden.Load[struct {
		Today        string
		Transactions []struct {
			ID, Type, Date, Note, Currency, FxRate string
			CategoryID, AccountID                  *string
			Amount, OriginalAmount                 float64
		}
		Plans []struct {
			Type, Currency        string
			CategoryID, AccountID *string
			FxRate                *string
			Amount                float64
		}
		Out []RecurringSuggestion
	}](t, "smart-recurring") {
		var entries []entry
		for _, x := range c.Transactions {
			entries = append(entries, entry{x.ID, x.Type, x.Amount, x.OriginalAmount, x.Currency, x.FxRate, x.Date, deref(x.CategoryID), deref(x.AccountID), x.Note})
		}
		var plans []plan
		for _, p := range c.Plans {
			plans = append(plans, plan{p.Type, deref(p.CategoryID), deref(p.AccountID), p.Amount, p.Currency, deref(p.FxRate)})
		}
		got := withoutPlans(detect(entries, c.Today), plans)
		if len(got) != len(c.Out) {
			t.Fatalf("第 %d 筆：得到 %d 個建議，Node 是 %d 個", i, len(got), len(c.Out))
		}
		for j := range got {
			if !reflect.DeepEqual(got[j], c.Out[j]) {
				t.Fatalf("第 %d 筆第 %d 個：得到 %+v，Node 是 %+v", i, j, got[j], c.Out[j])
			}
			found[got[j].Frequency]++
		}
		if len(got) > 1 {
			several++
		}
	}
	t.Log(found, several)
	for _, rule := range frequencyRules {
		if found[rule.frequency] < 100 {
			t.Errorf("%s 只有 %d 個建議，案例不夠", rule.frequency, found[rule.frequency])
		}
	}
	if several < 500 {
		t.Errorf("只有 %d 筆有多個建議，看不出排序", several)
	}
}

// 每一筆案例用不同的擁有者存進資料庫，連同查詢的篩選一起核對。
func TestBankMatchesNode(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	cases := golden.Load[struct {
		Categories []candidate
		History    []note
		Items      []BankItem
		Out        []BankResult
	}](t, "smart-bank")
	var categories, transactions [][]any
	owner := func(i int) string { return "owner-" + dbID(i) }
	for i, c := range cases {
		parents := map[string]string{}
		for j, category := range c.Categories {
			parent := ""
			if category.ParentName != nil {
				parent = *category.ParentName
				if parents[parent] == "" {
					parents[parent] = dbID(i, j, 0)
					categories = append(categories, []any{parents[parent], owner(i), parent, "expense", ""})
				}
				parent = parents[parent]
			} else {
				parent = "missing" // 上層分類已經刪除
			}
			categories = append(categories, []any{dbID(i) + category.ID, owner(i), category.Name, "expense", parent})
		}
		for j, h := range c.History {
			transactions = append(transactions, []any{dbID(i, j), owner(i), "expense", 1.0, h.Date, dbID(i) + h.CategoryID, h.Note, int64(0)})
		}
	}
	// 這些都不能列入：別人的、收入、手續費、沒有分類。
	for i := range cases {
		c := cases[i].Items[0]
		for j, row := range [][]any{{"other", "expense", int64(0), "x"}, {owner(i), "income", int64(0), "x"}, {owner(i), "expense", int64(1), "x"}, {owner(i), "expense", int64(0), ""}} {
			category := row[3].(string)
			if category != "" {
				category = dbID(i) + cases[i].Categories[0].ID
			}
			transactions = append(transactions, []any{dbID(i, j, 1), row[0], row[1], 1.0, c.Date[:8] + "01", category, c.Merchant, row[2]})
		}
	}
	load := func(table string, columns []string, rows [][]any) {
		t.Helper()
		if _, err := s.Pool.CopyFrom(t.Context(), pgx.Identifier{table}, columns, pgx.CopyFromRows(rows)); err != nil {
			t.Fatal(err)
		}
	}
	load("categories", []string{"id", "user_id", "name", "type", "parent_id"}, categories)
	load("transactions", []string{"id", "user_id", "type", "amount", "date", "category_id", "note", "is_fx_fee"}, transactions)
	automatic, scored := 0, 0
	for i, c := range cases {
		got, err := BankSuggestions(t.Context(), s.Pool, owner(i), c.Items)
		if err != nil {
			t.Fatal(err)
		}
		for j := range got {
			want := c.Out[j]
			if want.AutoCategoryID != nil {
				id := dbID(i) + *want.AutoCategoryID
				want.AutoCategoryID = &id
				automatic++
			} else if len(want.Suggestions) > 0 {
				scored++
			}
			for k := range want.Suggestions {
				want.Suggestions[k].CategoryID = dbID(i) + want.Suggestions[k].CategoryID
			}
			if len(want.Suggestions) == 0 {
				want.Suggestions = nil
			}
			if !reflect.DeepEqual(got[j], want) {
				t.Fatalf("第 %d 筆 %+v：得到 %+v，Node 是 %+v", i, c.Items[j], got[j], want)
			}
		}
	}
	t.Logf("%d 筆自動套用，%d 筆只提示", automatic, scored)
	if automatic < 200 || scored < 500 {
		t.Error("案例不夠")
	}
}

// dbID 用編號組出不重複的識別碼，長度固定，排序和原本的編號相同。
func dbID(numbers ...int) string {
	id := ""
	for _, n := range numbers {
		id += fmt.Sprintf("%06d-", n)
	}
	return id
}
