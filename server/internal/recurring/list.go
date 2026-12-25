package recurring

import (
	"cmp"
	"context"
	"math"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/money"
)

// Summary 對應 RecurringSummary，是站內 GET /api/recurring 與公開 API
// GET /api/v1/recurring 共用的格式，可以直接當成回應內容。
type Summary struct {
	ID               string  `json:"id"`
	Type             string  `json:"type"`
	Amount           float64 `json:"amount"`         // 入帳的台幣金額
	OriginalAmount   float64 `json:"originalAmount"` // Currency 的金額，到小數第 2 位
	CategoryID       *string `json:"categoryId"`
	AccountID        *string `json:"accountId"`
	Frequency        string  `json:"frequency"`
	StartDate        string  `json:"startDate"`
	Note             string  `json:"note"`
	IsActive         bool    `json:"isActive"`
	LastGenerated    *string `json:"lastGenerated"`
	Currency         string  `json:"currency"`
	FxRate           string  `json:"fxRate"`
	FxFee            float64 `json:"fxFee"`
	ExcludeFromStats bool    `json:"excludeFromStats"`
	IncludeInStats   bool    `json:"includeInStats"`
	// NeedsAttention 表示分類或帳戶已經不能使用，修改後才會繼續入帳，見 Stopped。
	NeedsAttention bool    `json:"needsAttention"`
	NextDate       *string `json:"nextDate"`
	UpdatedAt      *int64  `json:"updatedAt"`
}

// List 對應 listRecurring，依起始日由新到舊列出 ownerID 的固定收支，沒有時是空清單。
// 只讀資料，不會補記到期項目。
func List(ctx context.Context, db dbq.DBTX, ownerID string) ([]Summary, error) {
	rows, err := dbq.New(db).RecurringList(ctx, ownerID)
	if err != nil {
		return nil, err
	}
	stopped, err := Stopped(ctx, db, ownerID)
	if err != nil {
		return nil, err
	}
	out := make([]Summary, len(rows))
	for i, r := range rows {
		start := "null" // 對應 String(null)，只有舊資料才會沒有起始日
		if r.StartDate != nil {
			start = *r.StartDate
		}
		nextDate := &start
		if last := deref(r.LastGenerated); last != "" {
			nextDate = presence(new(NextDate(last, r.Frequency, start)))
		}
		fxRate := "1"
		if r.FxRate != nil {
			fxRate = *r.FxRate
		}
		original, err := originalAmount(finite(r.Amount), money.NormalizeCurrency(deref(r.Currency)), fxRate)
		if err != nil { // 匯率或金額無效的舊資料，入帳時也會略過
			original = finite(r.Amount)
		}
		excluded := deref(r.ExcludeFromStats) != 0
		out[i] = Summary{
			ID: r.ID, Type: r.Type, Amount: InTWD(finite(r.Amount), r.Currency), OriginalAmount: original, CategoryID: presence(r.CategoryID), AccountID: presence(r.AccountID),
			Frequency: r.Frequency, StartDate: start, Note: deref(r.Note), IsActive: deref(r.IsActive) != 0,
			LastGenerated: presence(r.LastGenerated), Currency: cmp.Or(deref(r.Currency), "TWD"), FxRate: fxRate, FxFee: finite(deref(r.FxFee)),
			ExcludeFromStats: excluded, IncludeInStats: !excluded, NeedsAttention: stopped[r.ID],
			NextDate: nextDate, UpdatedAt: r.UpdatedAt,
		}
	}
	return out, nil
}

// Stopped 找出不會入帳的固定收支：已經標示要處理的、分類或帳戶已經刪除的，以及用停用的信用卡支出的。
// 後面幾種要到入帳那天才會標示，在那之前就不能算進「接下來還有」或「還能花」。
//
// 固定收支頁、預算頁、首頁與行事曆都用這裡判斷。停用的規則不在此限，要另外看 is_active。
func Stopped(ctx context.Context, db dbq.DBTX, ownerID string) (map[string]bool, error) {
	ids, err := dbq.New(db).RecurringStopped(ctx, ownerID)
	out := make(map[string]bool, len(ids))
	for _, id := range ids {
		out[id] = true
	}
	return out, err
}

func deref[T any](p *T) T {
	if p == nil {
		var zero T
		return zero
	}
	return *p
}

// presence 對應 value || null：空字串也輸出 null。
func presence(p *string) *string {
	if deref(p) == "" {
		return nil
	}
	return p
}

// finite 對應 Number(v) || 0。舊資料庫沒有擋下 NaN 與無限大。
func finite(v float64) float64 {
	if math.IsNaN(v) || math.IsInf(v, 0) {
		return 0
	}
	return v
}
