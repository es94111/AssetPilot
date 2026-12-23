package stocks

import (
	"encoding/json"
	"fmt"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/golden"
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

// 債券 ETF（代號結尾是 B）在停徵期間賣出不課證交稅，其他 ETF 仍是 0.1%。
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
