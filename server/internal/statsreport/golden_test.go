package statsreport

import (
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/stocks"
)

// 日期範圍、金額、標題與整份 HTML 都逐字核對 buildUserStatsReport 加 renderStatsEmailHtml 的結果。
// 版面是舊的，見 node_html_test.go。
func TestEmailMatchesNode(t *testing.T) {
	bad := 0
	for i, c := range golden.Load[struct {
		Now         int64
		Freq, TZ    string
		Name, Email string
		Totals      dbq.StatsReportTotalsRow
		Accounts    []dbq.StatsReportAccountsRow
		Entries     []dbq.AccountsOwnerEntriesRow
		Categories  []topCategory
		Recent      []dbq.StatsReportRecentRow
		Days        []dbq.StatsReportDailyRow
		Stocks      []dbq.StatsReportStocksRow
		Trades      []dbq.StatsReportStockTradesRow
		Dividends   []struct {
			StockID string
			stocks.DividendShares
		}
		Rates         rates.Map
		Ranges        []string
		Subject, HTML string
	}](t, "stats-email") {
		cal, err := newCalendar(c.Freq, c.TZ, time.UnixMilli(c.Now))
		if err != nil {
			t.Fatal(err)
		}
		month, compare, period := cal.month+"%", cal.compare.start+" "+cal.compare.end, cal.period.start+" "+cal.period.end
		if got, want := strings.Join([]string{month, month, compare, compare, period, period}, "|"), strings.Join(c.Ranges, "|"); got != want {
			t.Errorf("第 %d 筆 %s %s 查詢的日期是 %s，應為 %s", i, c.Freq, c.TZ, got, want)
		}
		dividends := map[string][]stocks.DividendShares{}
		for _, d := range c.Dividends {
			dividends[d.StockID] = append(dividends[d.StockID], d.DividendShares)
		}
		r, err := assembleNode(cal, figures{
			totals: c.Totals, accounts: c.Accounts, entries: c.Entries, categories: c.Categories,
			recent: c.Recent, daily: c.Days, stocks: c.Stocks, trades: c.Trades, dividends: dividends, rates: c.Rates,
		})
		if err != nil {
			t.Fatal(err)
		}
		if got := r.nodeSubject(); got != c.Subject {
			t.Errorf("第 %d 筆標題 %q，應為 %q", i, got, c.Subject)
		}
		if got := r.nodeHTML(c.Name, c.Email); got != c.HTML {
			at := 0
			for at < min(len(got), len(c.HTML)) && got[at] == c.HTML[at] {
				at++
			}
			from := max(0, at-80)
			t.Errorf("第 %d 筆 %s 從第 %d 個位元組開始不同\nGo   %q\nNode %q", i, c.Freq, at, got[from:min(len(got), at+80)], c.HTML[from:min(len(c.HTML), at+80)])
		}
		if t.Failed() {
			if bad++; bad >= 5 {
				t.FailNow()
			}
		}
	}
}

func TestShouldRunMatchesNode(t *testing.T) {
	due := 0
	for i, c := range golden.Load[struct {
		Now int64
		TZ  string
		Row struct {
			Enabled     int64
			NotifyEmail int64 `json:"notify_email"`
			Freq        string
			Hour        int64
			Minute      int64
			Weekday     int64
			DayOfMonth  int64 `json:"day_of_month"`
			LastRun     int64 `json:"last_run"`
		}
		Out bool
	}](t, "schedule-due") {
		row := dbq.ReportSchedule{Enabled: c.Row.Enabled, NotifyEmail: c.Row.NotifyEmail, Freq: c.Row.Freq, Hour: c.Row.Hour, Minute: c.Row.Minute,
			Weekday: c.Row.Weekday, DayOfMonth: c.Row.DayOfMonth, LastRun: c.Row.LastRun}
		got, err := ShouldRun(row, c.TZ, time.UnixMilli(c.Now))
		if err != nil || got != c.Out {
			t.Fatalf("第 %d 筆 %+v 得到 %v（%v），應為 %v", i, c, got, err, c.Out)
		}
		if got {
			due++
		}
	}
	if due < 200 {
		t.Errorf("只有 %d 筆到期，案例沒有測到該寄出的情況", due)
	}
	if _, err := ShouldRun(dbq.ReportSchedule{Enabled: 1, NotifyEmail: 1, Freq: daily}, "not/a-zone", time.UnixMilli(0)); err == nil {
		t.Error("時區無效時應回傳錯誤")
	}
}
