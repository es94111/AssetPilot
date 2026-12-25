package reports

import (
	"context"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"time"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// Comparison 是報表的比較期，compare=1 時才有。金額的幣別和本期相同。
type Comparison struct {
	From    string  `json:"from"`
	To      string  `json:"to"`
	Through string  `json:"through"` // 本期實際比到哪一天
	Total   float64 `json:"total"`
	// Categories 和本期的 categoryBreakdown 是同一種內容，直接記在父分類的那一列 categoryId 是 null，要看 parentId。
	Categories []CategoryNode `json:"categories"`
}

// compareWindow 決定本期要和哪一段日期比。日期看不懂、顛倒，或本期還沒開始時 ok 是 false。
//
// 依序採用第一個符合的：
//  1. 某個月的 1 日開始、同一個月結束：上個月的同一段。
//  2. 1 月 1 日開始、同一年結束：去年的同一段。排在整月的前面，「今年到今天」在月底那天才不會忽然改比前幾個月。
//  3. 連續幾個完整的月：前面同樣個數的月。
//  4. 其他：緊接在前面、同樣天數的期間。
//
// 還沒過完時只比到今天，今天本身也算還沒過完，和首頁相同。對方那個月沒有那一天時到月底。
func compareWindow(from, to, today string) (previousFrom, previousTo, through string, ok bool) {
	start, err1 := time.Parse(time.DateOnly, from)
	last, err2 := time.Parse(time.DateOnly, to)
	now, err3 := time.Parse(time.DateOnly, today)
	if err1 != nil || err2 != nil || err3 != nil || start.After(last) || start.After(now) {
		return "", "", "", false
	}
	end := last
	if now.Before(last) {
		end = now
	}
	monthEnd := last.AddDate(0, 0, 1).Day() == 1
	back := (last.Year()-start.Year())*12 + int(last.Month()-start.Month()) + 1 // 本期橫跨幾個月
	switch {
	case start.Day() == 1 && back == 1:
	case start.Day() == 1 && start.Month() == time.January && start.Year() == last.Year():
		back = 12
	case start.Day() == 1 && monthEnd:
	default:
		days := int(end.Sub(start).Hours()/24) + 1
		return start.AddDate(0, 0, -days).Format(time.DateOnly), start.AddDate(0, 0, -1).Format(time.DateOnly), end.Format(time.DateOnly), true
	}
	final := time.Date(end.Year(), end.Month()-time.Month(back)+1, 0, 0, 0, 0, 0, time.UTC) // 對方最後那個月的月底
	finished := monthEnd && now.After(last)                                                 // 過完的整月和對方的整月比，不管天數
	if day := end.Day(); !finished && day < final.Day() {
		final = final.AddDate(0, 0, day-final.Day())
	}
	return start.AddDate(0, -back, 0).Format(time.DateOnly), final.Format(time.DateOnly), end.Format(time.DateOnly), true
}

// loadComparison 統計比較期。沒有可以比的期間，或那段期間完全沒有記過帳時是 nil。
func loadComparison(ctx context.Context, db dbq.DBTX, now time.Time, ownerID, kind string, current Summary, timezone string) (*Comparison, Summary, error) {
	today, err := usertime.Today(now, timezone)
	if err != nil {
		return nil, Summary{}, err
	}
	from, to, through, ok := compareWindow(current.PeriodStart, current.PeriodEnd, today)
	if !ok {
		return nil, Summary{}, nil
	}
	recorded, err := dbq.New(db).ReportsAnyEntry(ctx, dbq.ReportsAnyEntryParams{UserID: ownerID, FromDate: from, ToDate: to})
	if err != nil || !recorded {
		return nil, Summary{}, err
	}
	previous, err := LoadSummary(ctx, db, now, ownerID, SummaryOptions{kind, from, to}, timezone)
	return &Comparison{From: from, To: to, Through: through}, previous, err
}

// value 是輸出的內容，沒有比較期時是 null。
func (c *Comparison) value(previous Summary) (jsontext.Value, error) {
	if c == nil {
		return jsontext.Value("null"), nil
	}
	c.Total, c.Categories = previous.Total, previous.CategoryBreakdown
	return json.Marshal(c)
}
