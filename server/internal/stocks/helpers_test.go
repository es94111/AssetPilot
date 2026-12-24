package stocks

import (
	"net/http/httptest"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func send(t testing.TB, h *testapi.API, method, target, body string) *httptest.ResponseRecorder {
	t.Helper()
	return h.Do("u", method, target, body)
}

func addStock(t testing.TB, s *store.Store, owner, id, market, kind string) {
	t.Helper()
	testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, market, stock_type) VALUES ($1, $2, $1, '名稱' || $1, $3, $4)`, id, owner, market, kind)
}

func addAccount(t testing.TB, s *store.Store, owner, id, category, kind string) {
	t.Helper()
	testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name, category, account_type) VALUES ($1, $2, $1, $3, $4)`, id, owner, category, kind)
}

// row 是測試直接寫進資料庫的一筆交易，沒填的欄位是一般買進。
type row struct {
	id, stock, date, kind string
	shares, price         float64
	account, note, linked string
	dayTrade              int
	created               any
}

func addTrades(t testing.TB, s *store.Store, owner string, rows ...row) {
	t.Helper()
	for _, r := range rows {
		testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, account_id, note, linked_dividend_id, day_trade, created_at)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12)`,
			r.id, owner, r.stock, r.date, r.kind, r.shares, r.price, r.account, r.note, r.linked, r.dayTrade, r.created)
	}
}
