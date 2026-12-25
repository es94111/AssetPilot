// Package budgets 提供預算與儲蓄目標的 API，對應 lib/budgetQuery.ts、app/api/budgets 與 app/api/goals。
//
// 儲蓄目標的規則與進度計算在 accounts 套件。
package budgets

import (
	"context"
	"math"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/spending"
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
// 綁有發票明細的支出依品項拆分，和報表、首頁的分類相同。db 請傳 Store.ReadSnapshot 的交易。
func List(ctx context.Context, db dbq.DBTX, ownerID, yearMonth string) ([]Budget, error) {
	rows, err := dbq.New(db).BudgetsList(ctx, dbq.BudgetsListParams{UserID: ownerID, YearMonth: yearMonth})
	if err != nil {
		return nil, err
	}
	out := make([]Budget, len(rows))
	for i, r := range rows {
		out[i] = Budget{ID: r.ID, CategoryID: r.CategoryID, YearMonth: r.YearMonth, Amount: finite(r.Amount), CreatedAt: r.CreatedAt, UpdatedAt: r.UpdatedAt}
	}
	return out, FillUsed(ctx, db, ownerID, out)
}

// FillUsed 填入每筆預算的已用金額，不管幾筆都只讀一次交易。
func FillUsed(ctx context.Context, db dbq.DBTX, ownerID string, list []Budget) error {
	var from, to string
	for _, b := range list {
		if month := monthOf(b); month != "" {
			if from == "" || month < from {
				from = month
			}
			to = max(to, month)
		}
	}
	if from == "" {
		return nil
	}
	spent, err := spending.Load(ctx, db, ownerID, from, to+"-31")
	if err != nil {
		return err
	}
	for i, b := range list {
		month, category := monthOf(b), ""
		if month == "" {
			continue // 沒有月份的舊資料
		}
		if b.CategoryID != nil {
			category = *b.CategoryID
		}
		if list[i].Used, err = spent.Total(category, month); err != nil {
			return err
		}
	}
	return nil
}

func monthOf(b Budget) string {
	if b.YearMonth == nil {
		return ""
	}
	return *b.YearMonth
}

// Exceeded 列出某個月花超過的預算，給推播使用。
func Exceeded(ctx context.Context, db dbq.DBTX, ownerID, yearMonth string) ([]string, error) {
	list, err := List(ctx, db, ownerID, yearMonth)
	var out []string
	for _, b := range list {
		if b.Amount > 0 && b.Used > b.Amount {
			out = append(out, b.ID)
		}
	}
	return out, err
}

// finite 處理升級後的資料庫可能留下的 NaN 與無限大，它們不能寫成 JSON。
func finite(x float64) float64 {
	if math.IsNaN(x) || math.IsInf(x, 0) {
		return 0
	}
	return x
}
