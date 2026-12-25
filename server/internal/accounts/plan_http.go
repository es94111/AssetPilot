package accounts

import (
	"context"
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const noPlan = "還款計畫不存在或無權限"

// PlanView 是網頁與 MCP 共用的還款計畫摘要，不含逐期攤還表。
type PlanView struct {
	planProgress
	ID                string  `json:"id"`
	Name              string  `json:"name"`
	StartDate         string  `json:"startDate"`
	AccountID         *string `json:"accountId"`
	Principal         float64 `json:"principal"`
	AnnualRatePercent float64 `json:"annualRatePercent"`
	Periods           int64   `json:"periods"`
	MonthlyPayment    float64 `json:"monthlyPayment"`
	TotalPayment      float64 `json:"totalPayment"`
	TotalInterest     float64 `json:"totalInterest"`
	ScheduleValid     bool    `json:"scheduleValid"`
	ScheduleError     *string `json:"scheduleError"`
	CreatedAt         int64   `json:"createdAt"`
	UpdatedAt         int64   `json:"updatedAt"`
}

type planDetail struct {
	PlanView
	Schedule schedule `json:"schedule"`
}

// viewPlan 對應 buildRepaymentPlanView。舊資料算不出攤還表時仍要能顯示和編輯，
// 所以原因放在 scheduleError，不讓整個清單失敗。
func viewPlan(plan dbq.RepaymentPlan, today string) (PlanView, schedule, error) {
	v := PlanView{
		ID: plan.ID, Name: plan.Name, StartDate: plan.StartDate, AccountID: presence(plan.AccountID),
		Principal: plan.Principal, AnnualRatePercent: plan.AnnualRate, Periods: plan.Periods,
		CreatedAt: plan.CreatedAt, UpdatedAt: plan.UpdatedAt,
	}
	s, err := amortize(plan.Principal, plan.AnnualRate, plan.Periods)
	if err == nil {
		v.planProgress, err = progressOf(plan.StartDate, today, s)
	}
	if err != nil {
		v.planProgress = planProgress{
			RemainingPeriods: max(0, plan.Periods), RemainingBalance: max(0, plan.Principal),
			NextDueDate: presence(&plan.StartDate), FinalDueDate: plan.StartDate,
		}
		if plan.Periods > 0 {
			v.FinalDueDate = addMonths(plan.StartDate, plan.Periods-1)
		}
		v.ScheduleError = new(err.Error())
		return v, schedule{}, err
	}
	v.Principal, v.AnnualRatePercent, v.Periods = s.Principal, s.AnnualRatePercent, s.Periods
	v.MonthlyPayment, v.TotalPayment, v.TotalInterest = s.MonthlyPayment, s.TotalPayment, s.TotalInterest
	v.ScheduleValid = true
	return v, s, nil
}

func (h handlers) planDetail(plan dbq.RepaymentPlan, tz string) (*httpapi.Response, error) {
	today, err := usertime.Today(h.d.Now(), tz)
	if err != nil {
		return nil, err
	}
	view, s, err := viewPlan(plan, today)
	if err != nil {
		return nil, httpapi.RejectBody(http.StatusConflict, apiError{
			Error: "此計畫目前無法產生有效攤還表，請編輯計畫調整本金、年利率或期數", Code: "InvalidRepaymentSchedule",
		})
	}
	return httpapi.JSON(http.StatusOK, planDetail{view, s})
}

func (h handlers) listPlans(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	today, err := usertime.Today(h.d.Now(), id.Timezone)
	if err != nil {
		return nil, err
	}
	plans, err := dbq.New(h.d.Store.Pool).AccountsPlanList(r.Context(), id.OwnerID)
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, PlanSummaries(plans, today))
}

// PlanSummaries 依帳本的當地日期計算清單中每個還款計畫的進度。
func PlanSummaries(plans []dbq.RepaymentPlan, today string) []PlanView {
	views := make([]PlanView, len(plans))
	for i, plan := range plans {
		views[i], _, _ = viewPlan(plan, today) // 原因已經寫在 scheduleError
	}
	return views
}

func findPlan(ctx context.Context, db dbq.DBTX, ownerID, id string) (dbq.RepaymentPlan, error) {
	plan, err := dbq.New(db).AccountsPlanGet(ctx, dbq.AccountsPlanGetParams{ID: id, UserID: ownerID})
	if errors.Is(err, pgx.ErrNoRows) {
		err = missing(noPlan)
	}
	return plan, err
}

func (h handlers) getPlan(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	plan, err := findPlan(r.Context(), h.d.Store.Pool, id.OwnerID, r.PathValue("id"))
	if err != nil {
		return nil, err
	}
	return h.planDetail(plan, id.Timezone)
}

// writePlan 用帳戶的鎖排隊，綁定的帳戶才不會在檢查後被刪除。
func (h handlers) writePlan(ctx context.Context, ownerID string, fn func(pgx.Tx, *dbq.Queries) error) error {
	return h.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if err := lock(ctx, tx, ownerID, "accounts"); err != nil {
			return err
		}
		return fn(tx, dbq.New(tx))
	})
}

func checkPlanAccount(ctx context.Context, q *dbq.Queries, ownerID, accountID string) error {
	if accountID == "" {
		return nil
	}
	ok, err := q.AccountsExists(ctx, dbq.AccountsExistsParams{ID: accountID, UserID: ownerID})
	if err == nil && !ok {
		err = invalid("accountId", "帳戶不存在或無權限")
	}
	return err
}

func (h handlers) createPlan(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	in, err := parsePlan(body)
	if err != nil {
		return nil, err
	}
	ref, ok := body.ClientRef()
	if !ok {
		return nil, invalid("clientRef", jsin.BadClientRef)
	}
	now, planID := h.d.NowMS(), ids.New()
	if ref != "" {
		planID = ids.FromRef("repayment-plan", id.OwnerID, ref)
	}
	createdAt, inserted := now, (*bool)(nil)
	err = h.writePlan(r.Context(), id.OwnerID, func(_ pgx.Tx, q *dbq.Queries) error {
		if ref != "" {
			first, err := q.AccountsPlanGet(r.Context(), dbq.AccountsPlanGetParams{ID: planID, UserID: id.OwnerID})
			missing := errors.Is(err, pgx.ErrNoRows)
			if inserted = new(missing); !missing {
				createdAt = first.CreatedAt
				return err
			}
			createdAt = now
		}
		if err := checkPlanAccount(r.Context(), q, id.OwnerID, in.accountID); err != nil {
			return err
		}
		return q.AccountsPlanInsert(r.Context(), dbq.AccountsPlanInsertParams{
			ID: planID, UserID: id.OwnerID, Name: in.name, Principal: in.principal, AnnualRate: in.annualRate,
			Periods: in.periods, StartDate: in.startDate, AccountID: &in.accountID, NowMs: now,
		})
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusCreated, struct {
		OK        bool   `json:"ok"`
		ID        string `json:"id"`
		CreatedAt int64  `json:"createdAt"`
		Inserted  *bool  `json:"inserted,omitempty"` // 有送 clientRef 才有，false 代表這是第一次送出時存好的那一個
	}{true, planID, createdAt, inserted})
}

func (h handlers) updatePlan(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	var plan dbq.RepaymentPlan
	err := h.writePlan(r.Context(), id.OwnerID, func(tx pgx.Tx, q *dbq.Queries) error {
		old, err := findPlan(r.Context(), tx, id.OwnerID, r.PathValue("id")) // 不存在要比輸入錯誤先回報
		if err != nil {
			return err
		}
		if err := httpapi.CheckIfSent(old.UpdatedAt, body); err != nil {
			return err
		}
		in, err := parsePlan(body)
		if err != nil {
			return err
		}
		if err := checkPlanAccount(r.Context(), q, id.OwnerID, in.accountID); err != nil {
			return err
		}
		plan, err = q.AccountsPlanUpdate(r.Context(), dbq.AccountsPlanUpdateParams{
			ID: old.ID, UserID: id.OwnerID, Name: in.name, Principal: in.principal, AnnualRate: in.annualRate,
			Periods: in.periods, StartDate: in.startDate, AccountID: &in.accountID,
			UpdatedAt: httpapi.NextVersion(h.d.NowMS(), old.UpdatedAt),
		})
		return err
	})
	if err != nil {
		return nil, err
	}
	return h.planDetail(plan, id.Timezone)
}

func (h handlers) deletePlan(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	err := h.writePlan(r.Context(), id.OwnerID, func(tx pgx.Tx, q *dbq.Queries) error {
		old, err := findPlan(r.Context(), tx, id.OwnerID, r.PathValue("id"))
		if err != nil {
			return err
		}
		if err := httpapi.CheckIfSent(old.UpdatedAt, body); err != nil {
			return err
		}
		// 仍然看刪除的筆數，v6 不拿這個鎖。
		n, err := q.AccountsPlanDelete(r.Context(), dbq.AccountsPlanDeleteParams{ID: old.ID, UserID: id.OwnerID})
		if err == nil && n == 0 {
			err = missing(noPlan)
		}
		return err
	})
	if err != nil {
		return nil, err
	}
	return done()
}
