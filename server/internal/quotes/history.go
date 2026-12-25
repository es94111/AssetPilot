package quotes

import (
	"context"
	"errors"
	"fmt"
	"maps"
	"math"
	"net/url"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/upstream"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const (
	historyConnections = 4 // 全部使用者合計
	historyMonths      = 3 // 一次查詢同時抓幾個月
	historyAttempts    = 3
	historyRetryDelay  = 250 * time.Millisecond
	currentMonthTTL    = 5 * time.Minute
	tpexLot            = 1000 // 櫃買的成交量單位是千股
)

// Candle 對應 StockHistoryCandle。
type Candle struct {
	Date   string  `json:"date"`
	Open   float64 `json:"open"`
	High   float64 `json:"high"`
	Low    float64 `json:"low"`
	Close  float64 `json:"close"`
	Volume float64 `json:"volume"`

	change  float64 // 和前一個交易日相比的漲跌
	changed bool    // 除權息的日子不比較，是 false
}

// History 對應 fetchStockHistory：台股從 from 到 to（YYYY-MM-DD，包含頭尾）的每日股價，依日期排序。
// 部分月份失敗時回傳其他月份，全部失敗才回傳錯誤。
func (s *Service) History(ctx context.Context, symbol, from, to string) ([]Candle, error) {
	months := monthRange(from, to)
	byDate := map[string]Candle{}
	var failed []string
	var first error
	for _, r := range FetchAll(ctx, months, historyMonths, func(ctx context.Context, month string) ([]Candle, error) {
		return s.month(ctx, symbol, month)
	}) {
		if r.Err != nil {
			failed = append(failed, r.Item)
			if first == nil {
				first = r.Err
			}
		}
		for _, c := range r.Value {
			if c.Date >= from && c.Date <= to {
				byDate[c.Date] = c
			}
		}
	}
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	if len(failed) > 0 {
		if len(failed) == len(months) {
			return nil, first
		}
		s.warn("部分月份的歷史股價查詢失敗", first, "symbol", symbol, "months", failed)
	}
	candles := make([]Candle, 0, len(byDate))
	for _, date := range slices.Sorted(maps.Keys(byDate)) {
		candles = append(candles, byDate[date])
	}
	return candles, nil
}

// monthRange 列出兩個日期之間的月份，寫成 YYYY-MM。
func monthRange(from, to string) []string {
	start, err := time.Parse(time.DateOnly, from)
	end, err2 := time.Parse(time.DateOnly, to)
	if err != nil || err2 != nil {
		return nil
	}
	var months []string
	for m := start.AddDate(0, 0, 1-start.Day()); !m.After(end); m = m.AddDate(0, 1, 0) {
		months = append(months, m.Format("2006-01"))
	}
	return months
}

// FirstTradingDay 對應 fetchFirstTradingDay：台股從 from 到 to（YYYY-MM-DD，包含頭尾）第一個開市的日子與這檔股票的收盤價。
// 還沒有開市時 ok 是 false。大盤有開市、這檔卻沒有成交（停牌、下市、還沒上市）時 Close 是 0。
// 查詢失敗會回傳錯誤，不能把連不上當成沒開市或停牌。
func (s *Service) FirstTradingDay(ctx context.Context, symbol, from, to string) (first ClosePoint, ok bool, err error) {
	for _, month := range monthRange(from, to) {
		days, err := s.openDays(ctx, month)
		if err != nil {
			return ClosePoint{}, false, err
		}
		i := slices.IndexFunc(days, func(day string) bool { return day >= from && day <= to })
		if i < 0 {
			continue
		}
		candles, err := s.month(ctx, symbol, month)
		if err != nil {
			return ClosePoint{}, false, err
		}
		first.Date = days[i]
		for _, c := range candles {
			if c.Date == first.Date {
				first.Close = c.Close
			}
		}
		return first, true, nil
	}
	return ClosePoint{}, false, nil
}

// openDays 對應 fetchOpenDays：台股大盤某個月有開市的日子。颱風休市的日子不在裡面，個股停牌不影響。
func (s *Service) openDays(ctx context.Context, month string) ([]string, error) {
	return s.markets.Load(ctx, month, func(ctx context.Context) ([]string, time.Time, error) {
		var days []string
		_, err := s.historyJSON(ctx, twseHeaders, "https://www.twse.com.tw/exchangeReport/FMTQIK?response=json&date="+strings.ReplaceAll(month, "-", "")+"01",
			func(payload any) error {
				stat, _ := at(payload, "stat").(string)
				if noData.MatchString(stat) {
					return nil
				}
				if stat == "OK" {
					for _, row := range list(at(payload, "data")) {
						if day := rocDate(at(row, 0)); day != "" {
							days = append(days, day)
						}
					}
				}
				if len(days) == 0 { // 格式改變時不能當成整個月沒有開市
					return fmt.Errorf("Unexpected TWSE market response: %s", statText(at(payload, "stat"))) //nolint:staticcheck // 文字和 Node 相同
				}
				return nil
			})
		slices.Sort(days)
		return days, s.monthExpiry(month), err
	})
}

// month 對應 fetchMonth 的快取。
func (s *Service) month(ctx context.Context, symbol, month string) ([]Candle, error) {
	return s.months.Load(ctx, textx.Upper(symbol)+":"+month, func(ctx context.Context) ([]Candle, time.Time, error) {
		candles, err := s.fetchMonth(ctx, symbol, month)
		return candles, s.monthExpiry(month), err
	})
}

// monthExpiry 是某個月的資料可以留到什麼時候。過去的月份不會再變，可以留比較久。
func (s *Service) monthExpiry(month string) time.Time {
	now, ttl := s.d.Now(), historyTTL
	if month == now.UTC().Format("2006-01") {
		ttl = currentMonthTTL
	}
	return now.Add(ttl)
}

// fetchMonth 先查證交所，沒有資料再查櫃買。
func (s *Service) fetchMonth(ctx context.Context, symbol, month string) ([]Candle, error) {
	listed, listedErr := s.historyJSON(ctx, twseHeaders,
		"https://www.twse.com.tw/exchangeReport/STOCK_DAY?response=json&date="+strings.ReplaceAll(month, "-", "")+
			"01&stockNo="+url.QueryEscape(symbol), checkTWSE)
	if rows := parseTWSEHistory(listed); listedErr == nil && len(rows) > 0 {
		return rows, nil
	}
	query := url.Values{"code": {symbol}, "date": {strings.ReplaceAll(month, "-", "/") + "/01"}}
	otc, err := s.historyJSON(ctx, tpexHeaders,
		"https://www.tpex.org.tw/www/zh-tw/afterTrading/tradingStock?"+query.Encode(), checkTPEx)
	switch {
	case err != nil && listedErr != nil:
		return nil, fmt.Errorf("TWSE and TPEx historical price requests failed: Error: %w; Error: %w", listedErr, err)
	case err != nil:
		return nil, err
	}
	rows := parseTPExHistory(otc)
	if len(rows) == 0 && listedErr != nil {
		return nil, listedErr // 證交所沒有明確回答沒有資料時，不能把櫃買的空結果當真
	}
	return rows, nil
}

// historyJSON 最多試三次。流量過大時對方仍回 200，只是 stat 不同，所以 check 不通過也要重試。
func (s *Service) historyJSON(ctx context.Context, headers map[string]string, address string, check func(any) error) (any, error) {
	for attempt := 1; ; attempt++ {
		payload, err := s.historySlot(ctx, headers, address)
		if err == nil {
			err = check(payload)
		}
		if err == nil {
			return payload, nil
		}
		if attempt == historyAttempts {
			return nil, err
		}
		time.Sleep(historyRetryDelay * time.Duration(attempt))
	}
}

func (s *Service) historySlot(ctx context.Context, headers map[string]string, address string) (any, error) {
	s.historySlots <- struct{}{}
	defer func() { <-s.historySlots }()
	payload, err := upstream.GetJSON(ctx, s.d.HTTP, 10*time.Second, address, headers)
	var status upstream.StatusError
	if errors.As(err, &status) {
		return nil, fmt.Errorf("Historical price service returned %d", int(status)) //nolint:staticcheck // 文字和 Node 相同
	}
	return payload, err
}

var noData = regexp.MustCompile(`(?i)NO DATA|沒有符合|查詢日期大於今日`)

func checkTWSE(payload any) error {
	stat := at(payload, "stat")
	if text, ok := stat.(string); ok && (text == "OK" || noData.MatchString(text)) {
		return nil
	}
	return fmt.Errorf("Unexpected TWSE response: %s", statText(stat)) //nolint:staticcheck // 文字和 Node 相同
}

func checkTPEx(payload any) error {
	stat := at(payload, "stat")
	if _, ok := at(payload, "tables").([]any); ok && stat == "ok" {
		return nil
	}
	return fmt.Errorf("Unexpected TPEx response: %s", statText(stat)) //nolint:staticcheck // 文字和 Node 相同
}

func statText(stat any) string {
	if stat == nil {
		return "invalid payload"
	}
	return fmt.Sprint(stat)
}

// parseTWSEHistory 對應 parseTwseHistoryResponse。
func parseTWSEHistory(payload any) []Candle {
	if at(payload, "stat") != "OK" {
		return []Candle{}
	}
	return parseCandles(payload, 1)
}

// parseTPExHistory 對應 parseTpexHistoryResponse。
func parseTPExHistory(payload any) []Candle {
	candles := []Candle{}
	if at(payload, "stat") == "ok" {
		for _, table := range list(at(payload, "tables")) {
			candles = append(candles, parseCandles(table, tpexLot)...)
		}
	}
	return candles
}

// parseCandles 略過停牌（價格是 "--"）與格式不正確的日期。
func parseCandles(table any, lot float64) []Candle {
	candles := []Candle{}
	columns, ok := dayColumns(at(table, "fields"))
	if !ok {
		return candles
	}
	for _, row := range list(at(table, "data")) {
		if len(list(row)) < 7 {
			continue
		}
		c := Candle{
			Date: rocDate(at(row, columns.date)), Open: number(at(row, columns.open)), High: number(at(row, columns.high)),
			Low: number(at(row, columns.low)), Close: number(at(row, columns.close)), Volume: number(at(row, columns.volume)) * lot,
		}
		if columns.change >= 0 && columns.change < len(list(row)) {
			c.change, c.changed = parseChange(at(row, columns.change))
		}
		if c.Date != "" && c.Open > 0 && c.High > 0 && c.Low > 0 && c.Close > 0 {
			candles = append(candles, c)
		}
	}
	return candles
}

// number 對應 lib/stockHistory.ts 的 toNumber，和 amount 不同，數字型別也接受。
func number(v any) float64 {
	if s, ok := v.(string); ok {
		v = strings.ReplaceAll(s, ",", "")
	}
	n := parseFloat(v)
	if math.IsInf(n, 0) {
		return 0
	}
	return n
}

var rocSlash = regexp.MustCompile(`^(\d{2,3})/(\d{1,2})/(\d{1,2})$`)

// rocDate 對應 parseRocDate，把民國年的 115/1/12 寫成 2026-01-12，日期不存在時是空字串。
func rocDate(v any) string {
	s, _ := v.(string)
	m := rocSlash.FindStringSubmatch(textx.Trim(s))
	if m == nil {
		return ""
	}
	year, _ := strconv.Atoi(m[1])
	date := fmt.Sprintf("%d-%02s-%02s", year+1911, m[2], m[3])
	if !usertime.ValidDate(date) {
		return ""
	}
	return date
}
