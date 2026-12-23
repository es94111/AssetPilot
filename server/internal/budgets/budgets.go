// Package budgets 提供預算與儲蓄目標的 API，對應 lib/budgetQuery.ts、app/api/budgets 與 app/api/goals。
//
// 儲蓄目標的規則與進度計算在 accounts 套件。
package budgets

import (
	"context"
	"math"

	"github.com/es94111/AssetPilot/server/internal/dbq"
)

// Budget 對應 BudgetSummary，也是公開 API 的格式。
type Budget struct {
	ID         string  `json:"id"`
	CategoryID *string `json:"categoryId"`
	YearMonth  *string `json:"yearMonth"`
	Amount     float64 `json:"amount"`
	Used       float64 `json:"used"`
	CreatedAt  *int64  `json:"createdAt"`
	UpdatedAt  *int64  `json:"updatedAt"`
}

// List 對應 listBudgets，列出預算與該月已用的台幣金額。yearMonth 是 YYYY-MM，空字串代表全部月份。
//
// 已用金額只計支出，不計轉帳與「不列入統計」的交易。海外手續費本身也是一筆支出，所以會計入。
// 發票分攤不影響這裡，一律用交易自己的分類。
func List(ctx context.Context, db dbq.DBTX, ownerID, yearMonth string) ([]Budget, error) {
	rows, err := dbq.New(db).BudgetsList(ctx, dbq.BudgetsListParams{UserID: ownerID, YearMonth: yearMonth})
	if err != nil {
		return nil, err
	}
	out := make([]Budget, len(rows))
	for i, r := range rows {
		out[i] = Budget{r.ID, r.CategoryID, r.YearMonth, finite(r.Amount), finite(r.Used), r.CreatedAt, r.UpdatedAt}
	}
	return out, nil
}

// finite 處理升級後的資料庫可能留下的 NaN 與無限大，它們不能寫成 JSON。
func finite(x float64) float64 {
	if math.IsNaN(x) || math.IsInf(x, 0) {
		return 0
	}
	return x
}
