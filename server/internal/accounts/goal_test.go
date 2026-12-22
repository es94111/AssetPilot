package accounts

import (
	"testing"

	"github.com/cockroachdb/apd/v3"
)

func TestGoalDateRange(t *testing.T) {
	goal := SavingsGoal{
		StartDate: "2024-02-28", Today: "2024-02-29", TargetDate: "9999-12-31",
		TargetAmount: apd.New(10, 0), ContributedAmount: apd.New(3, 0),
	}
	got, err := ComputeGoalProgress(goal)
	if err != nil {
		t.Fatal(err)
	}
	if got.DaysRemaining != 2913114 || got.ProjectedCompletionDate == nil || *got.ProjectedCompletionDate != "2024-03-03" {
		t.Fatalf("跨世紀天數或未滿一天進位錯誤：%+v", got)
	}
	// 達標所需天數甚至超過 int64 時，其他欄位也要能照常回傳。
	goal.ContributedAmount = apd.New(1, -20)
	got, err = ComputeGoalProgress(goal)
	if err != nil || got.ProjectedCompletionDate != nil || got.RemainingAmount != 10 || !got.Behind {
		t.Fatalf("無法預估的目標：%+v, %v", got, err)
	}
}

func TestGoalDateUTCTwoDigitYear(t *testing.T) {
	goal := SavingsGoal{
		StartDate: "0099-12-29", Today: "0099-12-30", TargetDate: "2000-01-02",
		TargetAmount: apd.New(4, 0), ContributedAmount: apd.New(1, 0),
	}
	got, err := ComputeGoalProgress(goal)
	if err != nil || got.DaysRemaining != 3 || got.ProjectedCompletionDate == nil || *got.ProjectedCompletionDate != "2000-01-02" {
		t.Fatalf("與 Date.UTC 的年份處理不同：%+v, %v", got, err)
	}
}

func TestInvalidGoalInput(t *testing.T) {
	goal := SavingsGoal{
		StartDate: "2024-02-28", Today: "2024-02-30", TargetDate: "2024-03-01",
		TargetAmount: apd.New(10, 0), ContributedAmount: apd.New(1, 0),
	}
	if _, err := ComputeGoalProgress(goal); err == nil {
		t.Fatal("接受不存在的日期")
	}
	goal.Today = "2024-02-29"
	goal.ContributedAmount = &apd.Decimal{Form: apd.NaN}
	if _, err := ComputeGoalProgress(goal); err == nil {
		t.Fatal("接受非有限金額")
	}
}
