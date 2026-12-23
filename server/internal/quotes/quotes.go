// Package quotes 向證交所、櫃買中心與 Yahoo 查詢股價、歷史股價和美股配息，
// 對應 lib/twseFetchNext.ts、lib/usStockFetch.ts 與 lib/stockHistory.ts。
//
// 所有函式都會對外連線，一律在資料庫交易以外呼叫。回傳的錯誤文字和 Node 的 e.message 相同，
// 可以照 Node 的做法放進回應。
//
// 這個套件不能匯入 stocks：stocks 會反過來使用這裡的報價。需要市場規則的 API 放在 quoteapi。
package quotes

import (
	"context"
	"errors"

	"github.com/es94111/AssetPilot/server/internal/core"
)

var errTodo = errors.New("尚未完成")

// Service 保存報價快取。整個程式共用一份，用 From 取得。
type Service struct{ d *core.Deps }

// From 取得共用的報價服務。
func From(d *core.Deps) *Service {
	return core.Shared(d, func(d *core.Deps) *Service { return &Service{d: d} })
}

// Quote 對應 StockInfo。查不到時各函式回傳 nil，所以沒有 found 欄位。
// 查到了但沒有成交價時 Price 是 0，呼叫端要自己檢查 Price > 0。
type Quote struct {
	Symbol   string
	Name     string
	Price    float64 // closingPrice
	Open     float64
	High     float64
	Low      float64
	Realtime bool
	Type     string // priceType，例如「收盤價」
	Source   string // priceSource：realtime、t+1 或 close
	Date     string // dataDate，YYYY/MM/DD
	Time     string // dataTime，HH:MM
}

// TWSEStockDay 對應 fetchTwseStockDay：上市股票在 ymd（YYYYMMDD）的收盤價，
// 當天沒有資料時是該月最後一個交易日。查不到或連線失敗都回傳 nil。
func (s *Service) TWSEStockDay(ctx context.Context, symbol, ymd string) *Quote { return nil }

// TPExStockDay 對應 fetchTpexStockDay：上櫃股票在 ymd 那個月最後一個交易日的收盤價。
// 查不到或連線失敗都回傳 nil。
func (s *Service) TPExStockDay(ctx context.Context, symbol, ymd string) *Quote { return nil }

// ClosePoint 對應 UsClosePoint。Date 是交易所當地的 YYYY-MM-DD。
type ClosePoint struct {
	Date  string  `json:"date"`
	Close float64 `json:"close"`
}

// USCloseOnDate 對應 fetchUsStockCloseOnDate，date 是 YYYY-MM-DD，沒有收盤價時是 0。
func (s *Service) USCloseOnDate(ctx context.Context, symbol, date string) (float64, error) {
	return 0, errTodo
}

// USCloseRange 對應 fetchUsStockCloseRange，依日期排序，包含頭尾兩天。
func (s *Service) USCloseRange(ctx context.Context, symbol, from, to string) ([]ClosePoint, error) {
	return nil, errTodo
}

// Dividend 對應 UsDividendEvent。
type Dividend struct {
	Date           string  `json:"date"`
	AmountPerShare float64 `json:"amountPerShare"`
}

// USDividends 對應 fetchUsDividends，依日期排序。結果共用快取，不要修改。
func (s *Service) USDividends(ctx context.Context, symbol, from, to string) ([]Dividend, error) {
	return nil, errTodo
}

// Candle 對應 StockHistoryCandle。
type Candle struct {
	Date   string  `json:"date"`
	Open   float64 `json:"open"`
	High   float64 `json:"high"`
	Low    float64 `json:"low"`
	Close  float64 `json:"close"`
	Volume float64 `json:"volume"`
}

// History 對應 fetchStockHistory：台股從 from 到 to（YYYY-MM-DD，包含頭尾）的每日股價，依日期排序。
// 部分月份失敗時回傳其他月份，全部失敗才回傳錯誤。
func (s *Service) History(ctx context.Context, symbol, from, to string) ([]Candle, error) {
	return nil, errTodo
}

// DefaultLimit 是 FetchAll 平常使用的同時查詢數。
const DefaultLimit = 5

// Result 是 FetchAll 一個項目的結果，Err 不是 nil 代表失敗。
type Result[T, R any] struct {
	Item  T
	Value R
	Err   error
}

// FetchAll 對應 lib/twseFetchNext.ts 的 fetchAllWithLimit：每批最多 limit 個同時執行，
// 結果依 items 的順序排列，個別失敗不影響其他項目。
func FetchAll[T, R any](ctx context.Context, items []T, limit int, fetch func(context.Context, T) (R, error)) []Result[T, R] {
	out := make([]Result[T, R], len(items))
	for i, item := range items {
		out[i] = Result[T, R]{Item: item, Err: errTodo}
	}
	return out
}

// InferStockType 對應 lib/twseFetchNext.ts 的 inferStockType，回傳 etf、warrant 或 stock。
func InferStockType(symbol string) string { return "stock" }
