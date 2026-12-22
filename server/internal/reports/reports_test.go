package reports

import (
	"math"
	"testing"
)

func TestHeatmapPadding(t *testing.T) {
	for _, tc := range []struct {
		date    string
		column  int
		padding string
	}{
		{"0000-01-01", 0, "-000001-12"},
		{"9999-12-31", 6, "+010000-01"},
	} {
		got, err := BuildHeatmap(map[string]any{tc.date: "0"}, tc.date, tc.date)
		if err != nil || len(got.Weeks) != 1 || got.ActiveDays != 1 {
			t.Fatalf("日期 %s：%+v, %v", tc.date, got, err)
		}
		if cell := got.Weeks[0][tc.column]; cell.Date != tc.padding || cell.InRange || cell.Level != 0 {
			t.Errorf("區間外的補格：%+v", cell)
		}
	}
}

func TestHeatmapZero(t *testing.T) {
	got, err := BuildHeatmap(map[string]any{
		"2024-01-01": "-0", "2024-01-02": "\ufeff", "2024-01-03": false, "2024-01-04": "Infinity",
	}, "2024-01-01", "2024-01-04")
	if err != nil || got.ActiveDays != 1 || got.Weeks[0][1].Level != 1 || math.Signbit(got.Weeks[0][1].Amount) {
		t.Fatalf("JSON 輸出只應有一筆零元紀錄：%+v, %v", got, err)
	}
}

func TestHeatmapInvalidRange(t *testing.T) {
	for _, span := range [][2]string{
		{"2025-02-29", "2025-03-01"},
		{"2025-01-01", "2025-01-32"},
		{"2026-02-01", "2026-01-31"},
	} {
		if _, err := BuildHeatmap(nil, span[0], span[1]); err == nil {
			t.Errorf("接受無效區間 %v", span)
		}
	}
}

func TestCategoryDecimalOrder(t *testing.T) {
	// 兩個合計轉成 float64 後相等，必須先以十進位比較，再轉成輸出數字。
	nodes, err := BuildCategoryAggregateNodes([]CategoryRow{
		{CategoryID: "a", Amount: "1000000000"},
		{CategoryID: "b", Amount: "1000000000.00000001"},
	})
	if err != nil || len(nodes) != 2 || nodes[0].ParentID != "b" || nodes[1].ParentID != "a" {
		t.Fatalf("分類排序錯誤：%+v, %v", nodes, err)
	}
}
