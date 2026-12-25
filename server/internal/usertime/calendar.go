package usertime

import (
	"regexp"
	"time"
)

var isoDate = regexp.MustCompile(`^\d{4}-\d{2}-\d{2}$`)

func parseDate(s string) (time.Time, bool) {
	if !isoDate.MatchString(s) {
		return time.Time{}, false
	}
	d, err := time.Parse(time.DateOnly, s)
	return d, err == nil
}

// formatDate 對應 lib/calendarDates.ts 的 isoDate，超出四位數年份時回傳 false。
func formatDate(d time.Time) (string, bool) {
	if d.Year() < 0 || d.Year() > 9999 {
		return "", false
	}
	return d.Format(time.DateOnly), true
}

// CalendarView 是月曆的檢視方式。
type CalendarView string

const (
	MonthView CalendarView = "month"
	WeekView  CalendarView = "week"
)

// CalendarRange 是包含頭尾兩天的日期區間。
type CalendarRange struct {
	From string `json:"from"`
	To   string `json:"to"`
}

// IsCalendarDate 對應 isCalendarIsoDate。與 ValidDate 不同，西元 0 至 99 年也有效。
func IsCalendarDate(s string) bool { _, ok := parseDate(s); return ok }

// AddDays 對應 addCalendarDays。日期無效或結果超出範圍時回傳 false。
func AddDays(date string, days int) (string, bool) {
	d, ok := parseDate(date)
	if !ok {
		return "", false
	}
	return formatDate(d.AddDate(0, 0, days))
}

// RangeFor 對應 getCalendarRange。每週從星期日開始，月檢視固定六週。
func RangeFor(anchor string, view CalendarView) (CalendarRange, bool) {
	return RangeFrom(anchor, view, time.Sunday)
}

// RangeFrom 和 RangeFor 相同，另外指定每週從星期幾開始。
func RangeFrom(anchor string, view CalendarView, first time.Weekday) (CalendarRange, bool) {
	start, ok := parseDate(anchor)
	length := 6
	switch view {
	case WeekView:
	case MonthView:
		start = start.AddDate(0, 0, 1-start.Day())
		length = 41
	default:
		return CalendarRange{}, false
	}
	if !ok {
		return CalendarRange{}, false
	}
	start = start.AddDate(0, 0, -(int(start.Weekday()-first)+7)%7)
	from, okFrom := formatDate(start)
	to, okTo := formatDate(start.AddDate(0, 0, length))
	if !okFrom || !okTo {
		return CalendarRange{}, false
	}
	return CalendarRange{from, to}, true
}

// Dates 對應 listCalendarDates，最多列出 43 天。區間無效時回傳空清單。
func (r CalendarRange) Dates() []string {
	dates := []string{}
	if !IsCalendarDate(r.From) || !IsCalendarDate(r.To) {
		return dates
	}
	for day, ok := r.From, true; ok && day <= r.To && len(dates) < 43; day, ok = AddDays(day, 1) {
		dates = append(dates, day)
	}
	return dates
}

// ShiftAnchor 對應 shiftCalendarAnchor。direction 為 1 或 -1，換月時回到該月 1 日。
func ShiftAnchor(anchor string, view CalendarView, direction int) (string, bool) {
	d, ok := parseDate(anchor)
	if !ok {
		return "", false
	}
	if view == MonthView {
		return formatDate(time.Date(d.Year(), d.Month()+time.Month(direction), 1, 0, 0, 0, 0, time.UTC))
	}
	return formatDate(d.AddDate(0, 0, 7*direction))
}
