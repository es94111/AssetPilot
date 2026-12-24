package budgets

import (
	"context"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const noGoal = "目標不存在或無權限"

func (h handlers) listGoals(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	today, err := usertime.Today(h.d.Now(), id.Timezone)
	if err != nil {
		return nil, err
	}
	var views []accounts.GoalView
	err = h.d.Store.ReadSnapshot(r.Context(), func(tx pgx.Tx) error {
		goals, err := accounts.ListGoals(r.Context(), tx, id.OwnerID)
		if err != nil {
			return err
		}
		views = make([]accounts.GoalView, len(goals))
		for i, goal := range goals {
			if views[i], err = accounts.ViewGoal(r.Context(), tx, id.OwnerID, goal, today); err != nil {
				return err
			}
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, views)
}

func findGoal(ctx context.Context, db dbq.DBTX, ownerID, id string) (dbq.SavingsGoal, error) {
	goal, found, err := accounts.FindGoal(ctx, db, ownerID, id)
	if err == nil && !found {
		err = missing(noGoal)
	}
	return goal, err
}

func (h handlers) getGoal(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	today, err := usertime.Today(h.d.Now(), id.Timezone)
	if err != nil {
		return nil, err
	}
	var view accounts.GoalView
	err = h.d.Store.ReadSnapshot(r.Context(), func(tx pgx.Tx) error {
		goal, err := findGoal(r.Context(), tx, id.OwnerID, r.PathValue("id"))
		if err != nil {
			return err
		}
		view, err = accounts.ViewGoal(r.Context(), tx, id.OwnerID, goal, today)
		return err
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, view)
}

// checkGoal 確認綁定的帳戶或分類存在。分類只能是支出。
func checkGoal(ctx context.Context, q *dbq.Queries, ownerID string, in accounts.GoalRequest) error {
	if in.AccountID != "" {
		exists, err := q.AccountsExists(ctx, dbq.AccountsExistsParams{ID: in.AccountID, UserID: ownerID})
		if err != nil {
			return err
		}
		if !exists {
			return invalid("accountId", "帳戶不存在或無權限")
		}
	}
	if in.CategoryID != "" {
		exists, err := q.BudgetsCategoryExists(ctx, dbq.BudgetsCategoryExistsParams{ID: in.CategoryID, UserID: ownerID, Kind: "expense"})
		if err != nil {
			return err
		}
		if !exists {
			return invalid("categoryId", noCategory)
		}
	}
	return nil
}

func (h handlers) createGoal(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	in, err := accounts.ParseGoalRequest(jsin.Read(r.Body, maxBody))
	if err != nil {
		return nil, err
	}
	today, err := usertime.Today(h.d.Now(), id.Timezone)
	if err != nil {
		return nil, err
	}
	goalID, now := ids.New(), h.d.NowMS()
	var view accounts.GoalView
	err = h.write(r.Context(), "goals", id.OwnerID, func(tx pgx.Tx, q *dbq.Queries) error {
		if err := checkGoal(r.Context(), q, id.OwnerID, in); err != nil {
			return err
		}
		goal, err := q.BudgetsGoalInsert(r.Context(), dbq.BudgetsGoalInsertParams{
			ID: goalID, UserID: id.OwnerID, Name: in.Name, TargetAmount: in.TargetAmount, TargetDate: in.TargetDate,
			StartDate: today, AccountID: in.AccountID, CategoryID: in.CategoryID, NowMs: now,
		})
		if err != nil {
			return err
		}
		view, err = accounts.ViewGoal(r.Context(), tx, id.OwnerID, goal, today)
		return err
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusCreated, view)
}

func (h handlers) updateGoal(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body, goalID, now := jsin.Read(r.Body, maxBody), r.PathValue("id"), h.d.NowMS()
	today, err := usertime.Today(h.d.Now(), id.Timezone)
	if err != nil {
		return nil, err
	}
	var view accounts.GoalView
	err = h.write(r.Context(), "goals", id.OwnerID, func(tx pgx.Tx, q *dbq.Queries) error {
		if _, err := findGoal(r.Context(), tx, id.OwnerID, goalID); err != nil { // 不存在要比輸入錯誤先回報
			return err
		}
		in, err := accounts.ParseGoalRequest(body)
		if err != nil {
			return err
		}
		if err := checkGoal(r.Context(), q, id.OwnerID, in); err != nil {
			return err
		}
		goal, err := q.BudgetsGoalUpdate(r.Context(), dbq.BudgetsGoalUpdateParams{
			ID: goalID, UserID: id.OwnerID, Name: in.Name, TargetAmount: in.TargetAmount, TargetDate: in.TargetDate,
			AccountID: in.AccountID, CategoryID: in.CategoryID, NowMs: now,
		})
		if err != nil {
			return err
		}
		view, err = accounts.ViewGoal(r.Context(), tx, id.OwnerID, goal, today)
		return err
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, view)
}

func (h handlers) removeGoal(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	err := h.write(r.Context(), "goals", id.OwnerID, func(_ pgx.Tx, q *dbq.Queries) error {
		n, err := q.BudgetsGoalDelete(r.Context(), dbq.BudgetsGoalDeleteParams{ID: r.PathValue("id"), UserID: id.OwnerID})
		if err == nil && n == 0 {
			err = missing(noGoal)
		}
		return err
	})
	if err != nil {
		return nil, err
	}
	return ok()
}
