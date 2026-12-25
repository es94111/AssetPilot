// Package calendar 提供行事曆，對應 lib/calendarEvents.ts 與 app/api/calendar。
//
// 行事曆只有交易、股利和固定收支的預計入帳日。日期範圍的計算在 usertime。
package calendar

import (
	"cmp"
	"context"
	"math"
	"slices"

	"golang.org/x/text/collate"
	"golang.org/x/text/language"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/recurring"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// Event 對應 CalendarEvent。Kind 是 transaction、dividend 或 recurring，每一種輸出的欄位不同。
type Event struct {
	ID       string `json:"id"`
	Date     string `json:"date"`
	Kind     string `json:"kind"`
	Type     string `json:"type"`
	Note     string `json:"note"`
	Currency string `json:"currency"`
	*Entry
	*Dividend
}

// Entry 是交易和固定收支才有的欄位。Frequency 只有固定收支才有。
type Entry struct {
	Amount       float64 `json:"amount"` // 原幣金額
	CategoryName *string `json:"categoryName"`
	AccountName  *string `json:"accountName"`
	Frequency    *string `json:"frequency,omitzero"`
}

// Dividend 是股利才有的欄位。
type Dividend struct {
	StockSymbol         *string `json:"stockSymbol"`
	StockName           *string `json:"stockName"`
	CashDividend        float64 `json:"cashDividend"`
	StockDividendShares float64 `json:"stockDividendShares"`
}

// DailyTotal 是一天的收支合計（台幣）。
type DailyTotal struct {
	Income  float64 `json:"income"`
	Expense float64 `json:"expense"`
}

// Events 對應 buildCalendarEvents，列出區間內的事件，依日期、種類、ID 排序。
//
// ownerID 是帳本的資料擁有者。要和 DailyTotals 一致時，db 傳 ReadSnapshot 的交易。
func Events(ctx context.Context, db dbq.DBTX, ownerID string, r usertime.CalendarRange) ([]Event, error) {
	q := dbq.New(db)
	entries, err := q.CalendarTransactions(ctx, dbq.CalendarTransactionsParams{UserID: ownerID, FromDate: r.From, ToDate: r.To})
	if err != nil {
		return nil, err
	}
	dividends, err := q.CalendarDividends(ctx, dbq.CalendarDividendsParams{UserID: ownerID, FromDate: r.From, ToDate: r.To})
	if err != nil {
		return nil, err
	}
	schedules, err := q.CalendarSchedules(ctx, ownerID)
	if err != nil {
		return nil, err
	}
	stopped, err := recurring.Stopped(ctx, db, ownerID)
	if err != nil {
		return nil, err
	}
	schedules = slices.DeleteFunc(schedules, func(s dbq.CalendarSchedulesRow) bool { return stopped[s.ID] })
	return build(r, entries, dividends, schedules), nil
}

// DailyTotals 對應 buildCalendarDailyTotals，只列出有收支的日期。
func DailyTotals(ctx context.Context, db dbq.DBTX, ownerID string, r usertime.CalendarRange) (map[string]DailyTotal, error) {
	rows, err := dbq.New(db).CalendarDailyTotals(ctx, dbq.CalendarDailyTotalsParams{UserID: ownerID, FromDate: r.From, ToDate: r.To})
	if err != nil {
		return nil, err
	}
	return sumDays(r, rows), nil
}

func build(r usertime.CalendarRange, entries []dbq.CalendarTransactionsRow, dividends []dbq.CalendarDividendsRow, schedules []dbq.CalendarSchedulesRow) []Event {
	events := []Event{}
	if !valid(r) {
		return events
	}
	for _, e := range entries {
		if within(r, e.Date) {
			events = append(events, Event{
				ID: "transaction:" + e.ID, Date: e.Date, Kind: "transaction", Type: e.Type, Note: deref(e.Note), Currency: currency(e.Currency),
				Entry: &Entry{Amount: finite(e.Amount), CategoryName: e.CategoryName, AccountName: e.AccountName},
			})
		}
	}
	for _, v := range dividends {
		if within(r, v.Date) {
			events = append(events, Event{
				ID: "dividend:" + v.ID, Date: v.Date, Kind: "dividend", Type: "dividend", Note: deref(v.Note), Currency: currency(v.Currency),
				Dividend: &Dividend{v.Symbol, v.StockName, finite(deref(v.CashDividend)), finite(deref(v.StockDividendShares))},
			})
		}
	}
	events = append(events, occurrences(r, schedules)...)
	// 舊資料的 ID 不一定是 UUID，所以照 Node 的 localeCompare 排序，不直接比字串。
	order := collate.New(language.AmericanEnglish)
	slices.SortStableFunc(events, func(a, b Event) int {
		if n := cmp.Or(cmp.Compare(a.Date, b.Date), cmp.Compare(a.Kind, b.Kind)); n != 0 {
			return n
		}
		return order.CompareString(a.ID, b.ID)
	})
	return events
}

// occurrences 展開固定收支在區間內還沒入帳的日期。
func occurrences(r usertime.CalendarRange, schedules []dbq.CalendarSchedulesRow) []Event {
	before, ok := usertime.AddDays(r.From, -1)
	if !ok {
		return nil
	}
	var events []Event
	for _, s := range schedules {
		rate := finite(jsin.Number(deref(s.FxRate)))
		if rate == 0 {
			rate = 1
		}
		amount, code := finite(s.Amount), currency(s.Currency)
		if code != "TWD" {
			amount /= rate // 固定收支存的是台幣
		}
		for _, date := range recurring.DatesInWindow(recurring.Window{
			StartDate: deref(s.StartDate), LastGenerated: deref(s.LastGenerated), Frequency: s.Frequency,
			After: before, Through: r.To, Max: 100,
		}) {
			events = append(events, Event{
				ID: "recurring:" + s.ID + ":" + date, Date: date, Kind: "recurring", Type: s.Type, Note: deref(s.Note), Currency: code,
				Entry: &Entry{Amount: amount, CategoryName: s.CategoryName, AccountName: s.AccountName, Frequency: &s.Frequency},
			})
		}
	}
	return events
}

func sumDays(r usertime.CalendarRange, rows []dbq.CalendarDailyTotalsRow) map[string]DailyTotal {
	totals := map[string]DailyTotal{}
	if !valid(r) {
		return totals
	}
	for _, row := range rows {
		if !within(r, row.Date) {
			continue
		}
		day := totals[row.Date]
		switch row.Type {
		case "income":
			day.Income += finite(row.Total)
		case "expense":
			day.Expense += finite(row.Total)
		default:
			continue
		}
		totals[row.Date] = day
	}
	return totals
}

func valid(r usertime.CalendarRange) bool {
	return usertime.IsCalendarDate(r.From) && usertime.IsCalendarDate(r.To) && r.From <= r.To
}

// within 也會排除格式不對的日期，它們仍可能落在 SQL 的文字比較範圍內。
func within(r usertime.CalendarRange, date string) bool {
	return usertime.IsCalendarDate(date) && date >= r.From && date <= r.To
}

func currency(code *string) string { return cmp.Or(deref(code), "TWD") }

func finite(x float64) float64 {
	if math.IsNaN(x) || math.IsInf(x, 0) {
		return 0
	}
	return x
}

func deref[T any](p *T) T {
	if p == nil {
		var zero T
		return zero
	}
	return *p
}
