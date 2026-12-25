package consistency

import (
	"slices"
	"strings"
	"testing"
	"time"
)

type rule struct {
	ID, Type, NextDate                         string
	Amount, FxFee                              float64
	IsActive, NeedsAttention, ExcludeFromStats bool
}

// 接下來會入帳的固定收支：固定收支頁、行事曆、首頁的「接下來 7 天」與「還能花」、公開 API 都一樣。停住的不算。
func TestUpcoming(t *testing.T) {
	newHouse(t).each(func(t *testing.T, h house, b book) {
		var want []string
		fixed, stopped, bookable := 0.0, 0, 0
		at, _ := time.Parse(time.DateOnly, b.today)
		week := at.AddDate(0, 0, 7).Format(time.DateOnly)
		rules := get[[]rule](h, b, "/api/recurring")
		for _, r := range rules {
			switch {
			case !r.IsActive:
			case r.NeedsAttention:
				stopped++
			default:
				bookable++
				if r.NextDate <= week {
					want = append(want, r.ID+":"+r.NextDate)
				}
				if r.Type == "expense" && !r.ExcludeFromStats { // 都是每月一次，這個月只剩這一次
					fixed += r.Amount + r.FxFee
				}
			}
		}
		if bookable != 4 || stopped != 3 {
			t.Fatalf("會入帳 %d 筆、停住 %d 筆，應為 4、3：%+v", bookable, stopped, rules)
		}
		same(t, "固定支出先留", fixed, 699+320+5)
		slices.Sort(want)

		home := get[struct {
			Budget struct {
				Total, FixedLeft, Left float64
			}
			Expense  float64
			Upcoming struct {
				Items []struct{ ID, Date string }
			}
			Todo struct{ Recurring int }
		}](h, b, "/api/home")
		var soon []string
		for _, i := range home.Upcoming.Items {
			soon = append(soon, i.ID+":"+i.Date)
		}
		slices.Sort(soon)
		if !slices.Equal(soon, want) || home.Todo.Recurring != stopped {
			t.Errorf("首頁接下來是 %v，待處理 %d；固定收支頁是 %v，停住 %d", soon, home.Todo.Recurring, want, stopped)
		}
		same(t, "首頁的固定支出先留", home.Budget.FixedLeft, fixed)
		same(t, "首頁還能花", home.Budget.Left, home.Budget.Total-home.Expense-fixed)

		var planned []string
		for _, e := range get[struct {
			Events []struct{ ID, Date, Kind string }
		}](h, b, "/api/calendar?date="+b.today).Events {
			if e.Kind == "recurring" && e.Date <= week {
				planned = append(planned, strings.TrimPrefix(e.ID, "recurring:"))
			}
		}
		slices.Sort(planned)
		if !slices.Equal(planned, want) {
			t.Errorf("行事曆排好的是 %v，應為 %v", planned, want)
		}

		waiting := 0
		for _, r := range public[struct{ Recurring []rule }](h, b, "/recurring").Recurring {
			if r.IsActive && r.NeedsAttention {
				waiting++
			}
		}
		if waiting != stopped {
			t.Errorf("公開 API 停住 %d 筆，應為 %d", waiting, stopped)
		}
	})
}
