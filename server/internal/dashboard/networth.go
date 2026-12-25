package dashboard

import (
	"context"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/networth"
	"github.com/es94111/AssetPilot/server/internal/quotes"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// worthPoint 是總資產走勢的一個點。
type worthPoint struct {
	Date string `json:"date"`
	networth.Worth
	Complete bool `json:"complete"` // 每一檔持股都有當時的股價，每個帳戶都有匯率
}

// loadWorthPoints 計算最近幾個月底與今天的總資產。查詢次數固定，不隨月數或持股數增加，也不對外連線。
func loadWorthPoints(ctx context.Context, tx pgx.Tx, ownerID, today string, months int) ([]worthPoint, error) {
	book, err := networth.Load(ctx, tx, ownerID)
	if err != nil {
		return nil, err
	}
	dates, err := accounts.MonthEnds(today, months-1)
	if err != nil {
		return nil, err
	}
	past := make([]string, len(dates))
	for i, date := range dates {
		past[i] = date[:7]
	}
	closes, err := quotes.LoadMonthCloses(ctx, tx, book.CloseKeys(), past)
	if err != nil {
		return nil, err
	}
	totals, err := book.Totals(append(dates, networth.Latest), closes)
	if err != nil {
		return nil, err
	}
	out := make([]worthPoint, len(totals))
	for i, v := range totals {
		date := today
		if i < len(dates) {
			date = dates[i]
		}
		out[i] = worthPoint{date, v, v.Complete()}
	}
	return out, nil
}

func (h handlers) netWorth(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	today, err := usertime.Today(h.d.Now(), id.Timezone)
	if err != nil {
		return nil, err
	}
	var out struct {
		Points []worthPoint `json:"points"`
	}
	if err := h.d.Store.ReadSnapshot(r.Context(), func(tx pgx.Tx) (err error) {
		out.Points, err = loadWorthPoints(r.Context(), tx, id.OwnerID, today, accounts.MonthCount(r.URL.Query().Get("months")))
		return err
	}); err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, out)
}
