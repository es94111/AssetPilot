package quotes

import (
	"context"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"errors"
	"fmt"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/upstream"
)

const (
	listTTL     = 10 * time.Minute
	listTimeout = 30 * time.Second // Node 沒有另外設定，這裡用對外連線的共同上限
)

var (
	twseHeaders = map[string]string{"User-Agent": "Mozilla/5.0", "Referer": "https://www.twse.com.tw/"}
	tpexHeaders = map[string]string{"User-Agent": "Mozilla/5.0", "Referer": "https://www.tpex.org.tw/"}
)

// Taiwan 依序查即時報價、證交所與櫃買的當日收盤價，採用第一個有價格的結果。
// 對應報價、批次報價與自動更新共用的查詢順序，都沒有時回傳 nil。
func (s *Service) Taiwan(ctx context.Context, symbol string) *Quote {
	// Node 用伺服器所在時區的日期，不是台北。
	today := s.d.Now().Local().Format("20060102")
	for _, fetch := range []func() *Quote{
		func() *Quote { return s.Realtime(ctx, symbol) },
		func() *Quote { return s.TWSEStockDay(ctx, symbol, today) },
		func() *Quote { return s.TPExStockDay(ctx, symbol, today) },
	} {
		if q := fetch(); q != nil && q.Price > 0 {
			return q
		}
	}
	return nil
}

// Realtime 對應 fetchTwseRealtime：先查上市再查上櫃的即時報價。盤後或沒有成交時是昨收價。
func (s *Service) Realtime(ctx context.Context, symbol string) *Quote {
	q, _ := s.realtime.Load(ctx, symbol, func(ctx context.Context) (*Quote, time.Time, error) {
		now := s.d.Now()
		for _, exchange := range []string{"tse", "otc"} {
			payload, err := upstream.GetJSON(ctx, s.d.HTTP, 5*time.Second,
				"https://mis.twse.com.tw/stock/api/getStockInfo.jsp?ex_ch="+exchange+"_"+url.QueryEscape(symbol)+".tw&json=1&delay=0", twseHeaders)
			if err != nil {
				continue
			}
			if q := parseRealtime(payload, symbol, now.UnixMilli()); q != nil {
				s.sawTaiwan(q, at(payload, "msgArray", 0), now)
				return q, now.Add(realtimeTTL), nil
			}
		}
		return nil, time.Time{}, nil
	})
	return q
}

func parseRealtime(payload any, symbol string, now int64) *Quote {
	info := at(payload, "msgArray", 0)
	if code, _ := at(info, "c").(string); code == "" || code != symbol {
		return nil
	}
	q := &Quote{Symbol: symbol, name: field(info, "n"), realtime: field(info, "z"), timestamp: now, Type: "昨收價", Source: "t+1"}
	q.Name, _ = q.name.(string)
	if last := q.realtime; truthy(last) { // 沒有成交時是 "-"
		q.Realtime = last != "-"
		q.realtime = q.Realtime
	}
	if q.Realtime {
		q.Type, q.Source, q.Price = "即時成交價", "realtime", price(at(info, "z"))
		if clock := at(info, "t"); truthy(clock) {
			text, ok := clock.(string)
			if !ok {
				return nil
			}
			q.Time = textx.Slice(text, 5)
		}
	} else {
		q.Price = price(at(info, "y"))
	}
	q.Date = slashDate(at(info, "d"))
	return q
}

// price 去掉千分位逗號再轉成數字，1,050 不能變成 1。
func price(v any) float64 {
	if s, ok := v.(string); ok {
		v = strings.ReplaceAll(s, ",", "")
	}
	return parseFloat(v)
}

// slashDate 對應 formatTwseDate，把 20260112 寫成 2026/01/12。長度不是 8 的內容（例如民國年）是空字串。
func slashDate(v any) string {
	s, _ := v.(string)
	if textx.Len(s) != 8 {
		return ""
	}
	head := textx.Slice(s, 6)
	year := textx.Slice(s, 4)
	return year + "/" + strings.TrimPrefix(head, year) + "/" + strings.TrimPrefix(s, head)
}

// TWSEStockDay 對應 fetchTwseStockDay：上市股票在 ymd（YYYYMMDD）的收盤價，
// 當天沒有資料時是該月最後一個交易日。查不到或連線失敗都回傳 nil。
func (s *Service) TWSEStockDay(ctx context.Context, symbol, ymd string) *Quote {
	return s.daily(ctx, "twse:", symbol, ymd, func(ctx context.Context) (*Quote, error) {
		payload, err := upstream.GetJSON(ctx, s.d.HTTP, 8*time.Second,
			"https://www.twse.com.tw/exchangeReport/STOCK_DAY?response=json&date="+ymd+"&stockNo="+url.QueryEscape(symbol), twseHeaders)
		if err != nil {
			return nil, err
		}
		return parseTWSEDay(payload, symbol, ymd, s.listedName(symbol))
	})
}

// TPExStockDay 對應 fetchTpexStockDay：上櫃股票在 ymd 那個月最後一個交易日的收盤價。
// 查不到或連線失敗都回傳 nil。
func (s *Service) TPExStockDay(ctx context.Context, symbol, ymd string) *Quote {
	return s.daily(ctx, "tpex:", symbol, ymd, func(ctx context.Context) (*Quote, error) {
		payload, err := upstream.GetJSON(ctx, s.d.HTTP, 8*time.Second,
			"https://www.tpex.org.tw/web/stock/aftertrading/daily_trading_info/st43_result.php?l=zh-tw&d="+
				url.QueryEscape(rocDay(ymd))+"&stkno="+url.QueryEscape(symbol)+"&_="+strconv.FormatInt(s.d.NowMS(), 10), tpexHeaders)
		if err != nil {
			return nil, err
		}
		return parseTPExDay(payload, symbol)
	})
}

func (s *Service) daily(ctx context.Context, exchange, symbol, ymd string, fetch func(context.Context) (*Quote, error)) *Quote {
	if len(ymd) != 8 {
		return nil
	}
	q, err := s.stockDay.Load(ctx, exchange+symbol+"_"+ymd, func(ctx context.Context) (*Quote, time.Time, error) {
		now := s.d.Now()
		q, err := fetch(ctx)
		if q == nil {
			return nil, time.Time{}, err
		}
		return q, now.Add(stockDayTTL), err
	})
	var status upstream.StatusError
	if err != nil && !errors.As(err, &status) && ctx.Err() == nil {
		s.warn("當日股價查詢失敗", err, "source", strings.TrimSuffix(exchange, ":"), "symbol", symbol)
	}
	return q
}

func (s *Service) warn(message string, err error, args ...any) {
	s.d.Log.Warn(message, append(args, "err", err, "cause", errors.Unwrap(err))...)
}

// rocDay 把 20260112 寫成民國年的 115/01/12。
func rocDay(ymd string) string {
	year, _ := strconv.Atoi(ymd[:4])
	return fmt.Sprintf("%d/%s/%s", year-1911, ymd[4:6], ymd[6:])
}

// 證交所標題的寫法。JavaScript 的 \s 還包含全形空白等字元，標準庫的只有 ASCII。
var (
	jsSpace      = `[\s\v\x{a0}\x{1680}\x{2000}-\x{200a}\x{2028}\x{2029}\x{202f}\x{205f}\x{3000}\x{feff}]+`
	datedTitle   = regexp.MustCompile(`\d{3}年\d{2}月` + jsSpace + `([^\n\r\x{2028}\x{2029}]+?)` + jsSpace + `月份`)
	undatedTitle = regexp.MustCompile(`^([^\n\r\x{2028}\x{2029}]+?)` + jsSpace + `月份`)
)

// parseTWSEDay 的 listed 是全部行情清單裡的名稱，清單還沒有這檔股票時是 nil。
func parseTWSEDay(payload any, symbol, ymd string, listed any) (*Quote, error) {
	rows := list(at(payload, "data"))
	if at(payload, "stat") != "OK" || len(rows) == 0 {
		return nil, nil
	}
	columns, ok := dayColumns(at(payload, "fields"))
	if !ok {
		return nil, errColumns
	}
	row, target := rows[len(rows)-1], rocDay(ymd)
	for _, r := range rows {
		if r == nil {
			return nil, errShape
		}
		if at(r, columns.date) == target {
			row = r
			break
		}
	}
	var name any = symbol
	if listed != nil {
		name = listed
	}
	if title := at(payload, "title"); name == symbol && truthy(title) {
		text, ok := title.(string)
		if !ok {
			return nil, errShape
		}
		m := datedTitle.FindStringSubmatch(text)
		if m == nil {
			m = undatedTitle.FindStringSubmatch(text)
		}
		if m != nil {
			name = m[1]
		}
	}
	return dailyQuote(row, columns, symbol, name, "收盤價")
}

func parseTPExDay(payload any, symbol string) (*Quote, error) {
	rows := list(at(payload, "aaData"))
	if len(rows) == 0 {
		return nil, nil
	}
	name := at(payload, "stkName")
	if !truthy(name) {
		name = symbol
	}
	columns, _ := dayColumns(nil) // 這個來源沒有欄位名稱
	return dailyQuote(rows[len(rows)-1], columns, symbol, name, "收盤價（櫃買）")
}

// dailyQuote 讀取一列日成交資訊。
func dailyQuote(row any, columns columns, symbol string, name any, kind string) (*Quote, error) {
	date, ok := at(row, columns.date).(string)
	if !ok {
		return nil, errShape
	}
	parts := append(strings.Split(date, "/"), "undefined", "undefined") // Node 缺少月或日時的文字
	year := "NaN"
	if n, ok := parseInt(parts[0]); ok {
		year = strconv.FormatFloat(n+1911, 'f', -1, 64)
	}
	q := &Quote{
		Symbol: symbol, Type: kind, Source: "close", Date: year + "/" + parts[1] + "/" + parts[2],
		name: name, realtime: false,
	}
	q.Name, _ = name.(string)
	for target, column := range map[*float64]int{&q.Open: columns.open, &q.High: columns.high, &q.Low: columns.low, &q.Price: columns.close} {
		var err error
		if *target, err = amount(at(row, column)); err != nil {
			return nil, err
		}
	}
	return q, nil
}

// Listing 是全部行情清單的一檔股票，對應 StockListItem。欄位保留對方的原始型別。
type Listing struct {
	Code   any  `json:"Code"`
	Name   any  `json:"Name"`
	Close  any  `json:"ClosingPrice"`
	Open   any  `json:"OpeningPrice"`
	High   any  `json:"HighestPrice"`
	Low    any  `json:"LowestPrice"`
	Change any  `json:"Change"`
	Volume any  `json:"TradeVolume"`
	Date   any  `json:"Date"`
	TPEx   bool `json:"-"`
}

type tpexListing struct {
	Code   any `json:"SecuritiesCompanyCode"`
	Name   any `json:"CompanyName"`
	Close  any `json:"Close"`
	Open   any `json:"Open"`
	High   any `json:"High"`
	Low    any `json:"Low"`
	Change any `json:"Change"`
	Volume any `json:"TradeVolume"`
	Date   any `json:"Date"`
}

// Price 是收盤價，看不懂時是 0。
func (l *Listing) Price() float64 { return parseFloat(l.Close) }

// Type 是回應的 priceType。
func (l *Listing) Type() string {
	if l.TPEx {
		return "收盤價（櫃買）"
	}
	return "收盤價"
}

// JSON 是 GET /api/twse/stock/{symbol} 從清單查到股票時的回應。
func (l *Listing) JSON() map[string]any {
	volume, _ := parseInt(l.Volume)
	out := map[string]any{
		"found": true, "symbol": l.Code, "closingPrice": l.Price(), "openingPrice": parseFloat(l.Open),
		"highestPrice": parseFloat(l.High), "lowestPrice": parseFloat(l.Low), "change": parseFloat(l.Change),
		"volume": volume, "isRealtime": false, "priceType": l.Type(), "dataDate": slashDate(l.Date), "dataTime": "",
	}
	if l.Name != nil {
		out["name"] = l.Name
	}
	return out
}

// List 對應 fetchTwseStockAll：上市加上櫃的全部行情。
// 抓取失敗時沿用上一次的清單，即使已經過期；從來沒有成功過就是空的。
func (s *Service) List(ctx context.Context) []Listing {
	s.mu.Lock()
	rows, fresh := s.all, s.all != nil && s.d.Now().Sub(s.allAt) < listTTL
	s.mu.Unlock()
	if fresh {
		return rows
	}
	rows, _ = s.listCalls.Do(ctx, "", func(ctx context.Context) ([]Listing, error) {
		now := s.d.Now()
		tpex := make(chan []Listing, 1)
		go func() { tpex <- s.tpexList(ctx) }()
		var rows []Listing
		b, err := upstream.Get(ctx, s.d.HTTP, listTimeout, "https://openapi.twse.com.tw/v1/exchangeReport/STOCK_DAY_ALL", nil)
		if err == nil {
			rows, err = decodeRows[Listing](b)
		}
		others := <-tpex
		s.mu.Lock()
		defer s.mu.Unlock()
		if err != nil {
			s.warn("上市行情清單查詢失敗", err)
			return s.all, nil
		}
		s.all, s.allAt = append(rows, others...), now
		return s.all, nil
	})
	return rows
}

// tpexList 對應 fetchTpexStockAll，只由 List 呼叫，所以同時只有一個在執行。
func (s *Service) tpexList(ctx context.Context) []Listing {
	now := s.d.Now()
	s.mu.Lock()
	cached, fresh := s.tpex, s.tpex != nil && now.Sub(s.tpexListAt) < listTTL
	s.mu.Unlock()
	if fresh {
		return cached
	}
	var raw []tpexListing
	b, err := upstream.Get(ctx, s.d.HTTP, 10*time.Second, "https://www.tpex.org.tw/openapi/v1/tpex_mainboard_daily_close_quotes",
		map[string]string{"User-Agent": "Mozilla/5.0"})
	if err == nil {
		raw, err = decodeRows[tpexListing](b)
	}
	if err != nil {
		s.warn("上櫃行情清單查詢失敗", err)
		return cached
	}
	rows := make([]Listing, len(raw))
	for i, r := range raw {
		rows[i] = Listing{r.Code, r.Name, r.Close, r.Open, r.High, r.Low, r.Change, r.Volume, r.Date, true}
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	s.tpex, s.tpexListAt = rows, now
	return rows
}

// decodeRows 直接解到只有需要欄位的結構，全部行情有上萬筆，不必保留用不到的內容。
// json/v2 的欄位名稱區分大小寫，和 JavaScript 相同。
func decodeRows[T any](b []byte) ([]T, error) {
	rows := []T{}
	if err := json.Unmarshal(b, &rows, jsontext.AllowDuplicateNames(true), jsontext.AllowInvalidUTF8(true)); err != nil {
		return nil, fmt.Errorf("行情清單的格式不正確: %w", err)
	}
	if rows == nil {
		return nil, errShape
	}
	return rows, nil
}

// listedName 是清單裡的股票名稱，過期的清單也能用。清單沒有這檔股票時是 nil。
func (s *Service) listedName(symbol string) any {
	s.mu.Lock()
	rows := s.all
	s.mu.Unlock()
	if l := Find(rows, symbol); l != nil {
		if l.Name == nil {
			return missing{}
		}
		return l.Name
	}
	return nil
}

// Find 找出代號完全相同的第一檔股票。
func Find(rows []Listing, symbol string) *Listing {
	for i := range rows {
		if rows[i].Code == symbol {
			return &rows[i]
		}
	}
	return nil
}
