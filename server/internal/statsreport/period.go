package statsreport

import (
	"cmp"
	"time"

	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// 報表的頻率，也是 report_schedules.freq 的值。
const (
	daily   = "daily"
	weekly  = "weekly"
	monthly = "monthly"
)

// period 是報表涵蓋的日期，包含頭尾兩天。
type period struct{ start, end string }

// calendar 是一份報表用到的所有日期，都以帳本時區計算。
type calendar struct {
	kind    string
	month   string  // 寄送當天的月份，用於本月累計
	today   string  // 寄送日
	hour    float64 // 寄送時是幾點，14.5 是下午兩點半
	period  period
	compare period // 前一期
}

func addDays(date string, days int) string {
	d, _ := usertime.AddDays(date, days) // 日期都由時鐘算出，不會無效
	return d
}

// monthBefore 對應 previousMonth 與 lastDayOfMonth。
func monthBefore(month string) period {
	end := addDays(month+"-01", -1)
	return period{end[:7] + "-01", end}
}

func newCalendar(freq, timezone string, now time.Time) (calendar, error) {
	today, err := usertime.Today(now, timezone)
	if err != nil {
		return calendar{}, err
	}
	loc, err := usertime.Location(timezone)
	if err != nil {
		return calendar{}, err
	}
	at := now.In(loc)
	c := calendar{kind: daily, month: today[:7], today: today, hour: float64(at.Hour()) + float64(at.Minute())/60}
	switch freq {
	case weekly:
		c.kind = weekly
		c.period = period{addDays(today, -7), addDays(today, -1)}
		c.compare = period{addDays(today, -14), addDays(today, -8)}
	case monthly:
		c.kind = monthly
		c.period = monthBefore(c.month)
		c.compare = monthBefore(c.period.start[:7])
	default:
		yesterday := addDays(today, -1)
		c.period = period{yesterday, yesterday}
		// 照 Node 用「昨天的 UTC 中午」再換回當地日期。UTC+12 以東會得到昨天自己，等於和自己比較。
		noon, err := time.Parse(time.DateOnly, yesterday)
		if err != nil {
			return calendar{}, err
		}
		day, err := usertime.Today(noon.Add(12*time.Hour), timezone)
		if err != nil {
			return calendar{}, err
		}
		before := addDays(day, -1)
		c.compare = period{before, before}
	}
	return c, nil
}

// ledgerBehind 判斷共用帳本的時區是不是還在前一天，而且等一下就會到使用者的今天。
//
// 排程看的是使用者的時區，內容看的是帳本的。東京的人在 1 日 00:30 寄台北的帳本時，帳本還在上個月的最後一天，
// 直接寄會提早一整期。等帳本也到這一天，那一期才是完整的。使用者的今天結束以前都等不到時就不等，才不會漏寄。
func ledgerBehind(user, ledger string, now time.Time) (bool, error) {
	today, err := usertime.Today(now, user)
	if err != nil {
		return false, err
	}
	loc, err := usertime.Location(ledger)
	if err != nil {
		return false, err
	}
	begins, err := time.ParseInLocation(time.DateOnly, today, loc)
	if err != nil {
		return false, err
	}
	then, err := usertime.Today(begins, user)
	return now.Before(begins) && then == today, err
}

// weekdayName 對應 weekdayZh。
func weekdayName(date string) string {
	d, err := time.Parse(time.DateOnly, date)
	if err != nil {
		return ""
	}
	return []string{"日", "一", "二", "三", "四", "五", "六"}[d.Weekday()]
}

func zoneOr(names ...string) string { return cmp.Or(append(names, usertime.Taipei)...) }

// comparable 判斷前一期是不是另一段日期。UTC+12 以東的日報沒有，見 newCalendar。
func (c calendar) comparable() bool { return c.compare != c.period }

// days 列出這一期的每一天。
func (c calendar) days() (out []string) {
	for d := c.period.start; d <= c.period.end; d = addDays(d, 1) {
		out = append(out, d)
	}
	return out
}
