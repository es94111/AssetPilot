package accounts

import (
	"errors"
	"fmt"
	"math"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
)

const maxPeriods = 600 // 50 年，對應 MAX_REPAYMENT_PERIODS

type planRequest struct {
	name       string
	principal  float64
	annualRate float64 // 百分比，最多 4 位小數
	periods    int64
	startDate  string
	accountID  string // 沒有時是空字串
}

// parsePlan 對應 parseRepaymentPlanRequest。
func parsePlan(body jsin.Body) (planRequest, error) {
	name, err := planName(body["name"], "計畫名稱")
	if err != nil {
		return planRequest{}, err
	}
	principal, ok := wholeNumber(body["principal"], maxTargetAmount)
	if !ok {
		return planRequest{}, invalid("principal", fmt.Sprintf("本金必須為 1–%d 的正整數", maxTargetAmount))
	}
	rate := jsin.Number(body["annualRatePercent"])
	if !(rate >= 0 && rate <= 100) {
		return planRequest{}, invalid("annualRatePercent", "年利率必須介於 0–100 之間")
	}
	periods, ok := wholeNumber(body["periods"], maxPeriods)
	if !ok {
		return planRequest{}, invalid("periods", fmt.Sprintf("期數必須為 1–%d 的整數", maxPeriods))
	}
	start, ok := body["startDate"].(string)
	if !ok || !validGoalDate(start) {
		return planRequest{}, invalid("startDate", "首次應繳日格式無效（需為 YYYY-MM-DD）")
	}
	if rate, err = roundRate(rate); err != nil {
		return planRequest{}, err
	}
	in := planRequest{name, principal, rate, int64(periods), start, truthyText(body["accountId"])}
	if _, err := amortize(in.principal, in.annualRate, in.periods); err != nil {
		return planRequest{}, invalid("periods", "本金、年利率與期數的組合無法在每期四捨五入後清償，請調整利率或期數")
	}
	return in, nil
}

func roundRate(rate float64) (float64, error) {
	d, err := new(apd.Decimal).SetFloat64(rate + 0) // 加 0 讓 -0 變成 0
	if err != nil {
		return 0, err
	}
	if d, err = money.RoundPlaces(d, 4); err != nil {
		return 0, err
	}
	return d.Float64()
}

type installment struct {
	Period           int64   `json:"period"`
	Payment          float64 `json:"payment"`
	Principal        float64 `json:"principal"`
	Interest         float64 `json:"interest"`
	RemainingBalance float64 `json:"remainingBalance"`
}

type schedule struct {
	Principal         float64       `json:"principal"`
	Periods           int64         `json:"periods"`
	AnnualRatePercent float64       `json:"annualRatePercent"`
	MonthlyPayment    float64       `json:"monthlyPayment"`
	TotalPayment      float64       `json:"totalPayment"`
	TotalInterest     float64       `json:"totalInterest"`
	Payments          []installment `json:"payments"`
}

// powers 用來計算 (1 + 月利率) 的期數次方。decimal.js 的整數次方用 49 位以上的中間值計算，
// 最後才捨入到 20 位，每乘一次就捨入會差到最後一位。
var powers = func() *apd.Context {
	c := apd.BaseContext.WithPrecision(60)
	c.Rounding = apd.RoundHalfUp
	return c
}()

func growth(monthlyRate *apd.Decimal, periods int64) (*apd.Decimal, error) {
	var base apd.Decimal
	if _, err := money.Default.Add(&base, monthlyRate, apd.New(1, 0)); err != nil {
		return nil, err
	}
	result := apd.New(1, 0)
	c := apd.MakeErrDecimal(powers)
	for ; periods > 0; periods >>= 1 {
		if periods&1 == 1 {
			c.Mul(result, result, &base)
		}
		c.Mul(&base, &base, &base)
	}
	if err := c.Err(); err != nil {
		return nil, err
	}
	_, err := money.Default.Round(result, result)
	return result, err
}

func monthlyPayment(principal, rate *apd.Decimal, periods int64) (*apd.Decimal, error) {
	c := apd.MakeErrDecimal(money.Default)
	payment := new(apd.Decimal)
	if rate.IsZero() {
		c.Quo(payment, principal, apd.New(periods, 0))
	} else {
		g, err := growth(rate, periods)
		if err != nil {
			return nil, err
		}
		var less apd.Decimal
		c.Mul(payment, principal, rate)
		c.Mul(payment, payment, g)
		c.Sub(&less, g, apd.New(1, 0))
		c.Quo(payment, payment, &less)
	}
	if err := c.Err(); err != nil {
		return nil, err
	}
	return money.RoundPlaces(payment, 2)
}

// amortize 對應 buildAmortizationSchedule，本息平均攤還。每期先算利息並四捨五入到分，
// 其餘是本金，最後一期付清餘額，所以各期本金加起來一定等於本金。
//
// 錯誤文字會出現在 scheduleError 欄位，要和 Node 相同。
func amortize(principalValue, annualRate float64, periods int64) (schedule, error) {
	principal, err := new(apd.Decimal).SetFloat64(principalValue)
	if err != nil || principal.Form != apd.Finite || principal.Sign() <= 0 {
		return schedule{}, errors.New("buildAmortizationSchedule: principal 必須大於 0")
	}
	annual, err := new(apd.Decimal).SetFloat64(annualRate + 0)
	if err != nil || annual.Form != apd.Finite || annual.Sign() < 0 {
		return schedule{}, errors.New("buildAmortizationSchedule: annualRatePercent 不得為負")
	}
	if periods < 1 || periods > maxPeriods {
		return schedule{}, fmt.Errorf("buildAmortizationSchedule: periods 必須為 1–%d 的整數", maxPeriods)
	}
	var rate apd.Decimal
	c := apd.MakeErrDecimal(money.Default)
	c.Quo(&rate, annual, apd.New(100, 0))
	c.Quo(&rate, &rate, apd.New(12, 0))
	if err := c.Err(); err != nil {
		return schedule{}, err
	}
	monthly, err := monthlyPayment(principal, &rate, periods)
	if err != nil {
		return schedule{}, err
	}
	first, err := interestOn(principal, &rate)
	if err != nil {
		return schedule{}, err
	}
	if monthly.Cmp(first) <= 0 {
		return schedule{}, errors.New("buildAmortizationSchedule: 月付金不足以支付首期利息，無法按期清償")
	}
	out := schedule{Periods: periods, Payments: make([]installment, 0, periods)}
	var balance, totalPayment, totalInterest, final apd.Decimal
	balance.Set(principal)
	for period := int64(1); period <= periods; period++ {
		if balance.Sign() <= 0 {
			return schedule{}, errors.New("buildAmortizationSchedule: 四捨五入會在指定期數前清償，無法維持固定月付期程")
		}
		interest, err := interestOn(&balance, &rate)
		if err != nil {
			return schedule{}, err
		}
		var part apd.Decimal
		c.Sub(&part, monthly, interest)
		if period == periods || part.Cmp(&balance) >= 0 {
			part.Set(&balance)
		}
		c.Add(&final, &part, interest)
		c.Sub(&balance, &balance, &part)
		c.Add(&totalPayment, &totalPayment, &final)
		c.Add(&totalInterest, &totalInterest, interest)
		row := installment{Period: period}
		if err := errors.Join(c.Err(), cents(&final, &row.Payment), cents(&part, &row.Principal),
			cents(interest, &row.Interest), cents(&balance, &row.RemainingBalance)); err != nil {
			return schedule{}, err
		}
		out.Payments = append(out.Payments, row)
	}
	var over apd.Decimal
	c.Sub(&over, &final, monthly)
	if err := c.Err(); err != nil {
		return schedule{}, err
	}
	if over.Cmp(apd.New(periods, -2)) > 0 {
		return schedule{}, errors.New("buildAmortizationSchedule: 最後一期金額超出合理的四捨五入差額")
	}
	if out.AnnualRatePercent, err = roundRate(annualRate); err != nil {
		return schedule{}, err
	}
	return out, errors.Join(cents(principal, &out.Principal), cents(monthly, &out.MonthlyPayment),
		cents(&totalPayment, &out.TotalPayment), cents(&totalInterest, &out.TotalInterest))
}

func interestOn(balance, rate *apd.Decimal) (*apd.Decimal, error) {
	var interest apd.Decimal
	if _, err := money.Default.Mul(&interest, balance, rate); err != nil {
		return nil, err
	}
	return money.RoundPlaces(&interest, 2)
}

// cents 四捨五入到小數第 2 位後存進 to。
func cents(d *apd.Decimal, to *float64) error {
	rounded, err := money.RoundPlaces(d, 2)
	if err != nil {
		return err
	}
	*to, err = rounded.Float64()
	return err
}

// planProgress 對應 RepaymentProgress。金額都依攤還表推算，不代表使用者已經付款。
type planProgress struct {
	ElapsedPeriods    int64   `json:"elapsedPeriods"`
	RemainingPeriods  int64   `json:"remainingPeriods"`
	ElapsedPrincipal  float64 `json:"elapsedPrincipal"`
	RemainingBalance  float64 `json:"remainingBalance"`
	ElapsedInterest   float64 `json:"elapsedInterest"`
	RemainingInterest float64 `json:"remainingInterest"`
	NextDueDate       *string `json:"nextDueDate"`
	NextPaymentAmount float64 `json:"nextPaymentAmount"`
	FinalDueDate      string  `json:"finalDueDate"`
	ScheduleComplete  bool    `json:"scheduleComplete"`
	ProgressPercent   float64 `json:"progressPercent"`
}

// progressOf 對應 computeRepaymentProgress，每月一期，從首次應繳日推算已到期的期數。
func progressOf(startDate, today string, s schedule) (planProgress, error) {
	p := planProgress{FinalDueDate: addMonths(startDate, s.Periods-1)}
	for p.ElapsedPeriods < s.Periods && addMonths(startDate, p.ElapsedPeriods) <= today {
		p.ElapsedPeriods++
	}
	p.RemainingPeriods = s.Periods - p.ElapsedPeriods
	p.ScheduleComplete = p.RemainingPeriods == 0
	if !p.ScheduleComplete {
		p.NextDueDate = new(addMonths(startDate, p.ElapsedPeriods))
		p.NextPaymentAmount = s.Payments[p.ElapsedPeriods].Payment
	}
	var principal, interest, value apd.Decimal
	c := apd.MakeErrDecimal(money.Default)
	add := func(sum *apd.Decimal, amount float64) error {
		if _, err := value.SetFloat64(amount); err != nil {
			return err
		}
		c.Add(sum, sum, &value)
		return c.Err()
	}
	for _, row := range s.Payments[:p.ElapsedPeriods] {
		if err := errors.Join(add(&principal, row.Principal), add(&interest, row.Interest)); err != nil {
			return planProgress{}, err
		}
	}
	err := errors.Join(cents(&principal, &p.ElapsedPrincipal), cents(&interest, &p.ElapsedInterest))
	principal.Negative, interest.Negative = !principal.IsZero(), !interest.IsZero()
	err = errors.Join(err, add(&principal, s.Principal), add(&interest, s.TotalInterest),
		cents(&principal, &p.RemainingBalance), cents(&interest, &p.RemainingInterest))
	var percent apd.Decimal
	c.Quo(&percent, apd.New(p.ElapsedPeriods, 0), apd.New(s.Periods, 0))
	c.Mul(&percent, &percent, apd.New(100, 0))
	if err = errors.Join(err, c.Err()); err != nil {
		return planProgress{}, err
	}
	rounded, err := money.RoundPlaces(&percent, 1)
	if err != nil {
		return planProgress{}, err
	}
	p.ProgressPercent, err = rounded.Float64()
	p.RemainingBalance, p.RemainingInterest = math.Max(0, p.RemainingBalance), math.Max(0, p.RemainingInterest)
	return p, err
}

// addMonths 對應 addMonthsClamped，沒有那一天時用月底。不是日期時原樣回傳。
func addMonths(date string, months int64) string {
	at, err := goalDate(date)
	if err != nil {
		return date
	}
	month := at.AddDate(0, int(months), 1-at.Day())
	last := month.AddDate(0, 1, -1).Day()
	return month.AddDate(0, 0, min(at.Day(), last)-1).Format("2006-01-02")
}
