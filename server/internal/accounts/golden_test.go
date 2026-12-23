package accounts

import (
	"encoding/json/jsontext"
	"encoding/json/v2"
	"errors"
	"reflect"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

func TestAccountKindGolden(t *testing.T) {
	t.Parallel()
	for i, c := range golden.Load[struct {
		Icon, Type                             string
		Category                               any
		IconOut, FromType, ToType, CategoryOut string
	}](t, "account-kind") {
		got := [...]string{NormalizeIcon(c.Icon), CategoryFromType(c.Type), TypeFromCategory(text(c.Category)), CategoryOf(c.Category, c.Type)}
		if want := [...]string{c.IconOut, c.FromType, c.ToType, c.CategoryOut}; got != want {
			t.Fatalf("第 %d 組 %+v 得到 %q", i, c, got)
		}
	}
}

func TestClosingDayGolden(t *testing.T) {
	t.Parallel()
	for i, c := range golden.Load[struct {
		Value any
		Out   *int64
	}](t, "closing-day") {
		if got := ParseClosingDay(c.Value); !reflect.DeepEqual(got, c.Out) {
			t.Fatalf("第 %d 組 %v 得到 %d，應為 %d", i, c.Value, deref(got), deref(c.Out))
		}
	}
}

func TestStatementCycleGolden(t *testing.T) {
	t.Parallel()
	optional := func(c Cycle, ok bool) *Cycle {
		if !ok {
			return nil
		}
		return &c
	}
	for i, c := range golden.Load[struct {
		Day            *int64
		Today          string
		Count          int
		Cycle, Payment *Cycle
		Cycles         []Cycle
	}](t, "statement-cycle") {
		if got := optional(StatementCycle(c.Day, c.Today)); !reflect.DeepEqual(got, c.Cycle) {
			t.Fatalf("第 %d 組 %s 的帳單得到 %+v，應為 %+v", i, c.Today, got, c.Cycle)
		}
		if got := optional(PaymentWindow(c.Day, c.Today)); !reflect.DeepEqual(got, c.Payment) {
			t.Fatalf("第 %d 組 %s 的繳款期間得到 %+v，應為 %+v", i, c.Today, got, c.Payment)
		}
		if got := StatementCycles(c.Day, c.Today, c.Count); !reflect.DeepEqual(got, c.Cycles) {
			t.Fatalf("第 %d 組 %s 往前 %d 期得到 %+v，應為 %+v", i, c.Today, c.Count, got, c.Cycles)
		}
	}
}

func TestDeltaGolden(t *testing.T) {
	t.Parallel()
	for i, c := range golden.Load[struct {
		Type, Currency, Account     string
		Amount, Original, Rate, Out float64
	}](t, "account-delta") {
		if got := Delta(Entry{c.Type, c.Amount, c.Currency, c.Original}, c.Account, c.Rate); got != c.Out {
			t.Fatalf("第 %d 組 %+v 得到 %v", i, c, got)
		}
	}
}

func TestAmortizationGolden(t *testing.T) {
	t.Parallel()
	for i, c := range golden.Load[struct {
		Principal, AnnualRatePercent float64
		Periods                      int64
		StartDate, Today, Error      string
		Out                          struct {
			Schedule schedule
			Progress planProgress
			Payments [][5]float64
		}
	}](t, "amortization") {
		s, err := amortize(c.Principal, c.AnnualRatePercent, c.Periods)
		if c.Error != "" || err != nil {
			if err == nil || err.Error() != c.Error {
				t.Fatalf("第 %d 組 %v、%v%%、%d 期的錯誤是 %v，應為 %q", i, c.Principal, c.AnnualRatePercent, c.Periods, err, c.Error)
			}
			continue
		}
		progress, err := progressOf(c.StartDate, c.Today, s)
		if err != nil {
			t.Fatal(err)
		}
		rows := make([][5]float64, len(s.Payments))
		for j, p := range s.Payments {
			rows[j] = [5]float64{float64(p.Period), p.Payment, p.Principal, p.Interest, p.RemainingBalance}
		}
		s.Payments = nil
		if !reflect.DeepEqual(s, c.Out.Schedule) || !reflect.DeepEqual(rows, c.Out.Payments) {
			t.Fatalf("第 %d 組 %v、%v%%、%d 期的攤還表得到 %+v，應為 %+v", i, c.Principal, c.AnnualRatePercent, c.Periods, s, c.Out.Schedule)
		}
		if !reflect.DeepEqual(progress, c.Out.Progress) {
			t.Fatalf("第 %d 組 %s 起算、今天 %s 得到 %+v，應為 %+v", i, c.StartDate, c.Today, progress, c.Out.Progress)
		}
	}
}

// checkRequest 比對輸入檢查的結果。Node 的失敗結果只有 error 和 field，code 由路由加上。
func checkRequest(t *testing.T, i int, input jsin.Body, got map[string]any, err error, want jsontext.Value) {
	t.Helper()
	if err != nil {
		var reject *httpapi.RejectError
		if !errors.As(err, &reject) || reject.Response.Status != 400 {
			t.Fatalf("第 %d 組 %v 的錯誤不是 400：%v", i, input, err)
		}
		got = nil
		if err := json.Unmarshal(reject.Response.Body, &got); err != nil {
			t.Fatal(err)
		}
		if got["code"] != "ValidationError" {
			t.Fatalf("第 %d 組的 code 是 %v", i, got["code"])
		}
		delete(got, "code")
	}
	var expected map[string]any
	if err := json.Unmarshal(want, &expected); err != nil {
		t.Fatal(err)
	}
	if !reflect.DeepEqual(got, expected) {
		t.Fatalf("第 %d 組 %v 得到 %v，應為 %v", i, input, got, expected)
	}
}

func orNull(s string) any {
	if s == "" {
		return nil
	}
	return s
}

func TestPlanRequestGolden(t *testing.T) {
	t.Parallel()
	for i, c := range golden.Load[struct {
		Input jsin.Body
		Out   jsontext.Value
	}](t, "plan-request") {
		in, err := parsePlan(c.Input)
		checkRequest(t, i, c.Input, map[string]any{
			"name": in.name, "principal": in.principal, "annualRatePercent": in.annualRate,
			"periods": float64(in.periods), "startDate": in.startDate, "accountId": orNull(in.accountID),
		}, err, c.Out)
	}
}

func TestGoalRequestGolden(t *testing.T) {
	t.Parallel()
	for i, c := range golden.Load[struct {
		Input jsin.Body
		Out   jsontext.Value
	}](t, "goal-request") {
		in, err := ParseGoalRequest(c.Input)
		checkRequest(t, i, c.Input, map[string]any{
			"name": in.Name, "targetAmount": in.TargetAmount, "targetDate": in.TargetDate,
			"accountId": orNull(in.AccountID), "categoryId": orNull(in.CategoryID),
		}, err, c.Out)
	}
}

func TestGoalRemindersGolden(t *testing.T) {
	t.Parallel()
	for i, c := range golden.Load[struct {
		Goals []struct {
			ID, Name string
			Progress GoalProgress
		}
		Limit int
		Out   []GoalReminder
	}](t, "goal-reminders") {
		views := make([]GoalView, len(c.Goals))
		for j, g := range c.Goals {
			views[j] = GoalView{ID: g.ID, Name: g.Name, GoalProgress: g.Progress}
		}
		if got := pickReminders(views, c.Limit); !reflect.DeepEqual(got, c.Out) {
			t.Fatalf("第 %d 組得到 %+v，應為 %+v", i, got, c.Out)
		}
	}
}
