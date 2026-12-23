package accounts

import (
	"time"
)

// Cycle 是信用卡的一期帳單，包含頭尾兩天。
type Cycle struct {
	Start string `json:"start"`
	End   string `json:"end"`
}

// StatementCycle 對應 creditCardStatementCycle：today 所在、還沒結帳的那一期。
//
// 範圍是上一個結帳日的隔天到下一個結帳日（今天結帳也算這一期）。當月沒有結帳日那一天時
// 改用月底。沒有設定結帳日或 today 不是日期時回傳 false。
func StatementCycle(day *int64, today string) (Cycle, bool) {
	at, err := time.Parse(time.DateOnly, today)
	if day = ClosingDay(day); day == nil || err != nil {
		return Cycle{}, false
	}
	month := at.AddDate(0, 0, 1-at.Day())
	end := closingDate(month, *day)
	if at.After(end) {
		month = month.AddDate(0, 1, 0)
		end = closingDate(month, *day)
	}
	start := closingDate(month.AddDate(0, -1, 0), *day).AddDate(0, 0, 1)
	return Cycle{start.Format(time.DateOnly), end.Format(time.DateOnly)}, true
}

// closingDate 回傳某個月的結帳日，month 是該月 1 日。
func closingDate(month time.Time, day int64) time.Time {
	last := month.AddDate(0, 1, -1)
	return month.AddDate(0, 0, min(int(day), last.Day())-1)
}

// StatementCycles 對應 creditCardStatementCycles，從這一期往前列出 count 期，最新的在前面。
// count 限制在 1 到 36。
func StatementCycles(day *int64, today string, count int) []Cycle {
	out := []Cycle{}
	for range max(1, min(36, count)) {
		cycle, ok := StatementCycle(day, today)
		if !ok {
			break
		}
		out = append(out, cycle)
		today = shiftDay(cycle.Start, -1)
	}
	return out
}

// PaymentWindow 對應 creditCardPaymentWindow：結帳日為 cycleEnd 的帳單，在下一期內的轉入才算它的繳款。
func PaymentWindow(day *int64, cycleEnd string) (Cycle, bool) {
	return StatementCycle(day, shiftDay(cycleEnd, 1))
}

func shiftDay(date string, days int) string {
	at, err := time.Parse(time.DateOnly, date)
	if err != nil {
		return ""
	}
	return at.AddDate(0, 0, days).Format(time.DateOnly)
}
