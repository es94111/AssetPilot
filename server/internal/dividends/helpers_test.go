package dividends

import (
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const day = "2026-01-05"

// seed 建立兩位使用者。u 有台股 tw、tw2、美股 us，以及帳戶 sec、bank。
func seed(t testing.TB, s *store.Store) {
	t.Helper()
	testdb.User(t, s, "u")
	testdb.User(t, s, "other")
	for _, v := range [][4]string{{"tw", "u", "2330", "TW"}, {"tw2", "u", "2881", "TW"}, {"us", "u", "AAPL", "US"}, {"foreign", "other", "2330", "TW"}} {
		testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, market, currency) VALUES ($1, $2, $3, '名稱' || $3, $4, 'TWD')`, v[0], v[1], v[2], v[3])
	}
	for _, v := range [][2]string{{"sec", "u"}, {"bank", "u"}, {"theirs", "other"}} {
		testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name) VALUES ($1, $2, $1)`, v[0], v[1])
	}
}

// trade 是直接寫進資料庫的一筆交易，沒填的股票是 tw。股數是負數代表賣出。
type trade struct {
	id, stock, date       string
	shares, price         float64
	account, note, linked string
	created               any
}

func addTrades(t testing.TB, s *store.Store, list ...trade) {
	t.Helper()
	for _, v := range list {
		if v.stock == "" {
			v.stock = "tw"
		}
		testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, account_id, note, linked_dividend_id, created_at)
			SELECT $1, user_id, id, $3, CASE WHEN $4::numeric > 0 THEN 'buy' ELSE 'sell' END, abs($4::numeric), $5, $6, $7, $8, $9 FROM stocks WHERE id = $2`,
			v.id, v.stock, v.date, v.shares, v.price, v.account, v.note, v.linked, v.created)
	}
}

// buys 列出一筆股利連結的合成買進，依先進先出的順序。
func buys(t testing.TB, s *store.Store, dividend string) string {
	t.Helper()
	return testdb.One[string](t, s, `SELECT COALESCE(string_agg(concat_ws(' ', date, trim_scale(shares) || '@' || trim_scale(price),
		CASE WHEN account_id IS NULL THEN '空' WHEN account_id = '' THEN '''''' ELSE account_id END, note), ' / ' ORDER BY date, created_at, id), '')
		FROM stock_transactions WHERE linked_dividend_id = $1`, dividend)
}

// rows 是股利與股票交易的筆數。
func rows(t testing.TB, s *store.Store) string {
	t.Helper()
	return testdb.One[string](t, s, `SELECT (SELECT count(*) FROM stock_dividends) || ' ' || (SELECT count(*) FROM stock_transactions)`)
}
