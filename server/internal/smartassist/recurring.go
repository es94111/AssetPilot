package smartassist

import (
	"cmp"
	"context"
	"math"
	"slices"
	"time"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const maxRecurring = 5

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
	today, err := usertime.Today(now, cmp.Or(timezone, usertime.Taipei))
	if err != nil {
		return nil, err
	}
	q := dbq.New(db)
	rows, err := q.SmartassistTransactions(ctx, dbq.SmartassistTransactionsParams{UserID: ownerID, Today: today})
	if err != nil {
		return nil, err
	}
	entries := make([]entry, len(rows))
	for i, row := range rows {
		amount := finite(row.TwdAmount)
		if amount <= 0 { // 舊交易沒有存台幣金額
			amount = finite(&row.Amount)
		}
		entries[i] = entry{
			id: row.ID, typ: row.Type, amount: money.JSRound(amount), original: finite(row.OriginalAmount),
			currency: deref(row.Currency), fxRate: deref(row.FxRate), date: row.Date,
			categoryID: deref(row.CategoryID), accountID: deref(row.AccountID), note: deref(row.Note),
		}
	}
	saved, err := q.SmartassistRecurring(ctx, ownerID)
	if err != nil {
		return nil, err
	}
	plans := make([]plan, len(saved))
	for i, row := range saved {
		plans[i] = plan{row.Type, deref(row.CategoryID), deref(row.AccountID), finite(&row.Amount), deref(row.Currency), deref(row.FxRate)}
	}
	dismissed, err := q.SmartassistDismissed(ctx, ownerID)
	if err != nil {
		return nil, err
	}
	// 先排除不必再提示的，再取前幾筆，名額才不會被佔用。
	out := slices.DeleteFunc(withoutPlans(detect(entries, today), plans), func(s RecurringSuggestion) bool {
		return slices.Contains(dismissed, s.Signature)
	})
	out = out[:min(len(out), maxRecurring)]
	return out, addNames(ctx, q, ownerID, out)
}

// addNames 填入分類與帳戶名稱，已經刪除的保留空值。
func addNames(ctx context.Context, q *dbq.Queries, ownerID string, suggestions []RecurringSuggestion) error {
	var categoryIDs, accountIDs []string
	for _, s := range suggestions {
		categoryIDs = append(categoryIDs, deref(s.CategoryID))
		accountIDs = append(accountIDs, deref(s.AccountID))
	}
	if len(suggestions) == 0 {
		return nil
	}
	categories, err := q.SmartassistCategoryNames(ctx, dbq.SmartassistCategoryNamesParams{UserID: ownerID, Ids: categoryIDs})
	if err != nil {
		return err
	}
	accounts, err := q.SmartassistAccountNames(ctx, dbq.SmartassistAccountNamesParams{UserID: ownerID, Ids: accountIDs})
	if err != nil {
		return err
	}
	for i := range suggestions {
		s := &suggestions[i]
		for _, c := range categories {
			if c.ID == deref(s.CategoryID) {
				s.CategoryName = &c.Name
			}
		}
		for _, a := range accounts {
			if a.ID == deref(s.AccountID) {
				s.AccountName = &a.Name
			}
		}
	}
	return nil
}

// SuggestionActive 回答這個簽章的建議現在是否仍會顯示，開關關閉時一律為否。
// 對應 POST /api/recurring 用 smartSuggestionSignature 重新核對建議的那一段。
func SuggestionActive(ctx context.Context, db dbq.DBTX, id auth.Identity, now time.Time, wanted string) (bool, error) {
	on, err := Enabled(ctx, db, id.ActorID)
	if err != nil || !on {
		return false, err
	}
	suggestions, err := RecurringSuggestions(ctx, db, id.OwnerID, id.Timezone, now)
	return slices.ContainsFunc(suggestions, func(s RecurringSuggestion) bool { return s.Signature == wanted }), err
}

// finite 對應 Number(v) || 0。舊資料庫沒有擋下 NaN 與無限大，Node 讀到的都是 null。
func finite(v *float64) float64 {
	if v == nil || math.IsNaN(*v) || math.IsInf(*v, 0) {
		return 0
	}
	return *v
}
