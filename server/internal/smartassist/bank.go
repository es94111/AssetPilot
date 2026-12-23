package smartassist

import (
	"context"

	"github.com/es94111/AssetPilot/server/internal/dbq"
)

// BankItem 是一筆等待分類的銀行消費。Date 必須先用 usertime.ValidDate 檢查過。
type BankItem struct {
	Key      string
	Merchant string
	Date     string
}

// BankSuggestion 是一筆消費的分類建議。
type BankSuggestion struct {
	CategoryID   string  `json:"categoryId"`
	CategoryName string  `json:"categoryName"`
	ParentName   *string `json:"parentName"`
	MatchedCount int     `json:"matchedCount"`
}

// BankResult 和 BankItem 依 Key 對應，順序相同。
type BankResult struct {
	Key string `json:"key"`
	// AutoCategoryID 有值代表同商家的紀錄夠多而且分類一致，可以直接套用。
	AutoCategoryID *string          `json:"autoCategoryId"`
	Suggestions    []BankSuggestion `json:"suggestions"`
}

// BankSuggestions 對應 getBankBackfillCategorySuggestions，只參考每筆消費日之前 180 天的支出。
// 不檢查開關，呼叫前先用 Enabled 確認。
func BankSuggestions(ctx context.Context, db dbq.DBTX, ownerID string, items []BankItem) ([]BankResult, error) {
	return nil, errPending
}
