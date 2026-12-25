package mcpserver

import (
	"context"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/tags"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// overview 和其他清單一樣，每次重新核對帳本與角色，並從同一份快照計算筆數和內容。
func (c *caller) overview(ctx context.Context, args arguments, auditScope string, load func(*queries, ledger.Scope, page) (any, error)) (outcome, error) {
	scope, err := c.scope(ctx, args, false)
	if err != nil {
		return outcome{}, err
	}
	p, err := paginate(args)
	if err != nil {
		return outcome{}, err
	}
	var out any
	err = c.read(ctx, func(q *queries) (err error) {
		out, err = load(q, scope, p)
		return err
	})
	return queried(auditScope, out), err
}

// 網頁的清單查詢會回傳整份資料，只為這一頁計算進度。
func onPage[T any](rows []T, p page) []T {
	i := min(p.skip(), int64(len(rows)))
	return rows[i:min(i+p.limit(), int64(len(rows)))]
}

func (c *caller) listTags(ctx context.Context, args arguments) (outcome, error) {
	return c.overview(ctx, args, "tags_list", func(q *queries, scope ledger.Scope, p page) (any, error) {
		rows, err := tags.List(ctx, q.db, scope.OwnerID)
		if err != nil {
			return nil, err
		}
		return paged(p, int64(len(rows)), onPage(rows, p)), nil
	})
}

// 共用帳本用帳本時區，個人帳本則沿用網頁的使用者時區。
func (c *caller) localDay(ctx context.Context, q *queries, scope ledger.Scope) (string, error) {
	zone := scope.Timezone
	if !scope.Shared {
		saved, err := q.ReportsTimezone(ctx, scope.OwnerID)
		if err != nil {
			return "", err
		}
		zone = usertime.Taipei
		if saved != nil && *saved != "" {
			zone = *saved
		}
	}
	return usertime.Today(c.d.Now(), zone)
}

func (c *caller) listGoals(ctx context.Context, args arguments) (outcome, error) {
	return c.overview(ctx, args, "goals_list", func(q *queries, scope ledger.Scope, p page) (any, error) {
		today, err := c.localDay(ctx, q, scope)
		if err != nil {
			return nil, err
		}
		rows, err := accounts.ListGoals(ctx, q.db, scope.OwnerID)
		if err != nil {
			return nil, err
		}
		items := onPage(rows, p)
		views := make([]accounts.GoalView, len(items))
		for i, row := range items {
			if views[i], err = accounts.ViewGoal(ctx, q.db, scope.OwnerID, row, today); err != nil {
				return nil, err
			}
		}
		return paged(p, int64(len(rows)), views), nil
	})
}

func (c *caller) listRepaymentPlans(ctx context.Context, args arguments) (outcome, error) {
	return c.overview(ctx, args, "repayment_plans_list", func(q *queries, scope ledger.Scope, p page) (any, error) {
		today, err := c.localDay(ctx, q, scope)
		if err != nil {
			return nil, err
		}
		rows, err := q.AccountsPlanList(ctx, scope.OwnerID)
		if err != nil {
			return nil, err
		}
		return paged(p, int64(len(rows)), accounts.PlanSummaries(onPage(rows, p), today)), nil
	})
}
