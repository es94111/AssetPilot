package stocks

import (
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// people 是登入檢查的替身：Cookie 的值就是資料擁有者，沒有 Cookie 是未登入。
type people struct{ access.Ledgers }

func (people) Authenticate(r *http.Request) (auth.Identity, error) {
	id := httpapi.CookieValue(r.Header, "authToken")
	if id == "" {
		return auth.Identity{}, httpapi.Reject(http.StatusUnauthorized, "請先登入")
	}
	return auth.Identity{OwnerID: id, ActorID: id}, nil
}
func (people) CheckAdmin(*http.Request, auth.Identity, bool) error { return nil }
func (people) IsDataPath(string) bool                              { return false }

func site(s *store.Store, now func() time.Time) http.Handler {
	d := &core.Deps{Store: s, Log: slog.New(slog.DiscardHandler), Now: now, Access: &access.Guard{Auth: people{}, Ledgers: people{}}}
	rt := httpapi.NewRouter("stocks", http.NotFoundHandler())
	rt.Log = d.Log
	RegisterTrades(rt, d)
	return rt
}

func request(t testing.TB, user, method, target, body string) *http.Request {
	r := httptest.NewRequestWithContext(t.Context(), method, target, strings.NewReader(body))
	if user != "" {
		r.Header.Set("Cookie", "authToken="+user)
	}
	return r
}

func send(t testing.TB, h http.Handler, method, target, body string) *httptest.ResponseRecorder {
	w := httptest.NewRecorder()
	h.ServeHTTP(w, request(t, "u", method, target, body))
	return w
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
