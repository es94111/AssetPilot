// Package accounts 提供帳戶與儲蓄目標的純計算。
package accounts

import (
	"errors"
	"time"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/money"
)

// SavingsGoal 的日期是呼叫端依使用者時區取得的當地日期。
type SavingsGoal struct {
	StartDate, TargetDate, Today    string
	TargetAmount, ContributedAmount *apd.Decimal
}

// GoalProgress 對應 SavingsGoalProgress。只在回傳 JSON 數值前轉換為 float64。
type GoalProgress struct {
	TargetDate              string  `json:"targetDate"`
	TargetAmount            float64 `json:"targetAmount"`
	ContributedAmount       float64 `json:"contributedAmount"`
	RemainingAmount         float64 `json:"remainingAmount"`
	ProgressPercent         float64 `json:"progressPercent"`
	ExpectedAmount          float64 `json:"expectedAmount"`
	ShortfallAmount         float64 `json:"shortfallAmount"`
	Behind                  bool    `json:"behind"`
	Achieved                bool    `json:"achieved"`
	Overdue                 bool    `json:"overdue"`
	DaysRemaining           int64   `json:"daysRemaining"`
	RequiredDailyAmount     float64 `json:"requiredDailyAmount"`
	ProjectedCompletionDate *string `json:"projectedCompletionDate"`
}

func goalDate(s string) (time.Time, error) {
	d, err := time.Parse(time.DateOnly, s)
	if err != nil {
		return time.Time{}, err
	}
	// Date.UTC 將 0 到 99 年當成 1900 到 1999 年。
	if d.Year() < 100 {
		d = d.AddDate(1900, 0, 0)
	}
	return d, nil
}

func goalDays(from, to time.Time) int64 {
	// 日期均為 UTC 零時。相差超過約 292 年時 time.Duration 會飽和。
	return (to.Unix() - from.Unix()) / 86400
}

// ComputeGoalProgress 對應 lib/savingsGoal.ts 的 computeGoalProgress。
func ComputeGoalProgress(in SavingsGoal) (GoalProgress, error) {
	target, saved := in.TargetAmount, in.ContributedAmount
	if target == nil || saved == nil || target.Form != apd.Finite || saved.Form != apd.Finite || target.Sign() < 0 {
		return GoalProgress{}, errors.New("invalid savings goal amounts")
	}
	if saved.Sign() < 0 {
		saved = apd.New(0, 0)
	}
	start, err := goalDate(in.StartDate)
	if err != nil {
		return GoalProgress{}, err
	}
	end, err := goalDate(in.TargetDate)
	if err != nil {
		return GoalProgress{}, err
	}
	today, err := goalDate(in.Today)
	if err != nil {
		return GoalProgress{}, err
	}
	total := max(1, goalDays(start, end))
	elapsed := min(max(0, goalDays(start, today)), total)
	until := goalDays(today, end)

	// 先用原始金額判斷狀態，避免把顯示為 100% 的未達標目標誤判成已達標。
	c := apd.MakeErrDecimal(money.Default)
	var expected, remaining, shortfall, percent, daily apd.Decimal
	c.Mul(&expected, target, apd.New(elapsed, 0))
	c.Quo(&expected, &expected, apd.New(total, 0))
	if saved.Cmp(target) < 0 {
		c.Sub(&remaining, target, saved)
	}
	achieved := target.Sign() > 0 && saved.Cmp(target) >= 0
	behind := !achieved && saved.Cmp(&expected) < 0
	if behind {
		c.Sub(&shortfall, &expected, saved)
	}
	if achieved {
		percent.SetInt64(100)
	} else if target.Sign() > 0 {
		c.Quo(&percent, saved, target)
		c.Mul(&percent, &percent, apd.New(100, 0))
	}
	if until > 0 {
		c.Quo(&daily, &remaining, apd.New(until, 0))
	}
	if err := c.Err(); err != nil {
		return GoalProgress{}, err
	}
	out := GoalProgress{
		TargetDate: in.TargetDate, Behind: behind, Achieved: achieved,
		Overdue: !achieved && until < 0, DaysRemaining: max(0, until),
	}
	if achieved {
		out.ProjectedCompletionDate = &in.Today
	} else if elapsed > 0 && saved.Sign() > 0 {
		out.ProjectedCompletionDate, err = projectGoalDate(today, elapsed, saved, &remaining)
		if err != nil {
			return GoalProgress{}, err
		}
	}
	for _, field := range []struct {
		value  *apd.Decimal
		places int32
		dest   *float64
	}{
		{target, 2, &out.TargetAmount},
		{saved, 2, &out.ContributedAmount},
		{&remaining, 2, &out.RemainingAmount},
		{&percent, 1, &out.ProgressPercent},
		{&expected, 2, &out.ExpectedAmount},
		{&shortfall, 2, &out.ShortfallAmount},
		{&daily, 2, &out.RequiredDailyAmount},
	} {
		rounded, err := money.RoundPlaces(field.value, field.places)
		if err != nil {
			return GoalProgress{}, err
		}
		*field.dest, err = rounded.Float64()
		if err != nil {
			return GoalProgress{}, err
		}
	}
	return out, nil
}

func projectGoalDate(today time.Time, elapsed int64, saved, remaining *apd.Decimal) (*string, error) {
	c := apd.MakeErrDecimal(money.Default)
	var pace, days apd.Decimal
	c.Quo(&pace, saved, apd.New(elapsed, 0))
	c.Quo(&days, remaining, &pace)
	if err := c.Err(); err != nil {
		return nil, err
	}
	// 先檢查四位數年份上限。極低的日均儲蓄可能讓天數超過 int64。
	last := time.Date(9999, 12, 31, 0, 0, 0, 0, time.UTC)
	if days.Cmp(apd.New(goalDays(today, last), 0)) > 0 {
		return nil, nil
	}
	n, err := money.CeilInt64(&days)
	if err != nil {
		return nil, err
	}
	date := today.AddDate(0, 0, int(n)).Format(time.DateOnly)
	return &date, nil
}
