package dashboard_test

import (
	"net/url"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/dashboard"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/usersettings"
)

type page struct {
	YearMonth        string
	Income, Expense  float64
	TodayExpense     float64
	StockMarketValue float64
	Preferences      usersettings.Dashboard
	Comparison       struct{ Window *dashboard.ComparisonWindow }
	CashOutlook      struct{ Today string }
	Recent           []map[string]any
}

func TestDashboard(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	for _, id := range []string{"u", "viewer", "data"} {
		testdb.User(t, s, id)
	}
	testdb.Exec(t, s, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at)
		VALUES ('L', '家用', 'u', 'data', 'America/Los_Angeles', 1, 1)`)
	testdb.Exec(t, s, `INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ('L', 'u', 'owner'), ('L', 'viewer', 'viewer')`)
	testdb.Exec(t, s, `INSERT INTO categories (id, user_id, name, type, color) VALUES ('food', 'data', '餐飲', 'expense', '#111111')`)
	testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, date, category_id, created_at) VALUES
		('own', 'viewer', 'expense', 7, '2026-12-23', NULL, 1),
		('a', 'data', 'expense', 30, '2026-12-22', 'food', 1), ('b', 'data', 'income', 0.5, '2026-12-22', NULL, 2), ('c', 'data', 'expense', 1, '2026-12-23', NULL, 3)`)
	testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, current_price) VALUES ('s', 'viewer', '2330', '台積電', 600), ('x', 'data', '1', '帳本', 9)`)
	testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, type, shares, price, date) VALUES
		('s', 'viewer', 's', 'buy', 2, 500, '2026-01-02'), ('x', 'data', 'x', 'buy', 1, 1, '2026-01-02')`)
	a := testapi.New(t, s, dashboard.Register)

	own := testapi.Read[page](t, a.Do("viewer", "GET", "/api/dashboard?yearMonth=2026-13", ""), 200) // 看不懂的月份當成本月
	if own.YearMonth != "2026-12" || own.Expense != 7 || own.TodayExpense != 7 || own.CashOutlook.Today != "2026-12-23" || own.StockMarketValue != 1200 {
		t.Errorf("個人帳本得到 %+v", own)
	}
	// 收支屬於帳本，帳本時區還是 22 日；股票仍是登入的人自己的。
	shared := testapi.Read[page](t, a.Do("viewer", "GET", "/api/dashboard", "", "X-Ledger-Id", "L"), 200)
	if shared.Expense != 31 || shared.Income != 0.5 || shared.TodayExpense != 30 || shared.CashOutlook.Today != "2026-12-22" || shared.StockMarketValue != 1200 {
		t.Errorf("共用帳本得到 %+v", shared)
	}
	if len(shared.Recent) != 3 || shared.Recent[0]["id"] != "c" || shared.Recent[2]["cat_name"] != "餐飲" || shared.Recent[2]["exclude_from_stats"] != 0.0 {
		t.Errorf("最近交易得到 %v", shared.Recent)
	}
	if next := testapi.Read[page](t, a.Do("viewer", "GET", "/api/dashboard?yearMonth=2027-01", ""), 200); next.Comparison.Window != nil || next.YearMonth != "2027-01" {
		t.Errorf("未來的月份得到 %+v", next)
	}

	layout := url.PathEscape(`{"layout":{"moduleOrder":["recent"],"hiddenModules":["summary"]},"updatedAt":99}`)
	got := testapi.Read[page](t, a.Do("viewer", "GET", "/api/dashboard", "", "Cookie", usersettings.DashboardCookieName("viewer")+"="+layout, "X-Ledger-Id", "L"), 200)
	if got.Preferences.UpdatedAt != 99 || got.Preferences.Layout.ModuleOrder[0] != "recent" {
		t.Errorf("版面沒有採用這個瀏覽器的設定：%+v", got.Preferences)
	}
	a.Want("", "GET", "/api/dashboard", "", 401, `{"error":"未登入"}`)
}
