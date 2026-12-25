package dashboard

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// decode 讀取成功的回應。
func decode(t testing.TB, w *httptest.ResponseRecorder, out any) {
	t.Helper()
	if err := json.Unmarshal(w.Body.Bytes(), out); err != nil || w.Code != 200 {
		t.Fatalf("得到 %d %.500s（%v）", w.Code, w.Body, err)
	}
}

func (p worthPoint) String() string {
	return fmt.Sprintf("%s %v=%v|%v|%v %v", p.Date, p.Total, p.Cash, p.Stocks, p.Debt, p.Complete)
}

func points(t *testing.T, a *testapi.API, query string) []string {
	t.Helper()
	var body struct{ Points []worthPoint }
	decode(t, a.Do("u", "GET", "/api/net-worth"+query, ""), &body)
	var out []string
	for _, p := range body.Points {
		out = append(out, p.String())
	}
	return out
}

func wantPoints(t *testing.T, got []string, want ...string) {
	t.Helper()
	if strings.Join(got, "\n") != strings.Join(want, "\n") {
		t.Errorf("得到\n%s\n應為\n%s", strings.Join(got, "\n"), strings.Join(want, "\n"))
	}
}

func TestNetWorth(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testdb.User(t, s, "u")
	testdb.User(t, s, "empty")
	a := testapi.New(t, s, Register) // 2026-12-23
	testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name, category, account_type, initial_balance, currency, exclude_from_total, is_active) VALUES
		('bank', 'u', '銀行', 'bank', '銀行', 1000, 'TWD', 0, 1), ('usd', 'u', '美元', 'bank', '銀行', 10, 'USD', 0, 1),
		('card', 'u', '卡', 'credit_card', '信用卡', 0, 'TWD', 0, 0), ('old', 'u', '舊卡', '', '信用卡', 0, 'TWD', 0, 1),
		('hidden', 'u', '不計入', 'bank', '銀行', 99999, 'TWD', 1, 1)`)
	testdb.Exec(t, s, `INSERT INTO exchange_rates (user_id, currency, rate_to_twd) VALUES ('u', 'USD', '30')`)
	testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, currency, original_amount, date, account_id) VALUES
		('1', 'u', 'income', 500, 'TWD', 500, '2026-10-31', 'bank'), ('2', 'u', 'expense', 2000, 'TWD', 2000, '2026-11-01', 'bank'),
		('3', 'u', 'expense', 300, 'TWD', 300, '2026-11-30', 'card'), ('4', 'u', 'income', 310, 'USD', 10, '2026-11-15', 'usd'),
		('5', 'u', 'transfer_in', 400, 'TWD', 400, '2026-12-01', 'card'), ('6', 'u', 'expense', 50, 'TWD', 50, '2026-12-23', 'old'),
		('7', 'u', 'expense', 7, 'TWD', 7, '2026-12-31', 'hidden'), ('8', 'u', 'income', 1, 'TWD', 1, '2026-12-31', 'bank')`)
	// 銀行透支是負的現金，信用卡多繳的錢是現金，欠款才是 debt。停用的卡照算，最後一點包含未來的交易，都和帳戶頁相同。
	wantPoints(t, points(t, a, "?months=4"),
		"2026-09-30 1300=1300|0|0 true", "2026-10-31 1800=1800|0|0 true", "2026-11-30 -200=100|0|-300 true", "2026-12-23 151=201|0|-50 true")

	testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, market, name, currency, current_price, delisted) VALUES
		('tw', 'u', '2330', 'TW', '台', 'TWD', 100, 0), ('us', 'u', 'AAPL', 'US', '美', 'USD', 2, 0), ('gone', 'u', '9', 'TW', '下市', 'TWD', 5, 1)`)
	testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, type, shares, price, date) VALUES
		('a', 'u', 'tw', 'buy', 10, 50, '2026-10-31'), ('b', 'u', 'tw', 'sell', 4, 60, '2026-11-30'), ('c', 'u', 'tw', 'buy', 1, 60, '2026-12-01'),
		('d', 'u', 'us', 'buy', 0.5, 1, '2026-12-02'), ('e', 'u', 'gone', 'buy', 2, 1, '2026-10-01'), ('f', 'u', 'gone', 'sell', 2, 1, '2026-11-02')`)
	testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares) VALUES ('v', 'u', 'tw', '2026-11-10', 0, 2)`)
	testdb.Exec(t, s, `INSERT INTO stock_month_close_prices (symbol, year_month, close_price) VALUES ('2330', '2026-10', 80), ('2330', '2026-11', 90.5), ('2330', '2026-12', 1), ('AAPL', '2026-11', 7)`)
	// 10 月底 10 股 × 80，下市的 2 股沒有收盤價，用目前的 5 元代替，所以不完整。11 月底含沒有入帳的配股：8 股 × 90.5。
	// 今天用目前的股價：9 股 × 100 + 0.5 股 × 2 美元 × 30。
	wantPoints(t, points(t, a, "?months=4"),
		"2026-09-30 1300=1300|0|0 true", "2026-10-31 2610=1800|810|0 false", "2026-11-30 524=100|724|-300 true", "2026-12-23 1081=201|930|-50 true")

	// 沒有股價的持股不算進去。沒有匯率的幣別也不算，帳戶沒有餘額時不影響。
	testdb.Exec(t, s, `UPDATE stocks SET current_price = 0 WHERE id = 'us'`)
	testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name, category, initial_balance, currency) VALUES ('sgd', 'u', '新幣', 'bank', 0, 'SGD'), ('krw', 'u', '韓元', 'bank', 0, 'KRW')`)
	wantPoints(t, points(t, a, "?months=1"), "2026-12-23 1051=201|900|-50 false")
	testdb.Exec(t, s, `UPDATE stocks SET current_price = 2 WHERE id = 'us'`)
	wantPoints(t, points(t, a, "?months=1"), "2026-12-23 1081=201|930|-50 true")
	testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, currency, original_amount, date, account_id) VALUES ('9', 'u', 'income', 24, 'SGD', 1, '2026-12-05', 'sgd')`)
	wantPoints(t, points(t, a, "?months=2"), "2026-11-30 524=100|724|-300 true", "2026-12-23 1081=201|930|-50 false")
	var home homePayload
	decode(t, a.Do("u", "GET", "/api/home", ""), &home)
	if got := fmt.Sprint(home.NetWorth.MissingRates, home.NetWorth.UnpricedStocks, home.NetWorth.Total); got != "[SGD] 0 1081" {
		t.Errorf("首頁的總資產得到 %s", got)
	}

	for query, count := range map[string]int{"": 12, "?months=x": 12, "?months=0": 1, "?months=-5": 1, "?months=60": 60, "?months=999": 60} {
		if got := points(t, a, query); len(got) != count {
			t.Errorf("%q 有 %d 點，應為 %d", query, len(got), count)
		}
	}
	a.Want("empty", "GET", "/api/net-worth?months=1", "", 200, `{"points":[{"date":"2026-12-23","total":0,"cash":0,"stocks":0,"debt":0,"complete":true}]}`)
	a.Want("", "GET", "/api/net-worth", "", 401, `{"error":"未登入"}`)
}

// counter 計算送出幾句查詢。
type counter struct {
	pgx.Tx
	n *int
}

func (c counter) Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error) {
	*c.n++
	return c.Tx.Query(ctx, sql, args...)
}

func (c counter) QueryRow(ctx context.Context, sql string, args ...any) pgx.Row {
	*c.n++
	return c.Tx.QueryRow(ctx, sql, args...)
}

func (c counter) Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error) {
	*c.n++
	return c.Tx.Exec(ctx, sql, args...)
}

// 查詢次數不能隨月數、帳戶數、幣別數或持股數增加。
func TestNetWorthQueryCount(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testdb.User(t, s, "u")
	count := func(months int) int {
		n := 0
		if err := s.ReadSnapshot(t.Context(), func(tx pgx.Tx) error {
			_, err := loadWorthPoints(t.Context(), counter{tx, &n}, "u", "2026-12-23", months)
			return err
		}); err != nil {
			t.Fatal(err)
		}
		return n
	}
	add := func(from, to int) {
		testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name, category, initial_balance, currency)
			SELECT 'a' || n, 'u', 'a', 'bank', 1, (ARRAY['USD', 'JPY', 'EUR', 'SGD', 'KRW', 'TWD'])[n % 6 + 1] FROM generate_series($1::int, $2::int) n`, from, to)
		testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, market, name, current_price) SELECT 's' || n, 'u', 's' || n, 'TW', '', 1 FROM generate_series($1::int, $2::int) n`, from, to)
		testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, type, shares, price, date) SELECT 't' || n, 'u', 's' || n, 'buy', 1, 1, '2020-01-01' FROM generate_series($1::int, $2::int) n`, from, to)
	}
	add(1, 1)
	small := count(2)
	add(2, 60)
	if large := count(60); large != small || small > 8 {
		t.Errorf("1 檔 2 個月用 %d 句，60 檔 60 個月用 %d 句", small, large)
	}
}

// 帳本時區已經換月、世界標準時間還沒有時，以帳本為準。
func TestNetWorthTimezone(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testdb.User(t, s, "u")
	a := testapi.NewAt(t, s, time.Date(2026, 12, 31, 16, 0, 0, 0, time.UTC), Register)
	wantPoints(t, points(t, a, "?months=2"), "2026-12-31 0=0|0|0 true", "2027-01-01 0=0|0|0 true")
}
