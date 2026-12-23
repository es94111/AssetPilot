// Package recurring 處理固定收支。
package recurring

import (
	"regexp"
	"time"
)

var isoDate = regexp.MustCompile(`^\d{4}-\d{2}-\d{2}$`)

// NextDate 對應 getNextRecurringDate；格式錯誤時回傳空字串。
// 不能用 AddDate(0, 1, 0)：Go 會把 1/31 加一個月算成 3/3，現行規則是 2/28。
func NextDate(prev, freq string) string {
	if !isoDate.MatchString(prev) {
		return ""
	}
	d, err := time.Parse(time.DateOnly, prev)
	if err != nil {
		return ""
	}
	y, m, day := d.Date()
	switch freq {
	case "daily":
		return d.AddDate(0, 0, 1).Format(time.DateOnly)
	case "weekly":
		return d.AddDate(0, 0, 7).Format(time.DateOnly)
	case "monthly":
		return clampDay(y, m+1, day)
	case "yearly":
		return clampDay(y+1, m, day)
	}
	return ""
}

func clampDay(y int, m time.Month, day int) string {
	last := time.Date(y, m+1, 0, 0, 0, 0, 0, time.UTC)
	return time.Date(last.Year(), last.Month(), min(day, last.Day()), 0, 0, 0, 0, time.UTC).Format(time.DateOnly)
}
