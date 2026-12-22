package golden

import (
	"encoding/json/jsontext"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/accounts"
)

func TestSavingsGoalProgress(t *testing.T) {
	cases := load[struct {
		Scenario string
		Input    struct {
			StartDate, TargetDate, Today    string
			TargetAmount, ContributedAmount jsontext.Value
		}
		Out jsontext.Value
	}](t, "savings-goal")
	if len(cases) != 2017 {
		t.Fatalf("savings-goal 有 %d 筆，應有 2,000 筆加 17 筆具名案例", len(cases))
	}
	for i, c := range cases {
		in := c.Input
		got, err := accounts.ComputeGoalProgress(accounts.SavingsGoal{
			StartDate: in.StartDate, TargetDate: in.TargetDate, Today: in.Today,
			TargetAmount:      fixtureDecimal(t, in.TargetAmount),
			ContributedAmount: fixtureDecimal(t, in.ContributedAmount),
		})
		if err != nil {
			t.Fatalf("第 %d 組 %s 計算失敗：%v", i, c.Scenario, err)
		}
		checkJSON(t, i, c.Scenario, got, c.Out)
	}
}
