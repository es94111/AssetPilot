package stockapi

import (
	"fmt"
	"math"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/jsin"
)

// date 對應 new Date(Date.UTC(year, month - 1, day))。超出範圍的月日會順延，0～99 年視為 19xx 年。
func date(year, month, day int) time.Time {
	if year >= 0 && year <= 99 {
		year += 1900
	}
	return time.Date(year, time.Month(month), day, 0, 0, 0, 0, time.UTC)
}

// isoDate 對應同名的 Node 函式，年份不補零。
func isoDate(year, month, day int) string { return fmt.Sprintf("%d-%02d-%02d", year, month, day) }

var isoPattern = regexp.MustCompile(`^(\d{4})-(\d{2})-(\d{2})$`)

// nextDate 對應 getNextStockRecurringDate：previous 那一期的下一期，看不懂的日期或週期回傳空字串。
//
// 日子以起始日為準，1/31 開始的計畫過了 2/28 之後是 3/31。改過起始日或週期時，previous 所在的
// 那一天、那一週、那個月或那一年都算執行過，新的日子從下一期開始。
//
// 不能共用 recurring.NextDate：這裡不檢查 previous 是否存在，舊資料的 2026-02-31 仍會往下推算。
func nextDate(previous, frequency, start string) string {
	m := isoPattern.FindStringSubmatch(previous)
	if m == nil {
		return ""
	}
	year, _ := strconv.Atoi(m[1])
	month, _ := strconv.Atoi(m[2])
	day, _ := strconv.Atoi(m[3])
	last := date(year, month, day)
	weekday, anchorMonth, anchorDay := last.Weekday(), month, day // 舊版計畫的起始日可能看不懂，沿用上一期的日子
	anchor, err := time.Parse(time.DateOnly, start)
	anchored := err == nil && anchor.Year() >= 100 // Node 把 0～99 年當成 19xx 年，所以看不懂
	if anchored {
		weekday, anchorMonth, anchorDay = anchor.Weekday(), int(anchor.Month()), anchor.Day()
	}
	fit := func(year, month int) string { // 短的月份改用最後一天，2/29 在平年是 2/28
		return isoDate(year, month, min(anchorDay, date(year, month+1, 0).Day()))
	}
	fromMonday := func(d time.Weekday) int { return int(d+6) % 7 }
	var next string
	switch frequency {
	case "daily":
		next = last.AddDate(0, 0, 1).Format(time.DateOnly)
	case "weekly":
		next = last.AddDate(0, 0, 7-fromMonday(last.Weekday())+fromMonday(weekday)).Format(time.DateOnly)
	case "monthly":
		if month++; month > 12 {
			year, month = year+1, 1
		}
		next = fit(year, month)
	case "yearly":
		next = fit(year+1, anchorMonth)
	default:
		return ""
	}
	if anchored {
		return max(next, start)
	}
	return next
}

func nthWeekday(year, month int, weekday time.Weekday, nth int) string {
	first := date(year, month, 1).Weekday()
	return isoDate(year, month, 1+int(weekday-first+7)%7+(nth-1)*7)
}

func lastWeekday(year, month int, weekday time.Weekday) string {
	last := date(year, month+1, 0)
	return isoDate(year, month, last.Day()-int(last.Weekday()-weekday+7)%7)
}

// observed 對應 observedFixedDate：週六提前到週五，週日延到週一。
func observed(year, month, day int) string {
	switch date(year, month, day).Weekday() {
	case time.Saturday:
		day--
	case time.Sunday:
		day++
	}
	return date(year, month, day).Format(time.DateOnly)
}

// goodFriday 是復活節前兩天，對應 easterDate 與 usMarketHolidays 的前兩行。
func goodFriday(year int) string {
	a, b, c := year%19, year/100, year%100
	h := (19*a + b - b/4 - (b-(b+8)/25+1)/3 + 15) % 30
	l := (32 + 2*(b%4) + 2*(c/4) - h - c%4) % 7
	n := h + l - 7*((a+11*h+22*l)/451) + 114
	return date(year, n/31, n%31+1-2).Format(time.DateOnly)
}

// usHoliday 對應 usMarketHolidays(year).has(day)。
//
// 六月節從 2022 年才開始休市，其他規則不看年份，和 Node 相同。
// 元旦在星期六時，前一年的 12 月 31 日照常開市，和其他假日不同。
func usHoliday(year int, day string) bool {
	switch day {
	case observed(year, 6, 19):
		return year >= 2022
	case observed(year, 1, 1), observed(year, 7, 4), observed(year, 12, 25),
		nthWeekday(year, 1, time.Monday, 3), nthWeekday(year, 2, time.Monday, 3), goodFriday(year), lastWeekday(year, 5, time.Monday),
		nthWeekday(year, 9, time.Monday, 1), nthWeekday(year, 11, time.Thursday, 4):
		return true
	}
	return false
}

// usTradingDay 對應 nextUsTradingDay。
func usTradingDay(day string) string { return tradingDay(day, 15, usHoliday) }

// twTradingDay 對應 nextTwseTradingDay。
func twTradingDay(day string, holidays map[string]bool) string {
	return tradingDay(day, 60, func(_ int, day string) bool { return holidays[day] })
}

// tradingDay 從 day 往後找第一個開市日，最多看 limit 天。拆不出年月日的文字原樣回傳。
func tradingDay(day string, limit int, holiday func(year int, day string) bool) string {
	for range limit {
		parts := strings.Split(day, "-")
		if len(parts) < 3 {
			return day
		}
		var n [3]int
		for i := range n {
			v := jsin.Number(parts[i])
			if math.IsNaN(v) || math.Abs(v) > 1e6 {
				return day
			}
			n[i] = int(v)
		}
		at := date(n[0], n[1], n[2])
		if w := at.Weekday(); w != time.Saturday && w != time.Sunday && !holiday(n[0], day) {
			return day
		}
		day = at.AddDate(0, 0, 1).Format(time.DateOnly)
	}
	return day
}
