package accounts

import (
	"context"
	"time"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/rates"
)

// Cycle 是信用卡的一期帳單，包含頭尾兩天。
type Cycle struct {
	Start string `json:"start"`
	End   string `json:"end"`
}

// StatementCycle 對應 creditCardStatementCycle：today 所在、還沒結帳的那一期。
//
// 範圍是上一個結帳日的隔天到下一個結帳日（今天結帳也算這一期）。當月沒有結帳日那一天時
// 改用月底。沒有設定結帳日或 today 不是日期時回傳 false。
func StatementCycle(day *int64, today string) (Cycle, bool) {
	at, err := time.Parse(time.DateOnly, today)
	if day = ClosingDay(day); day == nil || err != nil {
		return Cycle{}, false
	}
	month := at.AddDate(0, 0, 1-at.Day())
	end := closingDate(month, *day)
	if at.After(end) {
		month = month.AddDate(0, 1, 0)
		end = closingDate(month, *day)
	}
	start := closingDate(month.AddDate(0, -1, 0), *day).AddDate(0, 0, 1)
	return Cycle{start.Format(time.DateOnly), end.Format(time.DateOnly)}, true
}

// closingDate 回傳某個月的結帳日，month 是該月 1 日。
func closingDate(month time.Time, day int64) time.Time {
	last := month.AddDate(0, 1, -1)
	return month.AddDate(0, 0, min(int(day), last.Day())-1)
}

// StatementCycles 對應 creditCardStatementCycles，從這一期往前列出 count 期，最新的在前面。
// count 限制在 1 到 36。
func StatementCycles(day *int64, today string, count int) []Cycle {
	out := []Cycle{}
	for range max(1, min(36, count)) {
		cycle, ok := StatementCycle(day, today)
		if !ok {
			break
		}
		out = append(out, cycle)
		today = shiftDay(cycle.Start, -1)
	}
	return out
}

// PaymentWindow 對應 creditCardPaymentWindow：結帳日為 cycleEnd 的帳單，在下一期內的轉入才算它的繳款。
func PaymentWindow(day *int64, cycleEnd string) (Cycle, bool) {
	return StatementCycle(day, shiftDay(cycleEnd, 1))
}

func shiftDay(date string, days int) string {
	at, err := time.Parse(time.DateOnly, date)
	if err != nil {
		return ""
	}
	return at.AddDate(0, 0, days).Format(time.DateOnly)
}

// span 是一段期間裡的一種交易。
type span struct {
	kind string // expense 或 transfer_in
	Cycle
}

// spanTotals 計算每一段的合計，以卡片的幣別計，四捨五入到小數第 2 位。rate 是卡片幣別換成台幣的匯率。
//
// 每一筆都和餘額一樣用 Delta 換算，所以這一期、上一期、欠款與還款建議對得起來。
// v6 直接加總原幣金額，台幣卡刷 100 美元會算成 100 元。
func spanTotals(ctx context.Context, db dbq.DBTX, a dbq.Account, rate float64, spans []span) ([]float64, error) {
	out := make([]float64, len(spans))
	if len(spans) == 0 {
		return out, nil
	}
	from, to := spans[0].Start, spans[0].End
	for _, s := range spans {
		from, to = min(from, s.Start), max(to, s.End)
	}
	rows, err := dbq.New(db).AccountsSpanEntries(ctx, dbq.AccountsSpanEntriesParams{UserID: a.UserID, AccountID: a.ID, FromDate: from, ToDate: to})
	if err != nil {
		return nil, err
	}
	currency := money.NormalizeCurrency(deref(a.Currency))
	for i, s := range spans {
		for _, e := range rows {
			if e.Type == s.kind && e.Date >= s.Start && e.Date <= s.End {
				out[i] += Delta(Entry{e.Type, e.Amount, e.Currency, e.OriginalAmount}, currency, rate)
			}
		}
		if s.kind == "expense" {
			out[i] = -out[i]
		}
		out[i] = money.Round2(out[i]) + 0 // 加 0 讓 -0 變成 0
	}
	return out, nil
}

// CycleSpending 是信用卡在一期內刷了多少，以卡片的幣別計，和帳戶頁的 cycleSpending 相同。
func CycleSpending(ctx context.Context, db dbq.DBTX, ownerID, cardID, currency string, cycle Cycle) (float64, error) {
	rate, err := rates.ToTWD(ctx, db, ownerID, currency)
	if err != nil {
		return 0, err
	}
	totals, err := spanTotals(ctx, db, dbq.Account{ID: cardID, UserID: ownerID, Currency: &currency}, rate, []span{{"expense", cycle}})
	if err != nil {
		return 0, err
	}
	return totals[0], nil
}
