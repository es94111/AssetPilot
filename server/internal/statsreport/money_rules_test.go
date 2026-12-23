package statsreport_test

import (
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 統計信的美股市值與成本要換算成台幣，匯率和儀表板相同。和 Node 的核對在 TestQueriesMatchNode。
func TestUSStocksAreInTWD(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u")
	testdb.Exec(t, db, `INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at, is_manual) VALUES ('u', 'USD', '30', 1, 1)`)
	testdb.Exec(t, db, `INSERT INTO stocks (id, user_id, symbol, name, market, currency, current_price) VALUES ('s', 'u', 'AAPL', 'Apple', 'US', 'USD', 200), ('tw', 'u', '2330', '台積電', 'TW', 'TWD', 600)`)
	testdb.Exec(t, db, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price) VALUES ('t', 'u', 's', '2026-01-02', 'buy', 100, 150), ('w', 'u', 'tw', '2026-01-02', 'buy', 1000, 500)`)
	mail, err := open(t, db, nil).service().Build(t.Context(), "u", "daily", "Asia/Taipei", "名稱", "u@example.test", time.UnixMilli(start))
	if err != nil {
		t.Fatal(err)
	}
	for name, want := range map[string]string{"成本 450,000 + 500,000": "TWD 950,000", "市值 600,000 + 600,000": "TWD 1,200,000", "未實現損益": "TWD 250,000"} {
		if !strings.Contains(mail.HTML, ">"+want+"<") && !strings.Contains(mail.HTML, "+"+want+"<") {
			t.Errorf("%s應是 %s", name, want)
		}
	}
}
