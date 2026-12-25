package stockapi

import (
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func seedMany(b *testing.B) *store.Store {
	s := testdb.New(b)
	testdb.User(b, s, "u")
	testdb.Exec(b, s, `INSERT INTO stocks (id, user_id, symbol, name, market, stock_type, current_price, updated_at)
		SELECT 's' || n, 'u', 'S' || n, '名稱', CASE WHEN n % 5 = 0 THEN 'US' ELSE 'TW' END, 'stock', CASE WHEN n % 5 = 0 THEN 9.5 ELSE 101 END, 1 FROM generate_series(1, 30) n`)
	testdb.Exec(b, s, `INSERT INTO stock_transactions (id, user_id, stock_id, type, shares, price, fee, tax, date, created_at)
		SELECT 't' || n, 'u', 's' || (n % 30 + 1), CASE WHEN n / 30 % 3 = 2 THEN 'sell' ELSE 'buy' END, 10, 50 + n % 37, 20, 0, to_char(date '2021-01-01' + n, 'YYYY-MM-DD'), n FROM generate_series(1, 1700) n`)
	testdb.Exec(b, s, "ANALYZE")
	return s
}

// 1,700 筆交易、30 檔股票的持股清單。
//
//	go test -run '^$' -bench . ./internal/stocks/stockapi
func BenchmarkList(b *testing.B) {
	s := seedMany(b)
	a, d := daySite(b, s, &exchange{}, "stock-price")
	a.Do("u", "GET", "/api/stocks", "")
	d.Tasks.Wait()
	if _, sum := readDays(b, a.Do("u", "GET", "/api/stocks", "")); !sum.DayChangeComplete {
		b.Fatal("沒有全部補查完")
	}
	for b.Loop() {
		if w := a.Do("u", "GET", "/api/stocks", ""); w.Code != 200 {
			b.Fatal(w.Code, w.Body)
		}
	}
}
