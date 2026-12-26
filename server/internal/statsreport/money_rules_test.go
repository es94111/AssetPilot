package statsreport_test

import (
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/statsreport"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 統計信的美股市值與成本要換算成台幣，匯率和儀表板相同。和 Node 的核對在 TestQueriesMatchNode。
func TestUSStocksAreInTWD(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u")
	testdb.Exec(t, db, `INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at, is_manual) VALUES ('u', 'USD', '30', 1, 1)`)
	testdb.Exec(t, db, `INSERT INTO stocks (id, user_id, symbol, name, market, currency, current_price) VALUES ('s', 'u', 'AAPL', 'Apple', 'US', 'USD', 200), ('tw', 'u', '2330', '台積電', 'TW', 'TWD', 600)`)
	testdb.Exec(t, db, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price) VALUES ('t', 'u', 's', '2026-01-02', 'buy', 100, 150), ('w', 'u', 'tw', '2026-01-02', 'buy', 1000, 500)`)
	mail, err := open(t, db, nil).service().Build(t.Context(), "u", "monthly", "Asia/Taipei", statsreport.Reader{Name: "名稱", Address: "u@example.test"}, time.UnixMilli(start))
	if err != nil {
		t.Fatal(err)
	}
	for name, want := range map[string]string{"成本 450,000 + 500,000": "NT$950,000", "市值 600,000 + 600,000": "NT$1,200,000", "帳面損益": "&#43;250,000", "報酬率": "▲ 26.32%"} {
		if !strings.Contains(mail.HTML, ">"+want+"<") {
			t.Errorf("%s應是 %s", name, want)
		}
	}
}

// 外幣帳戶的餘額用帳戶自己的幣別計算，轉入是增加，和帳戶頁顯示的相同。
func TestForeignAccountBalance(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u")
	testdb.Exec(t, db, `INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at, is_manual) VALUES ('u', 'USD', '30', 1, 1)`)
	testdb.Exec(t, db, `INSERT INTO accounts (id, user_id, name, initial_balance, currency) VALUES ('usd', 'u', '美元', 1000, 'USD'), ('twd', 'u', '台幣', 10000, 'TWD')`)
	testdb.Exec(t, db, `INSERT INTO transactions (id, user_id, account_id, type, amount, currency, original_amount, twd_amount, date) VALUES
		('a', 'u', 'usd', 'expense', 3000, 'USD', 100, 3000, '2026-01-02'), ('b', 'u', 'usd', 'income', 6000, 'TWD', 6000, 6000, '2026-01-02'),
		('c', 'u', 'twd', 'transfer_in', 5000, 'TWD', 5000, 5000, '2026-01-02')`)
	mail, err := open(t, db, nil).service().Build(t.Context(), "u", "daily", "Asia/Taipei", statsreport.Reader{Name: "名稱", Address: "u@example.test"}, time.UnixMilli(start))
	if err != nil {
		t.Fatal(err)
	}
	for _, want := range []string{">US$1,100.00<", ">NT$15,000<"} { // 1000 - 100 + 6000/30、10000 + 5000
		if !strings.Contains(mail.HTML, want) {
			t.Errorf("信件裡沒有 %s", want)
		}
	}
}
