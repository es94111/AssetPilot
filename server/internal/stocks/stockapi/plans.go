package stockapi

import (
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

const noPlan = "定期定額不存在"

func (h handlers) createPlan(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	f, err := readPlan(jsin.Read(r.Body, maxBody))
	if err != nil {
		return nil, err
	}
	ctx, planID := r.Context(), ids.New()
	err = h.locked(ctx, id, func(_ pgx.Tx, q *dbq.Queries) error {
		if err := f.check(ctx, q, id.OwnerID); err != nil {
			return err
		}
		now := h.d.NowMS()
		return q.StockAPIInsertPlan(ctx, dbq.StockAPIInsertPlanParams{
			ID: planID, UserID: id.OwnerID, StockID: f.stockID, Amount: &f.amount, Frequency: f.frequency, StartDate: &f.start,
			AccountID: &f.accountID, Note: &f.note, CreatedAt: &now,
		})
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		ID string `json:"id"`
	}{planID})
}

func (h handlers) updatePlan(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	f, invalid := readPlan(jsin.Read(r.Body, maxBody))
	ctx, planID := r.Context(), r.PathValue("id")
	err := h.locked(ctx, id, func(_ pgx.Tx, q *dbq.Queries) error {
		// 上鎖後才讀 last_generated，才不會把剛入帳的進度蓋回去。
		old, err := q.StockAPIPlanDates(ctx, dbq.StockAPIPlanDatesParams{ID: planID, UserID: id.OwnerID})
		if errors.Is(err, pgx.ErrNoRows) {
			return httpapi.Reject(http.StatusNotFound, noPlan)
		}
		if err != nil {
			return err
		}
		if invalid != nil {
			return invalid
		}
		if err := f.check(ctx, q, id.OwnerID); err != nil {
			return err
		}
		last, now := old.LastGenerated, h.d.NowMS()
		if old.StartDate == nil || *old.StartDate != f.start { // 改了起始日就從頭排，已經入帳的期數不會重複
			last = nil
		}
		return q.StockAPIUpdatePlan(ctx, dbq.StockAPIUpdatePlanParams{
			ID: planID, UserID: id.OwnerID, StockID: f.stockID, Amount: &f.amount, Frequency: f.frequency, StartDate: &f.start,
			AccountID: &f.accountID, Note: &f.note, LastGenerated: last, UpdatedAt: &now,
		})
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, done{true})
}

// removePlan 找不到計畫時也回 200，和 Node 相同。
func (h handlers) removePlan(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	err := h.locked(r.Context(), id, func(_ pgx.Tx, q *dbq.Queries) error {
		return q.StockAPIDeletePlan(r.Context(), dbq.StockAPIDeletePlanParams{ID: r.PathValue("id"), UserID: id.OwnerID})
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, done{true})
}
