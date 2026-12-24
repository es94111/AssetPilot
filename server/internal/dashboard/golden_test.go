package dashboard

import (
	"maps"
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/reports"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func check(t *testing.T, i int, got, want any) {
	t.Helper()
	if lines := diff("", plain(t, got), want); len(lines) > 0 {
		t.Fatalf("第 %d 組\n%s", i, strings.Join(lines, "\n"))
	}
}

// loadRanks 用正式的查詢取得名稱的排序順位。
func loadRanks(t *testing.T, names map[string]bool) ranks {
	t.Helper()
	rows, err := dbq.New(testdb.New(t).Pool).DashboardNameRanks(t.Context(), slices.Collect(maps.Keys(names)))
	if err != nil {
		t.Fatal(err)
	}
	order := ranks{}
	for _, r := range rows {
		order[r.Name] = r.Rank
	}
	return order
}

func TestComparisonWindow(t *testing.T) {
	t.Parallel()
	for i, c := range golden.Load[struct {
		Month, Today string
		Out          any
	}](t, "dashboard-window") {
		check(t, i, comparisonWindow(c.Month, c.Today), c.Out)
	}
}

func TestChangeDrivers(t *testing.T) {
	t.Parallel()
	cases := golden.Load[struct {
		Current, Previous []reports.PeriodCategory
		Limit             int
		Out               any
	}](t, "dashboard-drivers")
	names := map[string]bool{}
	for _, c := range cases {
		for _, row := range slices.Concat(c.Current, c.Previous) {
			names[row.Name] = true
		}
	}
	order := loadRanks(t, names)
	for i, c := range cases {
		drivers, err := changeDrivers(c.Current, c.Previous)
		if err != nil {
			t.Fatal(err)
		}
		check(t, i, topDrivers(drivers, order, c.Limit), c.Out)
	}
}

func TestAccountImpact(t *testing.T) {
	t.Parallel()
	for i, c := range golden.Load[struct {
		Input scheduledImpact
		Out   any
	}](t, "dashboard-impact") {
		amount, ok, err := accountImpact(c.Input)
		if err != nil {
			t.Fatal(err)
		}
		var got any
		if ok {
			got = amount
		}
		check(t, i, got, c.Out)
	}
}

func TestCashOutlook(t *testing.T) {
	t.Parallel()
	cases := golden.Load[struct {
		Input struct {
			Today            string
			WindowDays       int
			StartingBalance  float64
			BankAccountCount int
			Schedules        []schedule
		}
		Out any
	}](t, "dashboard-outlook")
	names := map[string]bool{}
	for _, c := range cases {
		for _, s := range c.Input.Schedules {
			names[s.ID], names[s.Note] = true, true
		}
	}
	order := loadRanks(t, names)
	for i, c := range cases {
		in := c.Input
		check(t, i, cashOutlook(in.Today, in.WindowDays, in.StartingBalance, in.BankAccountCount, in.Schedules, order), c.Out)
	}
}
