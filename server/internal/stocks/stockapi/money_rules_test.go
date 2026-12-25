package stockapi

import (
	"math/rand/v2"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// bothSites 在兩個內容相同的資料庫送出同一批請求，回應與 query 的結果都要相同，再回傳 query 的結果。
func bothSites(t *testing.T, seed func(s *store.Store), requests []nodeRequest, query string) string {
	t.Helper()
	goDB, nodeDB := testdb.New(t), testdb.New(t)
	for _, s := range []*store.Store{goDB, nodeDB} {
		fixture(t, s)
		testdb.Exec(t, s, "UPDATE stocks SET current_price = 100")
		seed(s)
	}
	node := runNode(t, nodeDB, testapi.Start, scattered, requests)
	h := newSite(t, goDB, offline)
	for i, q := range requests {
		if w := h.Do("u", q.Method, q.Path, q.Body); w.Code != node[i].Status || q.Method != "GET" && w.Body.String() != node[i].Text {
			t.Errorf("%s %s 兩邊不同\nGo   %d %s\nNode %d %s", q.Method, q.Path, w.Code, w.Body, node[i].Status, node[i].Text)
		}
	}
	got, want := testdb.One[string](t, goDB, query), testdb.One[string](t, nodeDB, query)
	if got != want {
		t.Errorf("資料不同\nGo   %s\nNode %s", got, want)
	}
	return got
}

// 把股票類型改錯再改回來，當沖賣出的稅維持減半，一般賣出仍是全額。
func TestRetaxKeepsDayTrade(t *testing.T) {
	t.Parallel()
	seed := func(s *store.Store) {
		testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, fee, tax, day_trade, tax_auto_calculated, created_at) VALUES
			('buy', 'u', '2330', '2026-12-21', 'buy', 2000, 500, 0, 0, 0, 1, 1), ('day', 'u', '2330', '2026-12-21', 'sell', 1000, 500, 0, 750, 1, 1, 2),
			('normal', 'u', '2330', '2026-12-22', 'sell', 1000, 500, 0, 1500, 0, 1, 3)`)
	}
	const taxes = `SELECT string_agg(id || ' ' || trim_scale(tax), ', ' ORDER BY id) FROM stock_transactions WHERE type = 'sell'`
	etf := nodeRequest{"PUT", "/api/stocks/2330", `{"stockType":"etf"}`}
	if got := bothSites(t, seed, []nodeRequest{etf}, taxes); got != "day 500, normal 500" {
		t.Errorf("改成 ETF 後兩筆都是 0.1%%，得到 %s", got)
	}
	if got := bothSites(t, seed, []nodeRequest{etf, {"PUT", "/api/stocks/2330", `{"stockType":"stock"}`}}, taxes); got != "day 750, normal 1500" {
		t.Errorf("改回股票後當沖應是 750 元、一般是 1500 元，得到 %s", got)
	}
}

// 成交金額先用浮點數相乘時，剛好在整數邊界會少 1 元。重算稅要和新增交易時算的完全相同。
func TestRetaxUsesDecimalAmount(t *testing.T) {
	t.Parallel()
	r := rand.New(rand.NewPCG(46, 2))
	settings := stocks.DefaultSettings()
	var trades [][2]float64
	for len(trades) < 20 {
		shares, price := float64(1000*(1+r.IntN(50))), float64(1+r.IntN(200000))/100
		want, err := stocks.CalcTaxForTrade(shares, price, "stock", settings, "TW", false, "", "")
		if err != nil {
			t.Fatal(err)
		}
		if stocks.CalcTax(float64(shares*price), "stock", settings, "TW", false, "", "") != want {
			trades = append(trades, [2]float64{shares, price})
		}
	}
	seed := func(s *store.Store) {
		testdb.Exec(t, s, `UPDATE stocks SET stock_type = 'etf' WHERE id = '2330'`)
		for i, trade := range trades {
			testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, tax, tax_auto_calculated, created_at)
				VALUES ($1, 'u', '2330', '2026-12-21', 'sell', $2, $3, 0, 1, 1)`, stockID(i), trade[0], trade[1])
		}
	}
	// 前面是和資料庫精確計算不同的筆數。
	got := bothSites(t, seed, []nodeRequest{{"PUT", "/api/stocks/2330", `{"stockType":"stock"}`}},
		`SELECT count(*) FILTER (WHERE tax <> GREATEST(1, floor(shares * price * 0.003))) || ' 筆錯誤：' || string_agg(id || ' ' || trim_scale(tax), ', ' ORDER BY id) FROM stock_transactions`)
	if !strings.HasPrefix(got, "0 筆錯誤") {
		t.Error(got)
	}
}

// 清理時保留有啟用中定期定額的股票，即使還沒開始買。已停用計畫的股票照樣刪除。
func TestCleanupKeepsActivePlans(t *testing.T) {
	t.Parallel()
	seed := func(s *store.Store) {
		testdb.Exec(t, s, `UPDATE stock_recurring SET start_date = '2027-01-05'`)
		addStock(t, s, "u", "0050", "TW", 100)
		addPlan(t, s, "u", "stopped", "0050", "daily", "2027-01-05", 3000, "")
		testdb.Exec(t, s, `UPDATE stock_recurring SET is_active = 0 WHERE id = 'stopped'`)
		addStock(t, s, "u", "2317", "TW", 100)
	}
	got := bothSites(t, seed, []nodeRequest{{"POST", "/api/stocks/cleanup", ""}},
		`SELECT (SELECT string_agg(id, ' ') FROM stocks) || ' / ' || (SELECT string_agg(id, ' ') FROM stock_recurring)`)
	if got != "2330 / p" {
		t.Errorf("應只留下 2330 與它的計畫，得到 %s", got)
	}
}

// 持股頁的預估賣出費稅用十進位計算，剛好在整數邊界時不會少 1 元，和新增交易時算的相同。
func TestEstimatesUseDecimals(t *testing.T) {
	r := rand.New(rand.NewPCG(46, 4))
	settings := stocks.DefaultSettings()
	wrong := 0
	for range 200000 {
		shares, price := float64(1000*(1+r.IntN(50))), float64(1+r.IntN(200000))/100
		want, err := stocks.CalcTaxForTrade(shares, price, "stock", settings, "TW", false, "", "")
		if err != nil {
			t.Fatal(err)
		}
		if stocks.CalcTax(float64(shares*price), "stock", settings, "TW", false, "", "") == want {
			continue // 只挑浮點數會算錯的
		}
		wrong++
		s := object{values: map[string]any{"current_price": store.JSNumber(price), "stock_type": "stock", "symbol": "2330"}}
		if _, err := evaluate(&s, "TW", 1, "2026-12-23", settings, []dbq.StockAPITradesRow{{Type: "buy", Shares: shares, Price: 1}}, nil, dayQuote{}); err != nil {
			t.Fatal(err)
		}
		if got := number(s.values["estSellTax"]); got != want {
			t.Errorf("%v 股 @%v 的預估稅是 %v，應為 %v", shares, price, got, want)
		}
	}
	if wrong < 50 {
		t.Errorf("只有 %d 組落在邊界，測試資料不足", wrong)
	}
}
