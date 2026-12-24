package quotes

import (
	"encoding/json/jsontext"
	"encoding/json/v2"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/golden"
)

// same 比對 JSON 內容，不比欄位順序。
func same(t *testing.T, i int, got any, want jsontext.Value) {
	t.Helper()
	b, err := json.Marshal(got, json.Deterministic(true))
	if err != nil {
		t.Errorf("第 %d 組：%v", i, err)
		return
	}
	if err := want.Canonicalize(); err != nil {
		t.Fatal(err)
	}
	value := jsontext.Value(b)
	if err := value.Canonicalize(); err != nil {
		t.Fatal(err)
	}
	if string(value) != string(want) {
		t.Errorf("第 %d 組得到 %s\n應為 %s", i, value, want)
	}
}

func quoteJSON(q *Quote) any {
	if q == nil {
		return nil
	}
	return q.JSON()
}

func TestRealtimeMatchesNode(t *testing.T) {
	for i, c := range golden.Load[struct {
		Symbol   string
		Now      int64
		Payloads []any
		Out      jsontext.Value
	}](t, "quotes-realtime") {
		var got *Quote
		for _, payload := range c.Payloads {
			if got = parseRealtime(payload, c.Symbol, c.Now); got != nil {
				break
			}
		}
		same(t, i, quoteJSON(got), c.Out)
	}
}

func TestDailyMatchesNode(t *testing.T) {
	for i, c := range golden.Load[struct {
		Market, Symbol, YMD string
		Payload             any
		Out                 jsontext.Value
	}](t, "quotes-daily") {
		got, err := parseTPExDay(c.Payload, c.Symbol)
		if c.Market == "twse" {
			got, err = parseTWSEDay(c.Payload, c.Symbol, c.YMD, nil)
		}
		if err != nil && got != nil {
			t.Fatal("出錯時不能有報價")
		}
		same(t, i, quoteJSON(got), c.Out)
	}
}

func TestInferStockType(t *testing.T) {
	for _, c := range golden.Load[struct{ Symbol, Type string }](t, "quotes-type") {
		if got := InferStockType(c.Symbol); got != c.Type {
			t.Errorf("%q 得到 %s，應為 %s", c.Symbol, got, c.Type)
		}
	}
}

func TestHistoryMatchesNode(t *testing.T) {
	for i, c := range golden.Load[struct {
		Market  string
		Payload any
		Out     jsontext.Value
	}](t, "quotes-history") {
		got := parseTPExHistory(c.Payload)
		if c.Market == "twse" {
			got = parseTWSEHistory(c.Payload)
		}
		same(t, i, got, c.Out)
	}
}

func TestYahooMatchesNode(t *testing.T) {
	for i, c := range golden.Load[struct {
		Symbol                   string
		Payload                  any
		Quote, Series, Dividends jsontext.Value
		Close                    float64
	}](t, "quotes-yahoo-chart") {
		q := parseUSQuote(c.Payload, c.Symbol)
		same(t, i, map[string]any{
			"found": q.Price > 0, "symbol": q.Symbol, "name": q.Name, "closingPrice": q.Price,
			"priceSource": q.Source, "priceType": q.Type, "dataDate": q.Date, "dataTime": q.Time,
		}, c.Quote)
		if got := lastClose(c.Payload); got != c.Close {
			t.Errorf("第 %d 組收盤價 %v，應為 %v", i, got, c.Close)
		}
		same(t, i, parseCloses(c.Payload), c.Series)
		same(t, i, parseDividends(c.Payload), c.Dividends)
	}
	for i, c := range golden.Load[struct {
		Symbol  string
		Payload any
		Out     jsontext.Value
	}](t, "quotes-yahoo-search") {
		var got any
		if info := parseUSInfo(c.Payload, c.Symbol); info != nil {
			got = map[string]any{"symbol": info.Symbol, "name": info.Name, "stockType": info.StockType}
		}
		same(t, i, got, c.Out)
	}
}

// 這裡的 yahooSymbol 和 stocks.YahooSymbol 必須一致，所以核對同一份標準答案。
func TestYahooSymbol(t *testing.T) {
	for _, c := range golden.Load[struct{ Symbol, Yahoo string }](t, "stock-market") {
		if got := yahooSymbol(c.Symbol); got != c.Yahoo {
			t.Errorf("%q 得到 %q，應為 %q", c.Symbol, got, c.Yahoo)
		}
	}
}
