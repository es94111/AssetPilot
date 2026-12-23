package reports

import (
	"context"
	"errors"
	"time"

	"github.com/es94111/AssetPilot/server/internal/dbq"
)

// ErrInvalidDateRange 對應 InvalidDateRangeError。文字會直接回給使用者，狀態碼與其他欄位由各 API 決定。
var ErrInvalidDateRange = errors.New("起始日不可晚於結束日")

// SummaryOptions 對應 TransactionsSummaryOptions。日期是 YYYY-MM-DD，包含頭尾兩天，這裡不檢查格式。
//
// 都沒填是使用者時區的本月，只填 From 是到今天，只填 To 是從那個月的 1 日開始。
type SummaryOptions struct {
	Type     string // 留空代表 expense
	From, To string
}

// LoadSummary 對應 getTransactionsSummary，統計一段期間的收入或支出，金額是台幣。
//
// 不計「不列入統計」的交易。支出綁有發票明細時，分類依品項拆分，每日、每月與總計仍以交易為準。
// timezone 決定「今天」與「本月」，留空時採用 ownerID 的時區設定。日期顛倒時回傳 ErrInvalidDateRange。
//
// 會查詢好幾次，db 請傳 Store.ReadSnapshot 的交易，各項合計才會一致。
// 要換成其他幣別時接著用 ConvertSummary（對應 convertTransactionsSummaryToBaseCurrency）。
func LoadSummary(ctx context.Context, db dbq.DBTX, now time.Time, ownerID string, o SummaryOptions, timezone string) (Summary, error) {
	return Summary{}, errors.New("尚未完成")
}

// IncomeExpense 對應 getIncomeExpenseSummaries 的結果。
type IncomeExpense struct {
	Income   Summary `json:"income"`
	Expense  Summary `json:"expense"`
	NetTotal float64 `json:"netTotal"` // 先以十進位相減再轉成數字，不要用兩個 Total 相減
}

// LoadIncomeExpense 對應 getIncomeExpenseSummaries，同一段期間的收入與支出。
// from、to、timezone、db 與錯誤都和 LoadSummary 相同。
func LoadIncomeExpense(ctx context.Context, db dbq.DBTX, now time.Time, ownerID, from, to, timezone string) (IncomeExpense, error) {
	return IncomeExpense{}, errors.New("尚未完成")
}
