package recurring

import "github.com/es94111/AssetPilot/server/internal/usertime"

// Window 是 DatesInWindow 的輸入。日期都是 YYYY-MM-DD，列出 After 之後（不含當天）
// 到 Through 為止（含當天）的入帳日。
type Window struct {
	StartDate     string
	LastGenerated string // 還沒入帳過時留空，從 StartDate 算起
	Frequency     string
	After         string
	Through       string
	Max           int // 最多列出幾個，0 代表 400，上限 10,000
}

const maxAdvances = 10_000

// DatesInWindow 對應 listRecurringDatesInWindow。日期或週期無效時回傳空清單。
//
// 起點比 After 早超過 10,000 期時也回傳空清單，每日週期大約是 27 年。
func DatesInWindow(w Window) []string {
	dates := []string{}
	if !usertime.ValidDate(w.After) || !usertime.ValidDate(w.Through) {
		return dates
	}
	if w.Max == 0 {
		w.Max = 400
	}
	limit := max(1, min(w.Max, 10_000))
	next, from := w.StartDate, w.StartDate
	if w.LastGenerated != "" {
		next, from = NextDate(w.LastGenerated, w.Frequency, w.StartDate), w.LastGenerated
	}
	if !usertime.ValidDate(from) {
		return dates
	}
	for range maxAdvances {
		if next == "" || next > w.After {
			for next != "" && next <= w.Through && len(dates) < limit {
				dates = append(dates, next)
				next = NextDate(next, w.Frequency, w.StartDate)
			}
			return dates
		}
		next = NextDate(next, w.Frequency, w.StartDate)
	}
	return dates
}
