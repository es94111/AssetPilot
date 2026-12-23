// Package recurring 處理固定收支。
package recurring

import (
	"regexp"
	"time"

	"github.com/es94111/AssetPilot/server/internal/usertime"
)

var isoDate = regexp.MustCompile(`^\d{4}-\d{2}-\d{2}$`)

// NextDate 對應 getNextRecurringDate；格式錯誤時回傳空字串。
// 每月與每年的日子以 start 為準，1/31 開始的過了 2/28 之後是 3/31。start 無效時沿用 prev 的日子。
// 不能用 AddDate(0, 1, 0)：Go 會把 1/31 加一個月算成 3/3，現行規則是 2/28。
func NextDate(prev, freq, start string) string {
	if !isoDate.MatchString(prev) {
		return ""
	}
	d, err := time.Parse(time.DateOnly, prev)
	if err != nil {
		return ""
	}
	y, m, day := d.Date()
	anchorMonth := m
	if from, err := time.Parse(time.DateOnly, start); err == nil && usertime.ValidDate(start) {
		_, anchorMonth, day = from.Date()
	}
	switch freq {
	case "daily":
		return d.AddDate(0, 0, 1).Format(time.DateOnly)
	case "weekly":
		return d.AddDate(0, 0, 7).Format(time.DateOnly)
	case "monthly":
		return clampDay(y, m+1, day)
	case "yearly":
		return clampDay(y+1, anchorMonth, day)
	}
	return ""
}

// reschedule 對應 rescheduleLastGenerated，是修改起始日或週期之後的 last_generated，空字串代表從 start 開始。
//
// last 所在的那一天、那一週、那個月或那一年都算入帳過，換算成同一期裡新的日子，下一期才會照新的日子。
func reschedule(last, freq, start string) string {
	at, err := time.Parse(time.DateOnly, last)
	if err != nil {
		return ""
	}
	from, err := time.Parse(time.DateOnly, start)
	if err != nil {
		return last
	}
	fromMonday := func(d time.Time) int { return int(d.Weekday()+6) % 7 }
	moved := last
	switch freq {
	case "weekly":
		moved = at.AddDate(0, 0, fromMonday(from)-fromMonday(at)).Format(time.DateOnly)
	case "monthly":
		moved = clampDay(at.Year(), at.Month(), from.Day())
	case "yearly":
		moved = clampDay(at.Year(), from.Month(), from.Day())
	}
	if moved < start {
		return ""
	}
	return moved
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
