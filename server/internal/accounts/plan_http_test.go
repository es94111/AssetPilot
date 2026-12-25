package accounts

import (
	"fmt"
	"math"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const plansPath = "/api/repayment-plans"

// 對應 goalsApi.test.ts：自動產生攤還表。
func TestPlanSchedule(t *testing.T) {
	a := newSite(t)
	a.account("jia", "bank", "銀行", 0, "2026-01-01")
	created := a.ok(201, "POST", plansPath, `{"name":" 信貸 ","principal":"240000","annualRatePercent":6,"periods":24,"startDate":"2026-01-15","accountId":"bank"}`)
	id := created["id"].(string)
	same(t, "新增結果", created, fmt.Sprintf(`{"ok":true,"id":%q,"createdAt":1786766400000}`, id))
	plan := a.ok(200, "GET", plansPath+"/"+id, "")
	payments := plan["schedule"].(object)["payments"].([]any)
	var principal float64
	for _, p := range payments {
		principal += p.(object)["principal"].(float64)
	}
	if last := payments[len(payments)-1].(object); len(payments) != 24 || last["remainingBalance"] != 0.0 || math.Abs(principal-240_000) > 0.01 {
		t.Errorf("攤還表有 %d 期，本金合計 %v，最後一期 %v", len(payments), principal, last)
	}
	same(t, "第一期", payments[0], `{"period":1,"payment":10636.95,"principal":9436.95,"interest":1200,"remainingBalance":230563.05}`)
	delete(plan["schedule"].(object), "payments")
	// 到 8 月 15 日為止已到期 8 期，今天到期的也算。
	for key, want := range map[string]any{
		"name": "信貸", "principal": 240_000.0, "annualRatePercent": 6.0, "periods": 24.0, "startDate": "2026-01-15", "accountId": "bank",
		"finalDueDate": "2027-12-15", "elapsedPeriods": 8.0, "remainingPeriods": 16.0, "nextDueDate": "2026-09-15", "monthlyPayment": 10636.95,
		"nextPaymentAmount": 10636.95, "scheduleValid": true, "scheduleError": nil, "scheduleComplete": false, "progressPercent": 33.3,
		"createdAt": 1786766400000.0, "updatedAt": 1786766400000.0,
	} {
		if plan[key] != want {
			t.Errorf("%s 是 %v，應為 %v", key, plan[key], want)
		}
	}
	if len(plan) != 26 {
		t.Errorf("回應有 %d 個欄位，應為 26 個：%v", len(plan), plan)
	}
}

// 無效舊計畫不會阻斷整份清單。
func TestPlanListKeepsInvalidPlan(t *testing.T) {
	a := newSite(t)
	testdb.Exec(t, a.s, `INSERT INTO repayment_plans (id, user_id, name, principal, annual_rate, periods, start_date, account_id, created_at, updated_at) VALUES
		('legacy', 'jia', '舊版不可攤還計畫', 1000000, 100, 600, '2026-01-31', '', 1, 2), ('fine', 'jia', '零利率', 1000, 0, 3, '2026-06-30', NULL, 2, 2),
		('other', 'yi', '別人的', 1000, 0, 3, '2026-06-30', '', 1, 1)`)
	_, out := a.send(request("jia", "GET", plansPath, ""))
	same(t, "計畫清單", out, `[
		{"id":"legacy","name":"舊版不可攤還計畫","startDate":"2026-01-31","accountId":null,"principal":1000000,"annualRatePercent":100,"periods":600,
		 "monthlyPayment":0,"totalPayment":0,"totalInterest":0,"scheduleValid":false,
		 "scheduleError":"buildAmortizationSchedule: 月付金不足以支付首期利息，無法按期清償",
		 "elapsedPeriods":0,"remainingPeriods":600,"elapsedPrincipal":0,"remainingBalance":1000000,"elapsedInterest":0,"remainingInterest":0,
		 "nextDueDate":"2026-01-31","nextPaymentAmount":0,"finalDueDate":"2075-12-31","scheduleComplete":false,"progressPercent":0,"createdAt":1,"updatedAt":2},
		{"id":"fine","name":"零利率","startDate":"2026-06-30","accountId":null,"principal":1000,"annualRatePercent":0,"periods":3,
		 "monthlyPayment":333.33,"totalPayment":1000,"totalInterest":0,"scheduleValid":true,"scheduleError":null,
		 "elapsedPeriods":2,"remainingPeriods":1,"elapsedPrincipal":666.66,"remainingBalance":333.34,"elapsedInterest":0,"remainingInterest":0,
		 "nextDueDate":"2026-08-30","nextPaymentAmount":333.34,"finalDueDate":"2026-08-30","scheduleComplete":false,"progressPercent":66.7,"createdAt":2,"updatedAt":2}]`)
	a.want(409, `{"error":"此計畫目前無法產生有效攤還表，請編輯計畫調整本金、年利率或期數","code":"InvalidRepaymentSchedule"}`, "GET", plansPath+"/legacy", "")
	a.want(404, `{"error":"還款計畫不存在或無權限","code":"NotFound"}`, "GET", plansPath+"/other", "")
}

// 輸入檢查的完整案例由標準答案核對，這裡確認路由有接上、順序正確，而且不寫入。
func TestPlanRejected(t *testing.T) {
	a := newSite(t)
	a.account("yi", "other", "銀行", 0, "2026-01-01")
	noAccount := validation("accountId", "帳戶不存在或無權限")
	valid := `{"name":"a","principal":1000,"periods":12,"startDate":"2026-01-01"`
	a.want(400, validation("name", "計畫名稱為必填"), "POST", plansPath, `壞掉的 JSON`)
	a.want(400, validation("startDate", "首次應繳日格式無效（需為 YYYY-MM-DD）"), "POST", plansPath, `{"name":"a","principal":1000,"periods":12,"startDate":"2026-02-30","accountId":"other"}`)
	a.want(400, noAccount, "POST", plansPath, valid+`,"accountId":"other"}`)
	if a.count("repayment_plans") != 0 {
		t.Error("被拒絕的計畫不能寫入")
	}
	id := a.ok(201, "POST", plansPath, valid+`}`)["id"].(string)
	notFound := `{"error":"還款計畫不存在或無權限","code":"NotFound"}`
	a.want(404, notFound, "PUT", plansPath+"/nope", `{}`) // 不存在排在輸入檢查前面
	a.want(400, validation("name", "計畫名稱為必填"), "PUT", plansPath+"/"+id, `{}`)
	a.want(400, noAccount, "PUT", plansPath+"/"+id, valid+`,"accountId":"nope"}`)
	for _, method := range []string{"PUT", "DELETE"} { // 他人 404
		if status, out := a.send(request("yi", method, plansPath+"/"+id, valid+"}")); status != 404 {
			t.Errorf("別人 %s 得到 %d %v", method, status, out)
		}
	}
	a.want(200, `{"ok":true}`, "DELETE", plansPath+"/"+id, "") // 本人可刪除
	a.want(404, notFound, "GET", plansPath+"/"+id, "")
	a.want(404, notFound, "DELETE", plansPath+"/"+id, "")
}

// 更新後攤還表隨之重算。
func TestPlanUpdate(t *testing.T) {
	a := newSite(t)
	a.account("jia", "bank", "銀行", 0, "2026-01-01")
	testdb.Exec(t, a.s, `INSERT INTO repayment_plans (id, user_id, name, principal, annual_rate, periods, start_date, account_id, created_at, updated_at)
		VALUES ('car', 'jia', '車貸', 600000, 3, 60, '2026-03-01', '', 1, 1)`)
	got := a.ok(200, "PUT", plansPath+"/car", `{"name":"車貸（增貸）","principal":720000,"annualRatePercent":2.99995,"periods":48,"startDate":"2026-03-01","accountId":"bank"}`)
	payments := got["schedule"].(object)["payments"].([]any)
	if got["name"] != "車貸（增貸）" || got["principal"] != 720_000.0 || got["annualRatePercent"] != 3.0 || len(payments) != 48 ||
		got["finalDueDate"] != "2030-02-01" || got["accountId"] != "bank" || got["createdAt"] != 1.0 || got["updatedAt"] != 1786766400000.0 {
		t.Errorf("更新後得到 %v", got)
	}
	if row := testdb.One[string](t, a.s, "SELECT concat_ws('|', name, principal, annual_rate, periods, start_date, account_id, created_at) FROM repayment_plans"); row != "車貸（增貸）|720000|3|48|2026-03-01|bank|1" {
		t.Errorf("存成 %s", row)
	}
}

// 對應 goalsApi.test.ts 的已存金額：綁定帳戶看餘額，綁定分類看建立日起的支出，都不算未來的交易。
func TestGoalContributions(t *testing.T) {
	a := newSite(t)
	a.account("jia", "saving", "銀行", 250_000, "2026-01-01")
	a.account("jia", "debt", "信用卡", 0, "2026-01-01")
	a.account("jia", "usd", "銀行", 100, "2026-01-01", "currency = 'USD'")
	a.account("yi", "other", "銀行", 999, "2026-01-01")
	testdb.Exec(t, a.s, "INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at) VALUES ('jia', 'USD', '30.125', 1)")
	testdb.Exec(t, a.s, `INSERT INTO categories (id, user_id, name, type, parent_id) VALUES
		('study', 'jia', '教育金', 'expense', ''), ('books', 'jia', '書', 'expense', 'study')`)
	a.entry("jia", "before", "income", 40_000, "2026-08-01", "saving") // 起算日當天的算原本就有
	a.entry("jia", "after", "income", 7_000, "2026-08-02", "saving")
	a.entry("jia", "future", "income", 50_000, "2099-01-01", "saving")
	a.entry("jia", "spent", "expense", 5000, "2026-08-15", "debt")
	a.entry("jia", "usd1", "income", 100, "2026-08-01", "usd") // 台幣交易，換成 3.32 美元
	for i, c := range []struct {
		category, date string
		amount         float64
		skip           int
	}{
		{"study", "2026-08-15", 12_000, 0}, {"books", "2026-08-10", 500, 0},
		{"study", "2026-08-15", 99_999, 1}, {"study", "2099-01-01", 88_000, 0}, {"study", "2026-07-31", 77_000, 0},
	} {
		a.entry("jia", fmt.Sprint("c", i), "expense", c.amount, c.date, "", "category_id = '"+c.category+"'", fmt.Sprint("exclude_from_stats = ", c.skip))
	}
	for i, c := range []struct {
		name, account, category string
		want                    float64
		start                   any
	}{
		{"帳戶餘額，未來收入不得提前計入", "saving", "", 297_000, 290_000.0},
		{"負數餘額不得成為負儲蓄進度", "debt", "", 0, 0.0},
		{"外幣帳戶換成台幣整數", "usd", "", 3113, 3113.0},
		{"別人的帳戶", "other", "", 0, nil},
		{"分類支出，包含子分類、不含排除統計與起算日前", "", "study", 12_500, 0.0},
		{"沒有綁定", "", "", 0, nil},
	} {
		id := fmt.Sprint("goal", i)
		testdb.Exec(t, a.s, `INSERT INTO savings_goals (id, user_id, name, target_amount, target_date, start_date, account_id, category_id, created_at, updated_at)
			VALUES ($1, 'jia', $2, 500000, '2027-12-31', '2026-08-01', $3, $4, $5, 1)`, id, c.name, c.account, c.category, i)
		goal, ok, err := FindGoal(t.Context(), a.s.Pool, "jia", id)
		if err != nil || !ok {
			t.Fatal(ok, err)
		}
		view, err := ViewGoal(t.Context(), a.s.Pool, "jia", goal, "2026-08-15")
		if err != nil {
			t.Fatal(err)
		}
		var start any
		if view.SavedAtStart != nil {
			start = *view.SavedAtStart
		}
		if start != c.start {
			t.Errorf("%s設定目標時已有 %v，應為 %v", c.name, start, c.start)
		}
		if view.ContributedAmount != c.want || view.RemainingAmount != 500_000-c.want || view.Name != c.name || deref(view.AccountID) != c.account || deref(view.CategoryID) != c.category {
			t.Errorf("%s得到 %+v，已存應為 %v", c.name, view, c.want)
		}
	}
	if _, ok, err := FindGoal(t.Context(), a.s.Pool, "yi", "goal0"); ok || err != nil {
		t.Errorf("別人的目標得到 %v, %v", ok, err)
	}
	reminders, err := GoalReminders(t.Context(), a.s.Pool, "jia", "2026-12-31", 3)
	if err != nil || len(reminders) != 3 || reminders[0].ShortfallAmount < reminders[2].ShortfallAmount {
		t.Errorf("提醒得到 %+v, %v", reminders, err)
	}
}

func TestOverseasFee(t *testing.T) {
	a := newSite(t)
	a.account("jia", "card", "信用卡", 0, "2026-01-01", "overseas_fee_rate = 1.5")
	a.account("jia", "legacy", "信用卡", 0, "2026-01-01", "overseas_fee_rate = 1.5", "category = ''")
	a.account("jia", "free", "信用卡", 0, "2026-01-01", "overseas_fee_rate = NULL")
	a.account("jia", "bank", "銀行", 0, "2026-01-01", "overseas_fee_rate = 1.5")
	for _, c := range []struct {
		name string
		in   FeeInput
		want float64
	}{
		{"信用卡外幣", FeeInput{"card", "usd", 1000, nil}, 15},
		{"四捨五入", FeeInput{"legacy", "USD", 1100, " "}, 17},
		{"台幣", FeeInput{"card", "TWD", 1000, nil}, 0},
		{"沒有設定費率", FeeInput{"free", "USD", 1000, nil}, 0},
		{"不是信用卡", FeeInput{"bank", "USD", 1000, nil}, 0},
		{"帳戶不存在", FeeInput{"nope", "USD", 1000, nil}, 0},
		{"沒有帳戶", FeeInput{"", "USD", 1000, nil}, 0},
		{"使用者填 0", FeeInput{"card", "USD", 1000, 0.0}, 0},
		{"使用者填的優先", FeeInput{"bank", "TWD", 1000, "12.5"}, 13},
		{"負數", FeeInput{"card", "USD", 1000, -5.0}, 0},
		{"看不懂", FeeInput{"card", "USD", 1000, "abc"}, 0},
	} {
		if got, err := OverseasFee(t.Context(), a.s.Pool, "jia", c.in); err != nil || got != c.want {
			t.Errorf("%s得到 %v, %v，應為 %v", c.name, got, err, c.want)
		}
	}
}
