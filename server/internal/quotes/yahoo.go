package quotes

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"maps"
	"math"
	"net/url"
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/upstream"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const (
	yahooChart  = "https://query1.finance.yahoo.com/v8/finance/chart/"
	yahooSearch = "https://query1.finance.yahoo.com/v1/finance/search"
)

// USQuote 對應 UsStockQuote。Price 大於 0 才算查到，對應 found。
type USQuote struct {
	Symbol string
	Name   string
	Price  float64
	Source string // 固定是 yahoo
	Type   string // 固定是 Yahoo Finance
	Date   string // YYYY-MM-DD
	Time   string // ISO 8601
}

// USInfo 對應 fetchUsSymbolInfo 的結果。
type USInfo struct {
	Symbol    string
	Name      string
	StockType string // etf 或 stock
}

// yahooSymbol 與 stocks.YahooSymbol 相同。這裡不能匯入 stocks，兩邊用同一份標準答案核對。
func yahooSymbol(symbol string) string {
	symbol = strings.Map(func(r rune) rune {
		if textx.IsSpace(r) {
			return -1
		}
		return r
	}, textx.Upper(symbol))
	return strings.ReplaceAll(symbol, ".", "-")
}

func (s *Service) yahoo(ctx context.Context, address string) (any, error) {
	v, err := upstream.GetJSON(ctx, s.d.HTTP, 8*time.Second, address,
		map[string]string{"Accept": "application/json", "User-Agent": "AssetPilot/stock-records"})
	var status upstream.StatusError
	if errors.As(err, &status) {
		return nil, fmt.Errorf("Yahoo Finance %w", status) //nolint:staticcheck // 文字會放進回應，要和 Node 相同
	}
	return v, err
}

// USQuote 對應 fetchUsQuote，查到的報價共用一分鐘。
func (s *Service) USQuote(ctx context.Context, symbol string) (USQuote, error) {
	symbol = yahooSymbol(symbol)
	return s.usQuotes.Load(ctx, symbol, func(ctx context.Context) (USQuote, time.Time, error) {
		payload, err := s.yahoo(ctx, yahooChart+url.PathEscape(symbol)+"?range=1d&interval=1d&includePrePost=false&events=dividends")
		if err != nil {
			return USQuote{}, time.Time{}, err
		}
		q := parseUSQuote(payload, symbol)
		if q.Price > 0 {
			return q, s.d.Now().Add(usQuoteTTL), nil
		}
		return q, time.Time{}, nil
	})
}

// USInfo 對應 fetchUsSymbolInfo，找不到時回傳 nil。
func (s *Service) USInfo(ctx context.Context, symbol string) (*USInfo, error) {
	symbol = yahooSymbol(symbol)
	payload, err := s.yahoo(ctx, yahooSearch+"?q="+url.QueryEscape(symbol)+"&quotesCount=10&newsCount=0")
	if err != nil {
		return nil, err
	}
	return parseUSInfo(payload, symbol), nil
}

// ClosePoint 對應 UsClosePoint。Date 是交易所當地的 YYYY-MM-DD。
type ClosePoint struct {
	Date  string  `json:"date"`
	Close float64 `json:"close"`
}

// USCloseOnDate 對應 fetchUsStockCloseOnDate，date 是 YYYY-MM-DD，沒有收盤價時是 0。
func (s *Service) USCloseOnDate(ctx context.Context, symbol, date string) (float64, error) {
	payload, err := s.yahooRange(ctx, symbol, date, date, "")
	return lastClose(payload), err
}

// USCloseRange 對應 fetchUsStockCloseRange，依日期排序，包含頭尾兩天。
func (s *Service) USCloseRange(ctx context.Context, symbol, from, to string) ([]ClosePoint, error) {
	payload, err := s.yahooRange(ctx, symbol, from, to, "")
	return parseCloses(payload), err
}

// yahooRange 查詢一段日期的走勢。日期不正確或先後顛倒時不連線，回傳 nil。
func (s *Service) yahooRange(ctx context.Context, symbol, from, to, extra string) (any, error) {
	start, err := time.Parse(time.DateOnly, from)
	end, err2 := time.Parse(time.DateOnly, to)
	if err != nil || err2 != nil || start.After(end) {
		return nil, nil
	}
	const lastSecond = 24*60*60 - 1
	return s.yahoo(ctx, yahooChart+url.PathEscape(yahooSymbol(symbol))+"?period1="+strconv.FormatInt(start.Unix(), 10)+
		"&period2="+strconv.FormatInt(end.Unix()+lastSecond, 10)+"&interval=1d"+extra)
}

// Dividend 對應 UsDividendEvent。
type Dividend struct {
	Date           string  `json:"date"`
	AmountPerShare float64 `json:"amountPerShare"`
}

// USDividends 對應 fetchUsDividends，依日期排序。結果共用快取，不要修改。
func (s *Service) USDividends(ctx context.Context, symbol, from, to string) ([]Dividend, error) {
	key := yahooSymbol(symbol) + ":" + from + ":" + to
	return s.dividends.Load(ctx, key, func(ctx context.Context) ([]Dividend, time.Time, error) {
		payload, err := s.yahooRange(ctx, symbol, from, to, "&events=dividends")
		if payload == nil || err != nil {
			return nil, time.Time{}, err
		}
		return parseDividends(payload), s.d.Now().Add(dividendTTL), nil
	})
}

// positive 對應 asFinitePositive。
func positive(v any) float64 {
	if n := jsin.Number(v); n > 0 && !math.IsInf(n, 0) {
		return n
	}
	return 0
}

// unixISO 對應 isoTimeFromUnixSeconds，時間不合理時是空字串。
func unixISO(seconds float64) string {
	const latest = 253402300799 // 9999 年底
	if !(seconds > 0 && seconds <= latest) {
		return ""
	}
	return usertime.ISOMillis(int64(math.Trunc(seconds * 1000)))
}

// unixDate 對應 isoDateFromUnixSeconds。
func unixDate(seconds float64) string {
	date, _, _ := strings.Cut(unixISO(seconds), "T")
	return date
}

// firstText 對應 String(a || b || ...)，都沒有時是空字串。
func firstText(values ...any) string {
	for _, v := range values {
		if s := jsin.String(v); s != "" {
			return s
		}
	}
	return ""
}

func chart(payload any) any { return at(payload, "chart", "result", 0) }

func closes(result any) []any { return list(at(result, "indicators", "quote", 0, "close")) }

// lastClose 對應 parseYahooHistoricalClose，最後一個大於 0 的收盤價。
func lastClose(payload any) float64 {
	for _, v := range slices.Backward(closes(chart(payload))) {
		if price := positive(v); price > 0 {
			return price
		}
	}
	return 0
}

// parseUSQuote 對應 parseYahooChartQuote。
func parseUSQuote(payload any, requested string) USQuote {
	result := chart(payload)
	meta := func(name string) any { return at(result, "meta", name) }
	symbol := textx.Upper(firstText(meta("symbol"), requested))
	traded := meta("regularMarketTime")
	if times := list(at(result, "timestamp")); !truthy(traded) && len(times) > 0 {
		traded = times[len(times)-1]
	}
	seconds := jsin.Number(traded)
	return USQuote{
		Symbol: symbol, Name: firstText(meta("longName"), meta("shortName"), symbol),
		Price:  cmp.Or(positive(meta("regularMarketPrice")), lastClose(payload), positive(meta("previousClose"))),
		Source: "yahoo", Type: "Yahoo Finance", Date: unixDate(seconds), Time: unixISO(seconds),
	}
}

// parseUSInfo 對應 parseYahooSearchResult，只採用代號完全相同的結果。
func parseUSInfo(payload any, requested string) *USInfo {
	wanted := yahooSymbol(requested)
	for _, q := range list(at(payload, "quotes")) {
		symbol := textx.Upper(firstText(at(q, "symbol")))
		if symbol != wanted {
			continue
		}
		if symbol == "" {
			return nil
		}
		info := &USInfo{Symbol: symbol, StockType: "stock", Name: firstText(
			at(q, "longname"), at(q, "longName"), at(q, "shortname"), at(q, "shortName"), at(q, "symbol"))}
		if textx.Upper(firstText(at(q, "quoteType"))) == "ETF" {
			info.StockType = "etf"
		}
		return info
	}
	return nil
}

// parseCloses 對應 parseYahooCloseSeries。
func parseCloses(payload any) []ClosePoint {
	result := chart(payload)
	prices := closes(result)
	// 以交易所當地時區換算日期，避免 UTC 偏移造成日期錯位。
	offset := jsin.Number(at(result, "meta", "gmtoffset"))
	if math.IsNaN(offset) {
		offset = 0
	}
	byDate := map[string]float64{}
	for i, v := range list(at(result, "timestamp")) {
		seconds, price := positive(v), 0.0
		if i < len(prices) {
			price = positive(prices[i])
		}
		if seconds == 0 || price == 0 {
			continue
		}
		if date := unixDate(seconds + offset); date != "" {
			byDate[date] = price
		}
	}
	points := make([]ClosePoint, 0, len(byDate))
	for _, date := range slices.Sorted(maps.Keys(byDate)) {
		points = append(points, ClosePoint{date, byDate[date]})
	}
	return points
}

// parseDividends 對應 parseYahooDividendEvents。
func parseDividends(payload any) []Dividend {
	found := at(chart(payload), "events", "dividends")
	values := list(found)
	if byTime, ok := found.(map[string]any); ok {
		// 鍵值是 Unix 秒數，JavaScript 會由小到大列出。同一天有兩筆時順序才會相同。
		for _, key := range slices.SortedFunc(maps.Keys(byTime), func(a, b string) int {
			return cmp.Or(cmp.Compare(len(a), len(b)), cmp.Compare(a, b))
		}) {
			values = append(values, byTime[key])
		}
	}
	events := []Dividend{}
	for _, v := range values {
		event := Dividend{unixDate(jsin.Number(at(v, "date"))), positive(at(v, "amount"))}
		if event.Date != "" && event.AmountPerShare > 0 {
			events = append(events, event)
		}
	}
	slices.SortStableFunc(events, func(a, b Dividend) int { return cmp.Compare(a.Date, b.Date) })
	return events
}
