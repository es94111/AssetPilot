// Package smartassist 依歷史交易提示分類與固定收支，對應 lib/smartAssist.ts、
// lib/smartCategorySuggestions.ts、lib/recurringDetection.ts 與
// lib/bankBackfillCategorySuggestions.ts。只在本機計算，不呼叫外部服務。
//
// 建議只用同一個資料擁有者（OwnerID）的紀錄計算，開關則看操作者本人（ActorID）的設定。
//
// 這個套件匯入 recurring，所以 recurring 不能反過來匯入它。固定收支的 API 要核對建議時，
// 在 routes 把 SuggestionActive 當成參數傳進去：
//
//	add("recurring", func(rt *httpapi.Router, d *core.Deps) { recurring.Register(rt, d, smartassist.SuggestionActive) })
package smartassist

import (
	"context"
	"errors"
	"slices"
	"time"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
)

var errPending = errors.New("尚未完成")

// Enabled 對應 isSmartAssistEnabled。沒有設定時視為開啟。
func Enabled(ctx context.Context, db dbq.DBTX, actorID string) (bool, error) {
	return false, errPending
}

// RecurringSuggestion 是一組疑似固定收支。金額都是台幣，只有 SuggestedAmount 是原幣。
type RecurringSuggestion struct {
	CategoryID          *string  `json:"categoryId"`
	CategoryName        *string  `json:"categoryName"`
	AccountID           *string  `json:"accountId"`
	AccountName         *string  `json:"accountName"`
	Type                string   `json:"type"`
	Amount              float64  `json:"amount"`
	SuggestedAmount     float64  `json:"suggestedAmount"`
	Currency            string   `json:"currency"`
	FxRate              string   `json:"fxRate"`
	Frequency           string   `json:"frequency"`
	Confidence          float64  `json:"confidence"`
	Occurrences         int      `json:"occurrences"`
	FirstDate           string   `json:"firstDate"`
	LastDate            string   `json:"lastDate"`
	SampleNote          string   `json:"sampleNote"`
	LatestTransactionID string   `json:"latestTransactionId"`
	SuggestedStartDate  string   `json:"suggestedStartDate"`
	TransactionIDs      []string `json:"transactionIds"` // 由舊到新
	// Signature 識別類型、分類、帳戶、幣別與金額的組合，忽略清單存的就是它。
	Signature string `json:"signature"`
}

// RecurringSuggestions 對應 getRecurringSuggestions，最多回傳 5 筆。
// 不檢查開關，呼叫前先用 Enabled 確認。timezone 用 auth.Identity.Timezone。
func RecurringSuggestions(ctx context.Context, db dbq.DBTX, ownerID, timezone string, now time.Time) ([]RecurringSuggestion, error) {
	return nil, errPending
}

// SuggestionActive 回答這個簽章的建議現在是否仍會顯示，開關關閉時一律為否。
// 對應 POST /api/recurring 用 smartSuggestionSignature 重新核對建議的那一段。
func SuggestionActive(ctx context.Context, db dbq.DBTX, id auth.Identity, now time.Time, signature string) (bool, error) {
	on, err := Enabled(ctx, db, id.ActorID)
	if err != nil || !on {
		return false, err
	}
	suggestions, err := RecurringSuggestions(ctx, db, id.OwnerID, id.Timezone, now)
	return slices.ContainsFunc(suggestions, func(s RecurringSuggestion) bool { return s.Signature == signature }), err
}
