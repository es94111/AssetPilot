package golden

import (
	"encoding/json/jsontext"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/reports"
)

func TestHeatmap(t *testing.T) {
	cases := load[struct {
		Scenario, From, To string
		Daily              map[string]any
		Out                jsontext.Value
	}](t, "heatmap")
	if len(cases) != 2009 {
		t.Fatalf("heatmap 有 %d 筆，應有 2,000 筆加 9 筆具名案例", len(cases))
	}
	for i, c := range cases {
		got, err := reports.BuildHeatmap(c.Daily, c.From, c.To)
		if err != nil {
			t.Fatalf("第 %d 組 %s 計算失敗：%v", i, c.Scenario, err)
		}
		checkJSON(t, i, c.Scenario, got, c.Out)
	}
}

func TestDashboardCategories(t *testing.T) {
	cases := load[struct {
		Scenario string
		Rows     []reports.CategoryRow
		Out      jsontext.Value
	}](t, "dashboard")
	if len(cases) != 2011 {
		t.Fatalf("dashboard 有 %d 筆，應有 2,000 筆加 11 筆具名案例", len(cases))
	}
	for i, c := range cases {
		got, err := reports.BuildCategoryAggregateNodes(c.Rows)
		if err != nil {
			t.Fatalf("第 %d 組 %s 計算失敗：%v", i, c.Scenario, err)
		}
		checkJSON(t, i, c.Scenario, got, c.Out)
	}
}
