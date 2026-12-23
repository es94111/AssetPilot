// Package recurring 處理固定收支。
package recurring

import (
	"regexp"
	"time"

	"github.com/es94111/AssetPilot/server/internal/usertime"
)

var isoDate = regexp.MustCompile(`^\d{4}-\d{2}-\d{2}$`)

// NextDate 對應 getNextRecurringDate，是 prev 那一期的下一期；格式錯誤時回傳空字串。
// 日子以 start 為準，1/31 開始的過了 2/28 之後是 3/31。start 無效時沿用 prev 的日子。
//
// prev 是實際處理到的日期，改過起始日或週期也不會改寫：它所在的那一天、那一週、那個月或那一年都算處理過，
// 新的日子從下一期開始，也不會早於 start。所以改錯再改回來，不會重複入帳，也不會漏記。
//
// 不能用 AddDate(0, 1, 0)：Go 會把 1/31 加一個月算成 3/3，現行規則是 2/28。
func NextDate(prev, freq, start string) string {
	if !isoDate.MatchString(prev) {
		return ""
	}
	d, err := time.Parse(time.DateOnly, prev)
	if err != nil {
		return ""
	}
	anchor, anchored := d, false
	if from, err := time.Parse(time.DateOnly, start); err == nil && usertime.ValidDate(start) {
		anchor, anchored = from, true
	}
	fromMonday := func(d time.Time) int { return int(d.Weekday()+6) % 7 }
	var next string
	switch freq {
	case "daily":
		next = d.AddDate(0, 0, 1).Format(time.DateOnly)
	case "weekly":
		next = d.AddDate(0, 0, 7-fromMonday(d)+fromMonday(anchor)).Format(time.DateOnly)
	case "monthly":
		next = clampDay(d.Year(), d.Month()+1, anchor.Day())
	case "yearly":
		next = clampDay(d.Year()+1, anchor.Month(), anchor.Day())
	default:
		return ""
	}
	if anchored {
		return max(next, start)
	}
	return next
}

// SkipBefore 對應 skipPeriodsBefore，恢復暫停的計畫時，today 以前的期數都算跳過。
// next 是目前的下一期，回傳最後跳過的那一期，沒有跳過時是空字串。
func SkipBefore(today, next string, after func(period string) string) (skipped string) {
	for next != "" && next < today {
		skipped, next = next, after(next)
	}
	return skipped
}

func clampDay(y int, m time.Month, day int) string {
	last := time.Date(y, m+1, 0, 0, 0, 0, 0, time.UTC)
	return time.Date(last.Year(), last.Month(), min(day, last.Day()), 0, 0, 0, 0, time.UTC).Format(time.DateOnly)
}
