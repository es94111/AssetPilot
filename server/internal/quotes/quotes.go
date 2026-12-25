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
	"fmt"
	"regexp"
	"sync"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/upstream"
)

const (
	realtimeTTL = 10 * time.Second
	stockDayTTL = 5 * time.Minute
	usQuoteTTL  = time.Minute
	dividendTTL = 30 * time.Minute
	historyTTL  = 6 * time.Hour

	maxQuotes = 5000 // 每一種報價快取的筆數上限，Node 沒有上限
	maxMonths = 5000 // 每筆是一檔股票一個月的股價，約 1.5 KB
)

// Service 保存報價快取。整個程式共用一份，用 From 取得。
type Service struct {
	d *core.Deps

	realtime  *upstream.Cache[*Quote]
	stockDay  *upstream.Cache[*Quote] // 鍵值以 twse: 或 tpex: 開頭
	usQuotes  *upstream.Cache[USQuote]
	dividends *upstream.Cache[[]Dividend]
	months    *upstream.Cache[[]Candle]
	markets   *upstream.Cache[[]string]

	listCalls upstream.Once[[]Listing]

	historySlots chan struct{} // 歷史股價同時最多 4 個連線

	days dayMemory // 現價的日期與昨收，見 day.go

	mu         sync.Mutex // 保護下面兩份清單
	all, tpex  []Listing  // 過期後仍保留，抓取失敗時沿用
	allAt      time.Time
	tpexListAt time.Time
}

// From 取得共用的報價服務。
func From(d *core.Deps) *Service { return core.Shared(d, newService) }

func newService(d *core.Deps) *Service {
	return &Service{
		d:            d,
		realtime:     upstream.NewCache[*Quote](realtimeTTL, maxQuotes, d.Now),
		stockDay:     upstream.NewCache[*Quote](stockDayTTL, maxQuotes, d.Now),
		usQuotes:     upstream.NewCache[USQuote](usQuoteTTL, maxQuotes, d.Now),
		dividends:    upstream.NewCache[[]Dividend](dividendTTL, maxQuotes, d.Now),
		months:       upstream.NewCache[[]Candle](historyTTL, maxMonths, d.Now),
		markets:      upstream.NewCache[[]string](historyTTL, maxMonths, d.Now),
		historySlots: make(chan struct{}, historyConnections),
	}
}

// Quote 對應 StockInfo。查不到時各函式回傳 nil，所以沒有 found 欄位。
// 查到了但沒有成交價時 Price 是 0，呼叫端要自己檢查 Price > 0。內容共用快取，不要修改。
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

	name, realtime any   // 給 JSON 用的原始值，欄位不存在時是 missing
	timestamp      int64 // 只有即時報價有
}

// JSON 對應 NextResponse.json(info)，用於直接回傳整筆報價的 API。
func (q *Quote) JSON() map[string]any {
	out := map[string]any{
		"found": true, "symbol": q.Symbol, "closingPrice": q.Price, "priceType": q.Type,
		"priceSource": q.Source, "dataDate": q.Date, "dataTime": q.Time,
	}
	if q.timestamp != 0 {
		out["timestamp"] = q.timestamp
	} else {
		out["openingPrice"], out["highestPrice"], out["lowestPrice"] = q.Open, q.High, q.Low
	}
	put(out, "name", q.name)
	put(out, "isRealtime", q.realtime)
	return out
}

func put(out map[string]any, key string, value any) {
	if value != (missing{}) {
		out[key] = value
	}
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
// 結果依 items 的順序排列，個別失敗（包括 panic）不影響其他項目。
// ctx 取消後不再開始新的一批，剩下的項目都是 ctx 的錯誤。
func FetchAll[T, R any](ctx context.Context, items []T, limit int, fetch func(context.Context, T) (R, error)) []Result[T, R] {
	out := make([]Result[T, R], len(items))
	limit = max(1, limit)
	for start := 0; start < len(items); start += limit {
		var wg sync.WaitGroup
		for i := start; i < min(start+limit, len(items)); i++ {
			out[i].Item = items[i]
			if out[i].Err = ctx.Err(); out[i].Err != nil {
				continue
			}
			wg.Go(func() {
				defer func() {
					if p := recover(); p != nil {
						out[i].Err = fmt.Errorf("查詢異常中止: %v", p)
					}
				}()
				out[i].Value, out[i].Err = fetch(ctx, items[i])
			})
		}
		wg.Wait()
	}
	return out
}

var (
	etfSymbol     = regexp.MustCompile(`^00\d{2,4}[A-Z]?$`)
	warrantSymbol = regexp.MustCompile(`^[A-Z0-9]{7,8}$`)
)

// InferStockType 對應 lib/twseFetchNext.ts 的 inferStockType，回傳 etf、warrant 或 stock。
// lib/twseFetch.ts 有同名但規則不同的函式，沒有程式使用，不移植。
func InferStockType(symbol string) string {
	symbol = textx.Trim(symbol)
	switch {
	case etfSymbol.MatchString(symbol):
		return "etf"
	case warrantSymbol.MatchString(symbol):
		return "warrant"
	}
	return "stock"
}
