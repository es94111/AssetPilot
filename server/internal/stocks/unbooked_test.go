package stocks

import (
	"fmt"
	"reflect"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func TestUnbookedDividendsMatchNode(t *testing.T) {
	found := 0
	for i, c := range golden.Load[struct {
		Txs []struct {
			Date, Type       string
			Shares, Price    float64
			Note             *string
			LinkedDividendID *string `json:"linked_dividend_id"`
		}
		Dividends []struct {
			ID, Date string
			Shares   *float64 `json:"stock_dividend_shares"`
		}
		Out []DividendShares
	}](t, "stock-unbooked") {
		var trades []TradeShares
		for _, x := range c.Txs {
			trades = append(trades, TradeShares{x.Date, x.Type, x.Shares, x.Price, value(x.Note), value(x.LinkedDividendID)})
		}
		var dividends []DividendShares
		for _, d := range c.Dividends {
			dividends = append(dividends, DividendShares{d.ID, d.Date, value(d.Shares)})
		}
		got, err := UnbookedDividends(trades, dividends)
		if err != nil {
			t.Fatal(i, err)
		}
		if len(got)+len(c.Out) > 0 && !reflect.DeepEqual(got, c.Out) {
			t.Fatalf("第 %d 筆 %+v 得到 %v，應為 %v", i, c, got, c.Out)
		}
		found += len(got)
	}
	if found < 1000 {
		t.Errorf("只有 %d 筆沒有買進的配股，案例太少", found)
	}
}

// 只有股利紀錄、沒有買進的配股可以賣，成本是 0，而且只能賣一次。已經有買進的不會多出來。
func TestSharesWithoutBuyCanBeSold(t *testing.T) {
	t.Parallel()
	seed := func(s *store.Store) {
		addTrades(t, s, "u",
			row{id: "a", stock: "2330", date: "2025-01-02", kind: "buy", shares: 1000, price: 100, created: 1},
			row{id: "later", stock: "2330", date: "2025-12-01", kind: "buy", shares: 1000, price: 200, created: 2},
			row{id: "b", stock: "AAPL", date: "2025-01-02", kind: "buy", shares: 1000, price: 100, created: 1},
			row{id: "given", stock: "AAPL", date: "2025-08-01", kind: "buy", shares: 100, linked: "d2", note: "[SYNTH] 股票股利配發", created: 2})
		testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares) VALUES
			('d1', 'u', '2330', '2025-08-01', 0, 100), ('d2', 'u', 'AAPL', '2025-08-01', 0, 100)`)
	}
	sell := func(stock, date string, shares int) nodeRequest {
		return nodeRequest{"POST", tradesAPI, fmt.Sprintf(`{"stockId":%q,"date":%q,"type":"sell","shares":%d,"price":150,"fee":0,"tax":0}`, stock, date, shares)}
	}
	put := func(id, date string, shares int) nodeRequest {
		return nodeRequest{"PUT", tradesAPI + "/" + id, fmt.Sprintf(`{"date":%q,"type":"sell","shares":%d,"price":150,"fee":0,"tax":0}`, date, shares)}
	}
	requests := []struct {
		request nodeRequest
		want    string
	}{
		{sell("2330", "2025-07-31", 1100), `400 {"error":"賣出股數不可超過 2025-07-31 當下持有 (1000 股)"}`}, // 配股前一天
		{sell("2330", "2025-09-01", 1101), `400 {"error":"賣出股數不可超過 2025-09-01 當下持有 (1100 股)"}`},
		{sell("2330", "2025-09-01", 1100), "201"},
		{sell("2330", "2025-09-02", 1), `400 {"error":"賣出股數不可超過 2025-09-02 當下持有 (0 股)"}`},
		{put("{{2}}", "2025-09-01", 1101), `400 {"error":"修改會造成 2025-09-01 持有量為負"}`},
		{put("{{2}}", "2025-07-31", 1100), `400 {"error":"修改會造成 2025-07-31 持有量為負"}`},
		{put("{{2}}", "2025-08-01", 1100), "200"}, // 配股當天
		{nodeRequest{"DELETE", tradesAPI + "/a", ""}, `400 {"error":"刪除會造成 2025-08-01 持有量為負"}`},
		{sell("AAPL", "2025-09-01", 1101), `400 {"error":"賣出股數不可超過 2025-09-01 當下持有 (1100 股)"}`},
		{sell("AAPL", "2025-09-01", 1100), "201"},
	}
	var list []nodeRequest
	for _, c := range requests {
		list = append(list, c.request)
	}
	got, goDB := sendBoth(t, seed, list...)
	for i, c := range requests {
		if !strings.HasPrefix(got[i], c.want) {
			t.Errorf("第 %d 個請求 %v 得到 %s，應為 %s", i, c.request, got[i], c.want)
		}
	}
	// 1,000 股 × 100 元 + 配股 100 股 × 0 元。以前會拿 12 月才買進的 200 元補 100 股，成本變成 120,000。
	realized, err := LoadRealized(t.Context(), goDB.Pool, testapi.Start, "u", RealizedOptions{})
	if err != nil || len(realized.Entries) != 2 {
		t.Fatal(err, realized)
	}
	for _, e := range realized.Entries {
		if e.TotalCost != 100000 || e.RealizedPL != 65000 {
			t.Errorf("%s 的成本是 %v、獲利是 %v，應為 100000 與 65000", e.Symbol, e.TotalCost, e.RealizedPL)
		}
	}
}
