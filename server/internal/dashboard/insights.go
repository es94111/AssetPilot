package dashboard

import (
	"cmp"
	"fmt"
	"math"
	"slices"
	"strconv"
	"time"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/reports"
)

const maxDrivers = 3

// ComparisonWindow 對應 DashboardComparisonWindow，是本期與上期各自的頭尾兩天。
type ComparisonWindow struct {
	CurrentStart  string `json:"currentStart"`
	CurrentEnd    string `json:"currentEnd"`
	PreviousStart string `json:"previousStart"`
	PreviousEnd   string `json:"previousEnd"`
	Mode          string `json:"mode"` // 本月是 monthToDate，兩期都只算到同一天；過去的月份是 fullMonth
}

// comparisonWindow 對應 getDashboardComparisonWindow。month 是 YYYY-MM，未來的月份回傳 nil。
func comparisonWindow(month, today string) *ComparisonWindow {
	if month > today[:7] {
		return nil
	}
	year, _ := strconv.Atoi(month[:4])
	number, _ := strconv.Atoi(month[5:])
	previous := time.Date(reports.JSYear(year), time.Month(number)-1, 1, 0, 0, 0, 0, time.UTC)
	before := fmt.Sprintf("%04d-%02d", previous.Year(), previous.Month())
	w := &ComparisonWindow{month + "-01", reports.LastDate(month), before + "-01", reports.LastDate(before), "fullMonth"}
	if month == today[:7] {
		w.Mode, w.CurrentEnd = "monthToDate", min(w.CurrentEnd, today)
		w.PreviousEnd = min(w.PreviousEnd, before+w.CurrentEnd[7:])
	}
	return w
}

// ChangeDriver 對應 DashboardChangeDriver，是一個分類在兩期之間的增減。
type ChangeDriver struct {
	Type            string  `json:"type"`
	CategoryID      *string `json:"categoryId"`
	Name            string  `json:"name"`
	Color           string  `json:"color"`
	Current         float64 `json:"current"`
	Previous        float64 `json:"previous"`
	Delta           float64 `json:"delta"`
	NetContribution float64 `json:"netContribution"` // 對淨收支的影響，支出增加是負數
	IsNew           bool    `json:"isNew"`
}

type driver struct {
	reports.PeriodCategory
	current, previous apd.Decimal
}

// changeDrivers 對應 buildDashboardChangeDrivers 排序以前的部分，只留下有增減的分類。
func changeDrivers(current, previous []reports.PeriodCategory) ([]ChangeDriver, error) {
	var drivers []*driver
	byKey := map[string]*driver{}
	c := apd.MakeErrDecimal(money.Default)
	add := func(rows []reports.PeriodCategory, side func(*driver) *apd.Decimal) {
		for _, row := range rows {
			key := row.Type + ":name:" + row.Name
			if row.CategoryID != nil {
				key = row.Type + ":" + *row.CategoryID
			}
			d := byKey[key]
			if d == nil {
				d = &driver{PeriodCategory: row}
				byKey[key] = d
				drivers = append(drivers, d)
			}
			total := side(d)
			c.Add(total, total, reports.Decimal(row.Amount))
		}
	}
	add(current, func(d *driver) *apd.Decimal { return &d.current })
	add(previous, func(d *driver) *apd.Decimal { return &d.previous })

	out := []ChangeDriver{}
	for _, d := range drivers {
		var change apd.Decimal
		c.Sub(&change, &d.current, &d.previous)
		if err := c.Err(); err != nil {
			return nil, err
		}
		v := ChangeDriver{Type: d.Type, CategoryID: d.CategoryID, Name: d.Name, Color: d.Color, IsNew: d.previous.IsZero() && !d.current.IsZero()}
		for target, x := range map[*float64]*apd.Decimal{&v.Current: &d.current, &v.Previous: &d.previous, &v.Delta: &change} {
			var err error
			if *target, err = x.Float64(); err != nil {
				return nil, err
			}
		}
		if v.Delta == 0 {
			continue
		}
		v.NetContribution = v.Delta
		if d.Type != "income" {
			v.NetContribution = -v.Delta
		}
		out = append(out, v)
	}
	return out, nil
}

// topDrivers 對應 buildDashboardChangeDrivers 的排序，留下影響最大的幾個。order 要有每個分類的名稱。
func topDrivers(drivers []ChangeDriver, order ranks, limit int) []ChangeDriver {
	slices.SortStableFunc(drivers, func(a, b ChangeDriver) int {
		return cmp.Or(cmp.Compare(math.Abs(b.NetContribution), math.Abs(a.NetContribution)), cmp.Compare(a.Type, b.Type), order.compare(a.Name, b.Name))
	})
	return drivers[:min(len(drivers), limit)]
}
