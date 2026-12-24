package dashboard

import (
	"cmp"
	"math"
	"slices"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/recurring"
	"github.com/es94111/AssetPilot/server/internal/reports"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const (
	forecastDays = 30
	maxUpcoming  = 100 // 只列出最近的幾筆，合計仍包含全部
)

// scheduledImpact 是計算固定收支對帳戶影響的條件，金額是台幣。
type scheduledImpact struct {
	Amount          float64 `json:"amountTwd"`
	Fee             float64 `json:"fxFeeTwd"`
	Currency        string  `json:"recurringCurrency"`
	StoredRate      float64 `json:"storedFxRate"`
	AccountCurrency string  `json:"accountCurrency"`
	AccountRate     float64 `json:"currentAccountRate"`
}

// accountImpact 對應 getScheduledAccountImpactTwd：先換成帳戶幣別並捨入到小數第 2 位，
// 再用帳戶目前的匯率換回台幣，和帳戶餘額的算法一致。沒有可用的匯率時第二個值是 false。
func accountImpact(in scheduledImpact) (float64, bool, error) {
	code := func(s string) string { return textx.Upper(textx.Trim(cmp.Or(s, "TWD"))) }
	currency, accountCurrency := code(in.Currency), code(in.AccountCurrency)
	usable := func(rate float64) bool { return rate > 0 && !math.IsInf(rate, 0) }
	if in.Amount < 0 || !usable(in.AccountRate) || (currency != "TWD" && !usable(in.StoredRate)) {
		return 0, false, nil
	}
	amount, fee, rate := reports.Decimal(in.Amount), reports.Decimal(max(0, in.Fee)), reports.Decimal(in.AccountRate)
	divide := func(x, by *apd.Decimal) (*apd.Decimal, error) {
		var q apd.Decimal
		if _, err := money.Default.Quo(&q, x, by); err != nil {
			return nil, err
		}
		return money.RoundPlaces(&q, 2)
	}
	var err error
	switch {
	case currency != accountCurrency:
		amount, err = divide(amount, rate)
	case currency != "TWD":
		amount, err = divide(amount, reports.Decimal(in.StoredRate))
	}
	if err == nil && accountCurrency != "TWD" {
		fee, err = divide(fee, rate)
	}
	if err != nil {
		return 0, false, err
	}
	c := apd.MakeErrDecimal(money.Default)
	var total apd.Decimal
	c.Add(&total, amount, fee)
	c.Mul(&total, &total, rate)
	if err := c.Err(); err != nil {
		return 0, false, err
	}
	x, err := total.Float64()
	return x, err == nil, err
}

// schedule 對應 ScheduledCashInput。
type schedule struct {
	ID            string  `json:"id"`
	Type          string  `json:"type"`
	Amount        float64 `json:"amount"`
	Frequency     string  `json:"frequency"`
	StartDate     string  `json:"startDate"`
	LastGenerated string  `json:"lastGenerated"`
	Note          string  `json:"note"`
	Included      bool    `json:"included"`
}

// CashEvent 對應 ScheduledCashEvent，是一筆預計入帳的固定收支。
type CashEvent struct {
	ScheduleID string  `json:"scheduleId"`
	Type       string  `json:"type"`
	Amount     float64 `json:"amount"`
	Date       string  `json:"date"`
	Note       string  `json:"note"`
}

// CashOutlook 對應 ScheduledCashOutlook，是未來 30 天的銀行餘額預測。
type CashOutlook struct {
	Available              bool        `json:"available"`
	UnavailableReason      *string     `json:"unavailableReason"` // invalidDate、noBankAccounts、noSchedules 或 noCoveredSchedules
	Today                  string      `json:"today"`
	WindowStart            *string     `json:"windowStart"`
	WindowEnd              *string     `json:"windowEnd"`
	WindowDays             int         `json:"windowDays"`
	StartingBalance        float64     `json:"startingBalance"`
	ScheduledIncome        float64     `json:"scheduledIncome"`
	ScheduledExpense       float64     `json:"scheduledExpense"`
	ProjectedClosing       float64     `json:"projectedClosingBalance"`
	LowestProjected        float64     `json:"lowestProjectedBalance"`
	LowestBalanceDate      *string     `json:"lowestBalanceDate"`
	FirstShortfallDate     *string     `json:"firstShortfallDate"`
	FirstShortfallBalance  *float64    `json:"firstShortfallBalance"`
	ActiveScheduleCount    int         `json:"activeScheduleCount"`
	IncludedScheduleCount  int         `json:"includedScheduleCount"`
	UncoveredScheduleCount int         `json:"uncoveredScheduleCount"`
	OccurrenceCount        int         `json:"occurrenceCount"`
	UpcomingEvents         []CashEvent `json:"upcomingEvents"`
}

// ranks 是名稱的排序順位，由 rankNames 取得。
type ranks map[string]int64

func (r ranks) compare(a, b string) int { return cmp.Compare(r[a], r[b]) }

// cashOutlook 對應 buildScheduledCashOutlook。order 要有每個固定收支的備註與識別碼。
func cashOutlook(today string, days int, starting float64, bankAccounts int, schedules []schedule, order ranks) CashOutlook {
	out := CashOutlook{
		Today: today, WindowDays: max(1, min(days, 366)), StartingBalance: starting,
		ProjectedClosing: starting, LowestProjected: starting, ActiveScheduleCount: len(schedules), UpcomingEvents: []CashEvent{},
	}
	for _, s := range schedules {
		if s.Included {
			out.IncludedScheduleCount++
		}
	}
	out.UncoveredScheduleCount = out.ActiveScheduleCount - out.IncludedScheduleCount
	start, end := addDays(today, 1), addDays(today, out.WindowDays)
	if start == "" || end == "" {
		out.UnavailableReason = new("invalidDate")
		out.WindowStart, out.WindowEnd = optional(start), optional(end)
		return out
	}
	out.WindowStart, out.WindowEnd = &start, &end

	events := upcoming(today, end, out.WindowDays+2, schedules)
	slices.SortStableFunc(events, func(a, b CashEvent) int {
		return cmp.Or(cmp.Compare(a.Date, b.Date), cmp.Compare(a.Type, b.Type), order.compare(a.Note, b.Note), order.compare(a.ScheduleID, b.ScheduleID))
	})
	balance := starting
	if balance < 0 {
		out.FirstShortfallDate, out.FirstShortfallBalance = &today, new(balance)
	}
	// 同一天的收入與支出先互抵，再看當天結束時的餘額。
	for i := 0; i < len(events); {
		date, net := events[i].Date, 0.0
		for ; i < len(events) && events[i].Date == date; i++ {
			if e := events[i]; e.Type == "income" {
				out.ScheduledIncome += e.Amount
				net += e.Amount
			} else {
				out.ScheduledExpense += e.Amount
				net -= e.Amount
			}
		}
		balance += net
		if balance < out.LowestProjected {
			out.LowestProjected, out.LowestBalanceDate = balance, &date
		}
		if out.FirstShortfallDate == nil && balance < 0 {
			out.FirstShortfallDate, out.FirstShortfallBalance = &date, new(balance)
		}
	}
	out.ProjectedClosing, out.OccurrenceCount = balance, len(events)
	out.UpcomingEvents = events[:min(len(events), maxUpcoming)]
	switch {
	case bankAccounts <= 0:
		out.UnavailableReason = new("noBankAccounts")
	case len(schedules) == 0:
		out.UnavailableReason = new("noSchedules")
	case out.IncludedScheduleCount == 0:
		out.UnavailableReason = new("noCoveredSchedules")
	default:
		out.Available = true
	}
	return out
}

// upcoming 列出 today 之後（不含當天）到 end 為止的入帳。
func upcoming(today, end string, limit int, schedules []schedule) []CashEvent {
	events := []CashEvent{}
	for _, s := range schedules {
		if !s.Included || !(s.Amount > 0) {
			continue
		}
		for _, date := range recurring.DatesInWindow(recurring.Window{
			StartDate: s.StartDate, LastGenerated: s.LastGenerated, Frequency: s.Frequency, After: today, Through: end, Max: limit,
		}) {
			events = append(events, CashEvent{s.ID, s.Type, s.Amount, date, s.Note})
		}
	}
	return events
}

// addDays 對應 addDaysToIsoDate，日期無效時回傳空字串。
func addDays(date string, days int) string {
	if !usertime.ValidDate(date) {
		return ""
	}
	out, _ := usertime.AddDays(date, days)
	return out
}

func optional(s string) *string {
	if s == "" {
		return nil
	}
	return &s
}
