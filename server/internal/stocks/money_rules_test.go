package stocks

import (
	"encoding/json"
	"fmt"
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const tradesAPI = "/api/stock-transactions"

// sendBoth 在兩個內容相同的資料庫依序送出同一批請求，確認 Go 與 Node 的回應相同，再回傳 Go 的回應與資料庫。
func sendBoth(t *testing.T, seed func(s *store.Store), requests ...nodeRequest) (bodies []string, goDB *store.Store) {
	t.Helper()
	goDB, nodeDB := testdb.New(t), testdb.New(t)
	for _, s := range []*store.Store{goDB, nodeDB} {
		testdb.User(t, s, "u")
		addAccount(t, s, "u", "sec1", "securities", "證券帳戶")
		addStock(t, s, "u", "2330", "TW", "stock")
		addStock(t, s, "u", "AAPL", "US", "stock")
		seed(s)
	}
	_, node := runNode(t, nodeDB, []nodeCall{}, requests)
	h := testapi.New(t, goDB, RegisterTrades)
	var created []string // {{n}} 的替換內容
	for i, q := range requests {
		w := send(t, h, q.Method, strings.NewReplacer(created...).Replace(q.Path), q.Body)
		var body any
		if err := json.Unmarshal(w.Body.Bytes(), &body); err != nil {
			t.Fatal(err)
		}
		if q.Method == "POST" && w.Code == 201 {
			created = append(created, fmt.Sprintf("{{%d}}", i), body.(map[string]any)["id"].(string))
			body, node[i].Body = nil, nil // 新的識別碼不同
		}
		got, _ := json.Marshal(body)
		want, _ := json.Marshal(node[i].Body)
		if w.Code != node[i].Status || string(got) != string(want) {
			t.Errorf("%s %s 兩邊不同\nGo   %d %s\nNode %d %s", q.Method, q.Path, w.Code, got, node[i].Status, want)
		}
		bodies = append(bodies, fmt.Sprintf("%d %s", w.Code, strings.TrimSpace(w.Body.String())))
	}
	return bodies, goDB
}

func TestSaleTaxMatchesNode(t *testing.T) {
	for i, c := range golden.Load[struct {
		Type, Symbol, Date, Market string
		DayTrade                   bool
		Settings                   Settings
		Trade                      [2]any
		Out                        float64
	}](t, "stock-sale-tax") {
		got, err := CalcTaxForTrade(c.Trade[0], c.Trade[1], c.Type, c.Settings, c.Market, c.DayTrade, c.Date, c.Symbol)
		if err != nil || got != c.Out {
			t.Errorf("第 %d 筆 %+v 得到 %v %v", i, c, got, err)
		}
	}
}

// 每一種代號在期限前後賣出 100 萬元的稅。答案依證券交易稅條例第 2 條之 1 與 2026-12-22 三讀的內容手寫，不是由程式算出。
// Node 的同一批代號與日期在共用案例 stock-sale-tax。
func TestBondETFScope(t *testing.T) {
	for _, c := range []struct {
		symbol, date string
		want         float64
	}{
		{"00679B", "2016-12-30", 1000}, {"00679B", "2017-01-03", 0}, {"00679B", "2026-12-31", 0}, {"00679B", "2027-01-04", 0},
		{"00679B", "2036-12-31", 0}, {"00679B", "2037-01-02", 1000},
		{"00687C", "2026-12-22", 0}, {"00687C", "2027-01-04", 0}, {"00687C", "2037-01-02", 1000},
		{"00980D", "2026-12-31", 1000}, {"00980D", "2027-01-01", 0}, {"00980D", "2036-12-31", 0}, {"00980D", "2037-01-02", 1000},
		{"00680L", "2026-12-22", 1000}, {"00681R", "2027-01-04", 1000}, {"0050", "2027-01-04", 1000}, {"00981A", "2027-01-04", 1000},
		{"00980T", "2027-01-04", 1000}, {"00625K", "2027-01-04", 1000},
	} {
		if got, err := CalcTaxForTrade(10000.0, 100.0, "etf", DefaultSettings(), TW, false, c.date, c.symbol); err != nil || got != c.want {
			t.Errorf("%s 在 %s 賣出 100 萬元的稅是 %v（%v），應為 %v", c.symbol, c.date, got, err, c.want)
		}
	}
	if got := CalcTax(1e6, "stock", DefaultSettings(), TW, false, "2027-01-04", "2881C"); got != 3000 {
		t.Errorf("特別股 2881C 不是 ETF，稅應是 3000，得到 %v", got)
	}
}

// 債券 ETF 在停徵期間賣出，新增與修改交易都不會自動算證交稅，其他 ETF 仍是 0.1%。
func TestBondETFSaleHasNoTax(t *testing.T) {
	t.Parallel()
	seed := func(s *store.Store) {
		for _, symbol := range []string{"00679B", "0050"} {
			addStock(t, s, "u", symbol, "TW", "etf")
			addTrades(t, s, "u", row{id: "buy" + symbol, stock: symbol, date: "2026-01-02", kind: "buy", shares: 20000, price: 28, created: 1})
		}
	}
	sell := func(symbol string) nodeRequest {
		return nodeRequest{"POST", tradesAPI, `{"stockId":"` + symbol + `","type":"sell","date":"2026-01-05","shares":10000,"price":30}`}
	}
	_, s := sendBoth(t, seed, sell("00679B"), sell("0050"),
		nodeRequest{"PUT", tradesAPI + "/{{0}}", `{"type":"sell","date":"2026-01-06","shares":10000,"price":30}`})
	for symbol, want := range map[string]float64{"00679B": 0, "0050": 300} {
		if tax := testdb.One[float64](t, s, "SELECT tax::float8 FROM stock_transactions WHERE type = 'sell' AND stock_id = $1", symbol); tax != want {
			t.Errorf("賣出 300,000 元的 %s 自動算了 %v 元證交稅，應為 %v 元", symbol, tax, want)
		}
	}
}

func TestFIFOWithinDayMatchesNode(t *testing.T) {
	type entry struct{ SellRevenue, TotalCost, RealizedPL, CostPerShare, ReturnRate string }
	for i, c := range golden.Load[struct {
		Txs []struct {
			Date, Type              string
			Shares, Price, Fee, Tax float64
		}
		Order                              []int
		TotalShares, TotalCost, RealizedPL string
		Sells                              []struct {
			TradeIndex int
			entry
		}
	}](t, "fifo-days") {
		var trades []Trade
		for _, x := range c.Txs {
			trades = append(trades, Trade{Date: x.Date, Sell: x.Type == "sell", Shares: decimal(x.Shares), Price: decimal(x.Price), Fee: decimal(x.Fee), Tax: decimal(x.Tax)})
		}
		order, err := SettleOrder(trades)
		if err != nil || !slices.Equal(order, c.Order) {
			t.Fatalf("第 %d 筆的先後是 %v（%v），應為 %v", i, order, err, c.Order)
		}
		got, err := CalcFIFO(trades)
		if err != nil || len(got.Sells) != len(c.Sells) {
			t.Fatal(i, err, len(got.Sells), len(c.Sells))
		}
		if money.Text(got.TotalShares) != c.TotalShares || money.Text(got.TotalCost) != c.TotalCost || money.Text(got.RealizedPL) != c.RealizedPL {
			t.Fatalf("第 %d 筆得到 %s %s %s，應為 %s %s %s", i, money.Text(got.TotalShares), money.Text(got.TotalCost), money.Text(got.RealizedPL), c.TotalShares, c.TotalCost, c.RealizedPL)
		}
		for n, s := range got.Sells {
			want := c.Sells[n]
			if e := (entry{money.Text(s.SellRevenue), money.Text(s.TotalCost), money.Text(s.RealizedPL), money.Text(s.CostPerShare), money.Text(s.ReturnRate)}); e != want.entry || s.TradeIndex != want.TradeIndex {
				t.Fatalf("第 %d 筆第 %d 次賣出是 %+v，應為 %+v", i, n, e, want)
			}
		}
	}
}

// 刪掉舊買進後，同一天的賣出排在買進之前，仍然要用同一天買進的成本。
func TestSameDaySaleUsesSameDayBuy(t *testing.T) {
	t.Parallel()
	seed := func(s *store.Store) {
		addTrades(t, s, "u",
			row{id: "old", stock: "2330", date: "2026-01-02", kind: "buy", shares: 1000, price: 480, created: 1},
			row{id: "sell", stock: "2330", date: "2026-01-05", kind: "sell", shares: 1000, price: 510, created: 2},
			row{id: "buy", stock: "2330", date: "2026-01-05", kind: "buy", shares: 1000, price: 500, created: 3})
	}
	got, _ := sendBoth(t, seed,
		nodeRequest{"DELETE", tradesAPI + "/old", ""}, nodeRequest{"GET", "/api/stock-realized-pl", ""}, nodeRequest{"GET", "/api/stock-realized", ""})
	if !strings.HasPrefix(got[0], "200") || !strings.Contains(got[1], `"totalRealizedPL":10000,`) || !strings.Contains(got[2], `"realizedPL":10000,`) {
		t.Errorf("同一天 500 買、510 賣 1000 股應賺 10000，得到 %s", strings.Join(got, "\n"))
	}
}

// 把買進改到賣出之後，中途的持股會是負數，要和刪除買進一樣拒絕。文字除了開頭的動作以外相同。
func TestMovingBuyAfterSaleIsRejected(t *testing.T) {
	t.Parallel()
	seed := func(s *store.Store) {
		addTrades(t, s, "u",
			row{id: "buy", stock: "2330", date: "2026-01-02", kind: "buy", shares: 1000, price: 500, created: 1},
			row{id: "sell", stock: "2330", date: "2026-01-05", kind: "sell", shares: 1000, price: 510, created: 2},
			row{id: "third", stock: "AAPL", date: "2026-01-02", kind: "buy", shares: 0.3, price: 200, created: 3},
			row{id: "s1", stock: "AAPL", date: "2026-02-02", kind: "sell", shares: 0.1, price: 200, created: 4},
			row{id: "s2", stock: "AAPL", date: "2026-02-03", kind: "sell", shares: 0.2, price: 200, created: 5})
	}
	put := func(id, date, kind string, shares float64) nodeRequest {
		return nodeRequest{"PUT", tradesAPI + "/" + id, fmt.Sprintf(`{"date":"%s","type":"%s","shares":%v,"price":500,"fee":0}`, date, kind, shares)}
	}
	cases := []struct {
		request nodeRequest
		want    string
	}{
		{nodeRequest{"DELETE", tradesAPI + "/buy", ""}, `400 {"error":"刪除會造成 2026-01-05 持有量為負"}`},
		{put("buy", "2026-01-06", "buy", 1000), `400 {"error":"修改會造成 2026-01-05 持有量為負"}`},
		{put("buy", "2026-01-06", "buy", 5000), `400 {"error":"修改會造成 2026-01-05 持有量為負"}`},
		{put("buy", "2026-01-02", "buy", 999), `400 {"error":"修改會造成 2026-01-05 持有量為負"}`},
		{put("buy", "2026-01-02", "sell", 1000), `400 {"error":"修改會造成 2026-01-02 持有量為負"}`},
		{put("sell", "2026-01-01", "sell", 1000), `400 {"error":"修改會造成 2026-01-01 持有量為負"}`},
		{put("buy", "2026-01-05", "buy", 1000), `200 {"ok":true}`}, // 同一天的買賣可以相抵
		{put("buy", "2026-01-03", "buy", 1000), `200 {"ok":true}`},
		{put("third", "2026-02-02", "buy", 0.3), `200 {"ok":true}`}, // 0.3 - 0.1 - 0.2 剛好是 0
	}
	var requests []nodeRequest
	for _, c := range cases {
		requests = append(requests, c.request)
	}
	got, _ := sendBoth(t, seed, requests...)
	for i, c := range cases {
		if got[i] != c.want {
			t.Errorf("第 %d 個請求 %s\n得到 %s\n應為 %s", i, c.request.Body, got[i], c.want)
		}
	}
}

// 使用者自己寫的備註和系統的開頭文字相同時，交易照樣可以修改、刪除、當沖。真正由股利產生的買進仍然不行。
func TestOwnNoteDoesNotLockTrade(t *testing.T) {
	t.Parallel()
	seed := func(s *store.Store) {
		addTrades(t, s, "u",
			row{id: "own", stock: "2330", date: "2026-01-02", kind: "buy", shares: 1000, price: 500, note: "[DRIP] 股利再投資的錢買的", account: "sec1", created: 1},
			row{id: "legacy", stock: "2330", date: "2026-01-02", kind: "buy", shares: 10, price: 0, note: "舊版配股", created: 2},
			row{id: "linked", stock: "2330", date: "2026-01-02", kind: "buy", shares: 5, price: 480, note: "改過的備註", linked: "d1", account: "sec1", created: 3})
		testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares) VALUES
			('d1', 'u', '2330', '2026-01-02', 5000, 0), ('d2', 'u', '2330', '2026-01-02', 0, 10)`)
	}
	const buy = `{"stockId":"2330","type":"buy","date":"2026-01-05","shares":1000,"price":500,"note":"股票股利配發前先買","accountId":"sec1"}`
	const edit = `"date":"2026-01-02","type":"buy","shares":1000,"price":500}`
	got, _ := sendBoth(t, seed,
		nodeRequest{"POST", tradesAPI, buy},
		nodeRequest{"POST", tradesAPI, `{"stockId":"2330","type":"sell","date":"2026-01-05","shares":1000,"price":510,"accountId":"sec1","dayTrade":true}`},
		nodeRequest{"DELETE", tradesAPI + "/{{1}}", ""},
		nodeRequest{"PUT", tradesAPI + "/{{0}}", `{"note":"股票股利配發前先買",` + edit},
		nodeRequest{"DELETE", tradesAPI + "/{{0}}", ""},
		nodeRequest{"PUT", tradesAPI + "/own", `{"note":"改備註",` + edit},
		nodeRequest{"DELETE", tradesAPI + "/own", ""},
		nodeRequest{"DELETE", tradesAPI + "/legacy", ""},
		nodeRequest{"DELETE", tradesAPI + "/linked", ""},
		nodeRequest{"PUT", tradesAPI + "/linked", "{" + edit})
	for i, want := range []string{"201", "201", "200", "200", "200", "200", "200", "400", "400", "400"} {
		if !strings.HasPrefix(got[i], want) {
			t.Errorf("第 %d 個請求得到 %s，應為 %s", i, got[i], want)
		}
	}
}

// 美股金額剛好在半分時，先乘 100 再取整的浮點數寫法會少 1 分。
func TestHalfCentRoundsUp(t *testing.T) {
	t.Parallel()
	if got := roundMoney(decimal(541.795), "USD"); got != 541.8 {
		t.Errorf("541.795 美元取到分應是 541.80，得到 %v", got)
	}
	for i, c := range golden.Load[struct {
		Value, Out float64
		Currency   string
	}](t, "stock-rounding") {
		if got := roundMoney(decimal(c.Value), c.Currency); got != c.Out {
			t.Errorf("第 %d 筆 %v %s 得到 %v，應為 %v", i, c.Value, c.Currency, got, c.Out)
		}
	}
	seed := func(s *store.Store) {
		addTrades(t, s, "u",
			row{id: "buy", stock: "AAPL", date: "2026-01-02", kind: "buy", shares: 0.5, price: 100, created: 1},
			row{id: "sell", stock: "AAPL", date: "2026-01-05", kind: "sell", shares: 0.5, price: 1083.59, created: 2})
	}
	got, _ := sendBoth(t, seed, nodeRequest{"GET", "/api/stock-realized-pl", ""}, nodeRequest{"GET", "/api/stock-realized", ""})
	for _, body := range got {
		if !strings.Contains(body, `"sellRevenue":541.8,`) || !strings.Contains(body, `"realizedPL":491.8,`) {
			t.Errorf("賣出 541.795 美元應顯示 541.8，得到 %s", body)
		}
	}
}

// 0.3 股可以分三次各賣 0.1 股，補登較早的一筆不能被浮點數誤差擋下。真的賣超仍要拒絕。
func TestFractionalSalesUseDecimals(t *testing.T) {
	t.Parallel()
	seed := func(s *store.Store) {
		addTrades(t, s, "u",
			row{id: "buy", stock: "AAPL", date: "2026-01-02", kind: "buy", shares: 0.3, price: 200, created: 1},
			row{id: "s1", stock: "AAPL", date: "2026-02-02", kind: "sell", shares: 0.1, price: 210, created: 2},
			row{id: "s2", stock: "AAPL", date: "2026-03-02", kind: "sell", shares: 0.1, price: 210, created: 3})
	}
	sell := func(shares string) nodeRequest {
		return nodeRequest{"POST", tradesAPI, `{"stockId":"AAPL","type":"sell","date":"2026-01-05","shares":` + shares + `,"price":205}`}
	}
	got, _ := sendBoth(t, seed, sell("0.11"), sell("0.1"), sell("0.1"))
	for i, want := range []string{`400 {"error":"此交易會造成 2026-03-02 持有量為負 (預期 -0.01 股)"}`, "201", "400"} {
		if !strings.HasPrefix(got[i], want) {
			t.Errorf("第 %d 個請求得到 %s，應為 %s", i, got[i], want)
		}
	}
}

// wantAll 依序送出請求，核對兩邊的回應都以 want 開頭。
func wantAll(t *testing.T, seed func(s *store.Store), cases []struct {
	request nodeRequest
	want    string
}) *store.Store {
	t.Helper()
	requests := make([]nodeRequest, len(cases))
	for i, c := range cases {
		requests[i] = c.request
	}
	got, s := sendBoth(t, seed, requests...)
	for i, c := range cases {
		if !strings.HasPrefix(got[i], c.want) {
			t.Errorf("第 %d 個請求 %s %s\n得到 %s\n應為 %s", i, c.request.Path, c.request.Body, got[i], c.want)
		}
	}
	return s
}

// 舊帳有幾天的持股是負的：讓它更糟的要拒絕，沒有更糟的都要放行，才能一筆一筆修好。
func TestOldNegativeHoldingsCanBeRepaired(t *testing.T) {
	t.Parallel()
	seed := func(s *store.Store) {
		addTrades(t, s, "u",
			row{id: "bad", stock: "2330", date: "2024-03-01", kind: "sell", shares: 50, price: 500, created: 1},  // -50
			row{id: "mid", stock: "2330", date: "2024-04-01", kind: "buy", shares: 45, price: 500, created: 2},   // -5
			row{id: "bad2", stock: "2330", date: "2024-05-01", kind: "sell", shares: 30, price: 500, created: 3}, // -35
			row{id: "good", stock: "2330", date: "2026-05-04", kind: "buy", shares: 1000, price: 500, created: 4})
	}
	put := func(id, date, kind string, shares int) nodeRequest {
		return nodeRequest{"PUT", tradesAPI + "/" + id, fmt.Sprintf(`{"date":"%s","type":"%s","shares":%d,"price":500,"note":"修正中"}`, date, kind, shares)}
	}
	s := wantAll(t, seed, []struct {
		request nodeRequest
		want    string
	}{
		{put("good", "2026-05-04", "buy", 1000), `200 {"ok":true}`},                       // 只改備註
		{put("good", "2026-05-04", "buy", 900), `200 {"ok":true}`},                        // 和負的那幾天無關
		{put("good", "2026-05-05", "buy", 900), `400 {"error":"修改會造成 2026-05-04 持有量為負"}`}, // 5/4 從 865 股變成 -35 股
		{put("bad", "2024-03-01", "sell", 51), `400 {"error":"修改會造成 2024-03-01 持有量為負"}`},
		{put("bad", "2024-02-28", "sell", 50), `400 {"error":"修改會造成 2024-02-28 持有量為負"}`}, // 多了一天負的
		{put("mid", "2024-04-02", "buy", 45), `400 {"error":"修改會造成 2024-04-01 持有量為負"}`},
		{nodeRequest{"DELETE", tradesAPI + "/mid", ""}, `400 {"error":"刪除會造成 2024-04-01 持有量為負"}`},
		{put("bad", "2024-03-01", "sell", 10), `200 {"ok":true}`}, // -10、35、5
		{nodeRequest{"DELETE", tradesAPI + "/mid", ""}, `400 {"error":"刪除會造成 2024-04-01 持有量為負"}`},
		{nodeRequest{"DELETE", tradesAPI + "/bad", ""}, `200 {"ok":true}`},
		{put("bad2", "2024-05-01", "sell", 46), `400 {"error":"修改會造成 2024-05-01 持有量為負"}`}, // 修好之後恢復一般的規則
	})
	if n := testdb.One[int](t, s, "SELECT count(*) FROM stock_transactions WHERE note = '修正中'"); n != 1 {
		t.Errorf("應有 1 筆留下備註，得到 %d 筆", n)
	}
}

// 股數與日期都沒變的修改一律放行：帳戶已刪除、台股有零點幾股、當沖的買進不夠，都是舊帳可能留下的情況。
func TestUntouchedTradeCanAlwaysBeSaved(t *testing.T) {
	t.Parallel()
	seed := func(s *store.Store) {
		addTrades(t, s, "u",
			row{id: "gone", stock: "2330", date: "2026-01-02", kind: "buy", shares: 1000, price: 500, account: "deleted", created: 1},
			row{id: "part", stock: "2330", date: "2026-01-02", kind: "buy", shares: 33.5, price: 500, account: "sec1", created: 2},
			row{id: "day", stock: "2330", date: "2026-01-05", kind: "sell", shares: 100, price: 510, account: "sec1", dayTrade: 1, created: 3})
	}
	put := func(id, date, kind, rest string) nodeRequest {
		return nodeRequest{"PUT", tradesAPI + "/" + id, `{"date":"` + date + `","type":"` + kind + `","price":505,"note":"改備註","fee":7,` + rest + `}`}
	}
	wantAll(t, seed, []struct {
		request nodeRequest
		want    string
	}{
		{put("gone", "2026-01-02", "buy", `"shares":1000,"accountId":"deleted"`), "200"},
		{put("gone", "2026-01-02", "buy", `"shares":1001,"accountId":"deleted"`), `400 {"error":"帳戶不存在或無權限"}`},
		{put("part", "2026-01-02", "buy", `"shares":33.5,"accountId":"sec1"`), "200"},
		{put("part", "2026-01-02", "buy", `"shares":33.4,"accountId":"sec1"`), `400 {"error":"股數必須為整數"}`},
		{put("day", "2026-01-05", "sell", `"shares":100,"accountId":"sec1","dayTrade":true`), "200"},
		{put("day", "2026-01-05", "sell", `"shares":100`), "200"}, // 舊版 App 不送帳戶與當沖
		{put("day", "2026-01-05", "sell", `"shares":101,"accountId":"sec1","dayTrade":true`), `400 {"error":"現股當沖需有同帳戶`},
	})
}

// 新增、修改、刪除用同一個規則：之後有一天先賣後買，收盤不是負的就可以存，真的賣超仍然拒絕。
func TestAddingSaleAgreesWithEditing(t *testing.T) {
	t.Parallel()
	seed := func(s *store.Store) {
		addTrades(t, s, "u",
			row{id: "old", stock: "2330", date: "2024-03-01", kind: "sell", shares: 5, price: 500, created: 1}, // 舊帳留下的 -5
			row{id: "a", stock: "2330", date: "2026-01-02", kind: "buy", shares: 1005, price: 500, created: 2},
			row{id: "z", stock: "2330", date: "2026-01-06", kind: "sell", shares: 100, price: 505, created: 3},
			row{id: "x-sell", stock: "2330", date: "2026-02-02", kind: "sell", shares: 1000, price: 520, created: 4},
			row{id: "y-buy", stock: "2330", date: "2026-02-02", kind: "buy", shares: 1000, price: 510, created: 5})
	}
	put := func(shares int) nodeRequest {
		return nodeRequest{"PUT", tradesAPI + "/z", fmt.Sprintf(`{"date":"2026-01-06","type":"sell","shares":%d,"price":505}`, shares)}
	}
	sell := func(date string, shares int) nodeRequest {
		return nodeRequest{"POST", tradesAPI, fmt.Sprintf(`{"stockId":"2330","date":"%s","type":"sell","shares":%d,"price":505}`, date, shares)}
	}
	wantAll(t, seed, []struct {
		request nodeRequest
		want    string
	}{
		{put(600), "200"}, {put(100), "200"},
		{sell("2026-01-06", 500), "201"}, // 剩 400 股，2/2 先賣 1,000 再買 1,000
		{sell("2026-01-06", 401), `400 {"error":"賣出股數不可超過 2026-01-06 當下持有 (400 股)"}`},
		{sell("2026-01-03", 401), `400 {"error":"此交易會造成 2026-01-06 持有量為負 (預期 -1 股)"}`},
		{put(501), `400 {"error":"修改會造成 2026-01-06 持有量為負"}`},
		{sell("2024-03-02", 1), `400 {"error":"賣出股數不可超過 2024-03-02 當下持有 (-5 股)"}`},
		{sell("2026-01-06", 400), "201"},
	})
}

// 單價 0 的買進只有對得到股利紀錄時才鎖住。贈股、抽獎，以及股利紀錄已經不在的，都可以修改與刪除。
func TestGiftedSharesAreNotLocked(t *testing.T) {
	t.Parallel()
	const day = "2023-05-02"
	free := func(id string, shares float64, linked string) row {
		return row{id: id, stock: "2330", date: day, kind: "buy", shares: shares, note: "[SYNTH] 股票股利配發", linked: linked, created: 1}
	}
	seed := func(s *store.Store) {
		addTrades(t, s, "u", free("gift", 10, ""), free("gift2", 11, ""), free("orphan", 12, "deleted"),
			free("legacy", 20, ""), free("linked", 30, "d30"), free("same", 30, ""), row{id: "paid", stock: "2330", date: day, kind: "buy", shares: 1, price: 5, created: 2})
		// d20 是舊版配股，買進沒有連結。d30 已經連結 linked，同一天股數相同的 same 就不是配股。別檔與別天的不算。
		testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares) VALUES
			('d20', 'u', '2330', '2023-05-02', 0, 20), ('d30', 'u', '2330', '2023-05-02', 0, 30), ('d10', 'u', '2330', '2023-05-03', 0, 10), ('d11', 'u', 'AAPL', '2023-05-02', 0, 11)`)
	}
	put := func(id, price string, shares int) nodeRequest {
		return nodeRequest{"PUT", tradesAPI + "/" + id, fmt.Sprintf(`{"date":"%s","type":"buy","shares":%d,"price":%s,"note":"公司尾牙抽中"}`, day, shares, price)}
	}
	remove := func(id string) nodeRequest { return nodeRequest{"DELETE", tradesAPI + "/" + id, ""} }
	const locked, price = `400 {"error":"股利合成交易必須透過`, `400 {"error":"價格必須為正數"}`
	s := wantAll(t, seed, []struct {
		request nodeRequest
		want    string
	}{
		{put("gift", "0", 10), "200"}, {put("gift", `"0.0"`, 9), "200"}, {put("gift", `""`, 9), price}, {put("gift", "null", 9), price}, {put("gift", "-1", 9), price},
		{put("paid", "0", 1), price}, {put("missing", "0", 1), price},
		{nodeRequest{"PUT", tradesAPI + "/gift", `{"date":"2023-05-02","type":"sell","shares":1,"price":0}`}, price},
		{put("legacy", "0", 20), locked}, {put("linked", "0", 30), locked}, {remove("legacy"), locked}, {remove("linked"), locked},
		{nodeRequest{"POST", tradesAPI + "/batch-delete", `{"ids":["gift2","legacy"]}`}, `400 {"error":"股票股利／股利再投資`},
		{put("gift2", "50", 11), "200"}, {remove("gift"), "200"}, {remove("gift2"), "200"}, {remove("orphan"), "200"}, {remove("same"), "200"},
	})
	if left := testdb.One[string](t, s, "SELECT string_agg(id, ' ' ORDER BY id) FROM stock_transactions"); left != "legacy linked paid" {
		t.Errorf("應剩下兩筆配股與一般買進，得到 %s", left)
	}
}
