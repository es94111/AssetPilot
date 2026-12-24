package reports

import (
	"encoding/json/jsontext"
	"encoding/json/v2"
	"reflect"
	"slices"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/rates"
)

func TestCurrencyTextMatchesNode(t *testing.T) {
	for i, c := range golden.Load[struct {
		Code, Source, Label, Text, Decimal string
		Base                               *string
	}](t, "report-currency-text") {
		base, ok := ResolveBaseCurrency(c.Code)
		if ok != (c.Base != nil) || ok && base != *c.Base {
			t.Errorf("第 %d 組 %q 得到 %q %v，應為 %v", i, c.Code, base, ok, c.Base)
		}
		if got := RateSourceLabel(c.Source); got != c.Label {
			t.Errorf("第 %d 組 %q 得到 %q，應為 %q", i, c.Source, got, c.Label)
		}
		if got := money.Text(Decimal(c.Text)); got != c.Decimal {
			t.Errorf("第 %d 組 %q 得到 %s，應為 %s", i, c.Text, got, c.Decimal)
		}
	}
}

func TestCurrencyContextMatchesNode(t *testing.T) {
	sources := map[string]int{}
	for i, c := range golden.Load[struct {
		Rows   []dbq.ReportsExchangeRatesRow
		Cached map[string]rates.Cached
		Base   string
		Now    int64
		Out    *CurrencyContext
	}](t, "report-currency-context") {
		got := currencyContext(c.Rows, c.Base, c.Cached, c.Now)
		if !reflect.DeepEqual(got, c.Out) {
			t.Errorf("第 %d 組 %s 得到 %+v，應為 %+v", i, c.Base, got, c.Out)
		}
		if c.Out == nil {
			sources["沒有匯率"]++
		} else {
			sources[c.Out.Rate.Source]++
		}
	}
	for _, source := range []string{SourceIdentity, SourceManual, SourceAPI, SourceDefault, "沒有匯率"} {
		if sources[source] < 50 {
			t.Errorf("%s 只有 %d 組", source, sources[source])
		}
	}
}

// pairs 是 [名稱, 金額] 或 [名稱, 金額, 顏色]。
type pairs [][]any

func (p pairs) amounts() (b Buckets[float64]) {
	for _, v := range p {
		b.Set(v[0].(string), v[1].(float64))
	}
	return b
}

func (p pairs) categories() (b Buckets[CategoryTotal]) {
	for _, v := range p {
		b.Set(v[0].(string), CategoryTotal{v[1].(float64), v[2].(string)})
	}
	return b
}

func amountPairs(b Buckets[float64]) pairs {
	out := pairs{}
	for name, v := range b.All() {
		out = append(out, []any{name, v})
	}
	return out
}

func categoryPairs(b Buckets[CategoryTotal]) pairs {
	out := pairs{}
	for name, v := range b.All() {
		out = append(out, []any{name, v.Total, v.Color})
	}
	return out
}

func TestConvertSummaryMatchesNode(t *testing.T) {
	type result struct {
		Cat, Daily, Monthly pairs
		Nodes               []float64
		Total               float64
	}
	failed := 0
	for i, c := range golden.Load[struct {
		Cat, Daily, Monthly pairs
		Nodes               []float64
		Total               float64
		Rate, Base, Error   string
		Out                 *result
	}](t, "report-currency-summary") {
		in := Summary{CatMap: c.Cat.categories(), DailyMap: c.Daily.amounts(), MonthlyMap: c.Monthly.amounts(), Total: c.Total}
		for _, v := range c.Nodes {
			in.CategoryBreakdown = append(in.CategoryBreakdown, CategoryNode{Name: "分類", Total: v})
		}
		out, err := ConvertSummary(in, c.Rate, c.Base)
		if c.Error != "" {
			failed++
			if err == nil || err.Error() != c.Error {
				t.Errorf("第 %d 組得到 %v，應為 %s", i, err, c.Error)
			}
			continue
		}
		if err != nil {
			t.Errorf("第 %d 組：%v", i, err)
			continue
		}
		got := result{categoryPairs(out.CatMap), amountPairs(out.DailyMap), amountPairs(out.MonthlyMap), []float64{}, out.Total}
		for j, node := range out.CategoryBreakdown {
			got.Nodes = append(got.Nodes, node.Total)
			if node.Name != "分類" || in.CategoryBreakdown[j].Total != c.Nodes[j] {
				t.Errorf("第 %d 組改到了其他欄位或傳入的資料", i)
			}
		}
		if !reflect.DeepEqual(got, *c.Out) {
			t.Errorf("第 %d 組 %s %s\n得到 %+v\n應為 %+v", i, c.Rate, c.Base, got, *c.Out)
		}
	}
	if failed < 100 {
		t.Errorf("匯率無效的案例只有 %d 組", failed)
	}
}

// Node 的 [1, 1, 1] 除以 31.5 是 0.04、0.03、0.03，多出來的一分給第一組。
func TestConvertSummaryTie(t *testing.T) {
	in := Summary{CategoryBreakdown: []CategoryNode{{Total: 1}, {Total: 1}, {Total: 1}}, Total: 3}
	out, err := ConvertSummary(in, "31.5", "USD")
	if err != nil || out.Total != 0.1 || out.CategoryBreakdown[0].Total != 0.04 || out.CategoryBreakdown[1].Total != 0.03 || out.CategoryBreakdown[2].Total != 0.03 {
		t.Errorf("%+v %v", out, err)
	}
}

func TestSummaryJSON(t *testing.T) {
	var s Summary
	s.CatMap.Set("午餐", CategoryTotal{300, "#111"})
	s.CatMap.Set("2026", CategoryTotal{1, ""})
	s.CatMap.Set("7", CategoryTotal{2, ""})
	s.CatMap.Set("午餐", CategoryTotal{301, "#111"})
	s.DailyMap.Set("2026-12-02", 1.5)
	s.DailyMap.Set("2026-12-01", 0)
	b, err := json.Marshal(s, jsontext.AllowInvalidUTF8(true), json.Deterministic(true))
	want := `{"periodStart":"","periodEnd":"","catMap":{"7":{"total":2,"color":""},"2026":{"total":1,"color":""},"午餐":{"total":301,"color":"#111"}},` +
		`"categoryBreakdown":[],"dailyMap":{"2026-12-02":1.5,"2026-12-01":0},"monthlyMap":{},"total":0}`
	if err != nil || string(b) != want {
		t.Errorf("得到 %s %v\n應為 %s", b, err, want)
	}
	if v, ok := s.CatMap.Get("7"); !ok || v.Total != 2 || s.CatMap.Len() != 3 {
		t.Errorf("%+v", s.CatMap)
	}
	for name := range s.CatMap.All() { // 中途停止不能出錯
		if !slices.Contains([]string{"7"}, name) {
			t.Error(name)
		}
		break
	}
}
