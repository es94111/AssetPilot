package stockperf

import (
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dashboard"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/reports"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/stocks/stockapi"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 只有股利紀錄、沒有買進的配股，每一頁的股數、市值與成本都要相同。答案用手算。
//
// 買 1,000 股 @100，配 100 股，再買 1,000 股 @200，賣出 1,100 股 @150。
// 先賣掉的是第一批與配股：成本 100,000，獲利 65,000。剩下 1,000 股，成本 200,000，現價 50，市值 50,000。
func TestSharesWithoutBuyOnEveryPage(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, market, currency, current_price) VALUES ('s', 'u', '9001', '公司', 'TW', 'TWD', 50)`)
	testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, fee, tax, created_at) VALUES
		('a', 'u', 's', '2025-01-02', 'buy', 1000, 100, 0, 0, 1), ('b', 'u', 's', '2025-12-01', 'buy', 1000, 200, 0, 0, 2), ('c', 'u', 's', '2026-01-05', 'sell', 1100, 150, 0, 0, 3)`)
	testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares) VALUES ('d', 'u', 's', '2025-08-01', 0, 100)`)
	h := testapi.New(t, s, stocks.RegisterTrades, stockapi.Register, dashboard.Register, reports.Register, Register, func(_ *httpapi.Router, d *core.Deps) {
		d.Now = func() time.Time { return time.Date(2026, 1, 20, 4, 0, 0, 0, time.UTC) }
		d.HTTP = &http.Client{Transport: closed{}}
	})
	for _, c := range []struct {
		path string
		want []string
	}{
		{"/api/stocks", []string{`"totalShares":1000,`, `"totalCost":200000,`, `"marketValue":50000,`, `"realizedPL":65000,`}},
		{"/api/stock-realized-pl", []string{`"totalCost":100000,`, `"realizedPL":65000,`}},
		{"/api/dashboard", []string{`"stockMarketValue":50000,`}},
		{"/api/reports?include=infoBoard", []string{`[50000,0,0,0,0,0,0,0,0,0,0,0]`}},
		{route + "?from=2026-01-01&to=2026-01-10", []string{`"realizedPl":"65000.00"`}},
	} {
		w := h.Do("u", "GET", c.path, "")
		for _, want := range c.want {
			if w.Code != 200 || !strings.Contains(w.Body.String(), want) {
				t.Errorf("%s 得到 %d %s，應有 %s", c.path, w.Code, w.Body, want)
			}
		}
	}
	p, err := dashboard.LoadPortfolio(t.Context(), s.Pool, "u")
	if err != nil || len(p.Holdings) != 1 || p.Holdings[0].Shares != 1000 || p.Holdings[0].AvgCost != 200 || p.Holdings[0].UnrealizedPL != -150000 {
		t.Errorf("儀表板的持股得到 %+v %v", p.Holdings, err)
	}
}

// closed 是連不上的網路，測試不查外部股價。
type closed struct{}

func (closed) RoundTrip(*http.Request) (*http.Response, error) { return nil, http.ErrServerClosed }
