package calendar_test

import (
	"fmt"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/calendar"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// setup 建立使用者 u、viewer，以及兩人共用的帳本 L。帳本資料屬於 data，時區是洛杉磯。
func setup(t *testing.T) (*store.Store, *testapi.API) {
	s := testdb.New(t)
	for _, id := range []string{"u", "viewer", "data"} {
		testdb.User(t, s, id)
	}
	testdb.Exec(t, s, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at)
		VALUES ('L', '家用', 'u', 'data', 'America/Los_Angeles', 1, 1)`)
	testdb.Exec(t, s, `INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ('L', 'u', 'owner'), ('L', 'viewer', 'viewer')`)
	testdb.Exec(t, s, `INSERT INTO categories (id, user_id, name, type) VALUES ('food', 'u', '餐飲', 'expense')`)
	testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name) VALUES ('cash', 'u', '現金')`)
	return s, testapi.New(t, s, calendar.Register)
}

func TestCalendar(t *testing.T) {
	s, a := setup(t)
	testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, currency, original_amount, date, category_id, account_id, note, exclude_from_stats) VALUES
		('b', 'u', 'expense', 315, 'USD', 10, '2024-02-29', 'food', 'cash', '午餐', 0),
		('a', 'u', 'expense', 100, 'TWD', 0, '2024-02-29', NULL, NULL, NULL, NULL),
		('hidden', 'u', 'expense', 1000, 'TWD', 0, '2024-02-29', 'food', 'cash', '', 1),
		('move', 'u', 'transfer_out', 2000, 'TWD', 0, '2024-02-29', NULL, 'cash', '', 0),
		('in', 'u', 'income', 50, 'TWD', 50, '2024-02-25', NULL, 'gone', '', 0),
		('out', 'u', 'income', 50, 'TWD', 50, '2024-03-03', NULL, NULL, '', 0),
		('theirs', 'viewer', 'income', 50, 'TWD', 50, '2024-02-29', NULL, NULL, '', 0)`)
	testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, currency) VALUES ('s', 'u', '2330', '台積電', 'TWD')`)
	testdb.Exec(t, s, `ALTER TABLE stock_dividends DROP CONSTRAINT stock_dividends_stock_fk`) // 舊資料可能找不到股票
	testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, amount, date, cash_dividend, stock_dividend_shares, note) VALUES
		('d', 'u', 's', 80, '2024-02-29', 80, 1.5, '配息'), ('e', 'u', 'gone', 80, '2024-02-28', NULL, NULL, NULL)`)
	testdb.Exec(t, s, `INSERT INTO recurring (id, user_id, type, amount, currency, fx_rate, category_id, account_id, frequency, start_date, last_generated, note, is_active) VALUES
		('r', 'u', 'expense', 315, 'USD', '31.5', 'food', 'cash', 'monthly', '2024-01-31', '2024-01-31', '房租', 1),
		('off', 'u', 'expense', 1, 'TWD', '1', NULL, NULL, 'daily', '2024-01-31', NULL, '', 0)`)
	const (
		moved = `{"id":"transaction:move","date":"2024-02-29","kind":"transaction","type":"transfer_out","note":"","amount":2000,"currency":"TWD","categoryName":null,"accountName":"現金"}`
		none  = `{"id":"transaction:hidden","date":"2024-02-29","kind":"transaction","type":"expense","note":"","amount":1000,"currency":"TWD","categoryName":"餐飲","accountName":"現金"}`
	)
	a.Want("u", "GET", "/api/calendar?view=week&date=2024-02-29", "", 200, `{"anchor":"2024-02-29","view":"week",
		"range":{"from":"2024-02-25","to":"2024-03-02"},"timezone":"Asia/Taipei","today":"2026-12-23","events":[
		{"id":"transaction:in","date":"2024-02-25","kind":"transaction","type":"income","note":"","amount":50,"currency":"TWD","categoryName":null,"accountName":null},
		{"id":"dividend:e","date":"2024-02-28","kind":"dividend","type":"dividend","note":"","currency":"TWD","stockSymbol":null,"stockName":null,"cashDividend":0,"stockDividendShares":0},
		{"id":"dividend:d","date":"2024-02-29","kind":"dividend","type":"dividend","note":"配息","currency":"TWD","stockSymbol":"2330","stockName":"台積電","cashDividend":80,"stockDividendShares":1.5},
		{"id":"recurring:r:2024-02-29","date":"2024-02-29","kind":"recurring","type":"expense","note":"房租","amount":10,"currency":"USD","categoryName":"餐飲","accountName":"現金","frequency":"monthly"},
		{"id":"transaction:a","date":"2024-02-29","kind":"transaction","type":"expense","note":"","amount":100,"currency":"TWD","categoryName":null,"accountName":null},
		{"id":"transaction:b","date":"2024-02-29","kind":"transaction","type":"expense","note":"午餐","amount":10,"currency":"USD","categoryName":"餐飲","accountName":"現金"},
		`+none+`,`+moved+`],
		"dailyTotals":{"2024-02-25":{"income":50,"expense":0},"2024-02-29":{"income":0,"expense":415}}}`)
	if got := a.Do("u", "GET", "/api/calendar", "").Header().Get("Cache-Control"); got != "private, no-store" {
		t.Errorf("Cache-Control 是 %q", got)
	}
}

func TestCalendarQuery(t *testing.T) {
	_, a := setup(t)
	bad := func(field, message string) string {
		return fmt.Sprintf(`{"error":%q,"code":"ValidationError","field":%q}`, message, field)
	}
	for query, want := range map[string]string{
		"date=2026-02-30&view=day": bad("date", "日期格式無效"),
		"date=2026-2-1":            bad("date", "日期格式無效"),
		"view=day":                 bad("view", "檢視模式無效"),
		"date=9999-12-31":          bad("date", "日期範圍無效"),
		"date=0000-01-01":          bad("date", "日期範圍無效"),
		"weekStart=mon":            bad("weekStart", "每週的第一天無效"),
	} {
		a.Want("u", "GET", "/api/calendar?"+query, "", 400, want)
	}
	a.Want("", "GET", "/api/calendar", "", 401, `{"error":"未登入"}`)
	const month = `{"anchor":"2026-12-23","view":"month","range":{"from":"2026-11-29","to":"2027-01-09"},"timezone":"Asia/Taipei","today":"2026-12-23","events":[],"dailyTotals":{}}`
	a.Want("u", "GET", "/api/calendar", "", 200, month)
	a.Want("u", "GET", "/api/calendar?date=&view=", "", 200, month)
	a.Want("u", "GET", "/api/calendar?weekStart=sunday", "", 200, month)
	a.Want("u", "GET", "/api/calendar?weekStart=", "", 200, month)
	a.Want("u", "GET", "/api/calendar?weekStart=monday", "", 200, strings.Replace(month, `"from":"2026-11-29","to":"2027-01-09"`, `"from":"2026-11-30","to":"2027-01-10"`, 1))
}

// 從星期一開始：每一天都落在自己那一週，月曆六週都包含整個月，頭尾多出來的那一天資料也換過來。
func TestCalendarFromMonday(t *testing.T) {
	s, a := setup(t)
	testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, currency, date, exclude_from_stats) SELECT to_char(d, 'MMDD'), 'u', 'expense', 1, 'TWD', to_char(d, 'YYYY-MM-DD'), 0
		FROM generate_series(date '2026-01-20', date '2026-04-20', '1 day') d`)
	type body struct {
		Range       usertime.CalendarRange
		DailyTotals map[string]any
	}
	get := func(query string) body {
		t.Helper()
		got := testapi.Read[body](t, a.Do("u", "GET", "/api/calendar?weekStart=monday&"+query, ""), 200)
		if n := len(got.DailyTotals); n != 42 && n != 7 || got.DailyTotals[got.Range.From] == nil || got.DailyTotals[got.Range.To] == nil {
			t.Errorf("%s 有 %d 天的合計", query, n)
		}
		return got
	}
	for day := time.Date(2026, 2, 20, 0, 0, 0, 0, time.UTC); day.Before(time.Date(2026, 3, 10, 0, 0, 0, 0, time.UTC)); day = day.AddDate(0, 0, 1) {
		date := day.Format(time.DateOnly)
		r := get("view=week&date=" + date).Range
		from, _ := time.Parse(time.DateOnly, r.From)
		if from.Weekday() != time.Monday || date < r.From || date > r.To || from.AddDate(0, 0, 6).Format(time.DateOnly) != r.To {
			t.Errorf("%s 那一週是 %v", date, r)
		}
	}
	// 2026 年 2 月 1 日是星期日，3 月也是：從星期一開始時，1 日排在第一列的最後一格。
	for month, want := range map[string]usertime.CalendarRange{"02": {From: "2026-01-26", To: "2026-03-08"}, "03": {From: "2026-02-23", To: "2026-04-05"}} {
		if got := get("date=2026-" + month + "-15").Range; got != want {
			t.Errorf("%s 月得到 %v，應為 %v", month, got, want)
		}
	}
}

// 共用帳本：交易、固定收支、股利和時區都屬於帳本，不會出現檢視的人自己的資料。
func TestCalendarSharedLedger(t *testing.T) {
	s, a := setup(t)
	for _, owner := range []string{"u", "viewer", "data"} {
		testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name) VALUES ($1::text || '-s', $1, '2330', '台積電')`, owner)
		testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, date) VALUES ($1::text || '-t', $1, 'expense', 5, '2026-12-20')`, owner)
		testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, amount, date) VALUES ($1::text || '-d', $1, $1::text || '-s', 5, '2026-12-20')`, owner)
		testdb.Exec(t, s, `INSERT INTO recurring (id, user_id, type, amount, frequency, start_date, last_generated) VALUES ($1::text || '-r', $1, 'expense', 5, 'yearly', '2025-12-30', '2025-12-30')`, owner)
	}
	got := testapi.Read[struct {
		Today, Timezone string
		Events          []struct{ ID string }
	}](t, a.Do("viewer", "GET", "/api/calendar", "", "X-Ledger-Id", "L"), 200)
	var ids []string
	for _, e := range got.Events {
		ids = append(ids, e.ID)
	}
	if want := []string{"dividend:data-d", "transaction:data-t", "recurring:data-r:2026-12-30"}; !slices.Equal(ids, want) {
		t.Errorf("得到 %s，應為 %s", strings.Join(ids, " "), strings.Join(want, " "))
	}
	if got.Today != "2026-12-22" || got.Timezone != "America/Los_Angeles" {
		t.Errorf("應用帳本的時區，得到 %s %s", got.Today, got.Timezone)
	}
}
