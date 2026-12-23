package reports

import (
	"context"
	"fmt"
	"slices"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/quotes"
)

// monthClose 是一檔股票的一個月份，month 是 YYYY-MM。
type monthClose struct{ symbol, month string }

// loadClosePrices 對應 getMonthClosePrices，取得台股在各月份最後一個交易日的收盤價。
//
// 先讀資料庫的共用快取，沒有的才向證交所、櫃買中心查詢並存進快取。查不到的不會出現在結果裡，
// 呼叫端改用目前股價。這裡會對外連線，不能在資料庫交易裡呼叫。
func loadClosePrices(ctx context.Context, d *core.Deps, symbols, months []string) (map[monthClose]float64, error) {
	slices.Sort(symbols)
	symbols = slices.DeleteFunc(slices.Compact(symbols), func(s string) bool { return s == "" })
	prices := map[monthClose]float64{}
	if len(symbols) == 0 || len(months) == 0 {
		return prices, nil
	}
	rows, err := dbq.New(d.Store.Pool).ReportsClosePrices(ctx, dbq.ReportsClosePricesParams{Symbols: symbols, YearMonths: months})
	if err != nil {
		return nil, err
	}
	for _, r := range rows {
		prices[monthClose{r.Symbol, r.YearMonth}] = r.ClosePrice
	}
	var misses []monthClose
	for _, symbol := range symbols {
		for _, month := range months {
			if _, ok := prices[monthClose{symbol, month}]; !ok {
				misses = append(misses, monthClose{symbol, month})
			}
		}
	}
	for _, r := range quotes.FetchAll(ctx, misses, quotes.DefaultLimit, func(ctx context.Context, m monthClose) (float64, error) {
		return fetchClosePrice(ctx, d, m)
	}) {
		if r.Err != nil { // 和 Node 相同，存不進快取的這次也改用目前股價
			d.Log.Warn("月結收盤價補抓失敗", "symbol", r.Item.symbol, "month", r.Item.month, "err", r.Err)
		} else if r.Value > 0 {
			prices[r.Item] = r.Value
		}
	}
	return prices, ctx.Err()
}

// fetchClosePrice 對應 fetchMonthClosePrice，查不到時回傳 0。
func fetchClosePrice(ctx context.Context, d *core.Deps, m monthClose) (float64, error) {
	last, err := time.Parse(time.DateOnly, LastDate(m.month))
	if err != nil {
		return 0, fmt.Errorf("月份 %q: %w", m.month, err)
	}
	service, ymd := quotes.From(d), last.Format("20060102")
	q := service.TWSEStockDay(ctx, m.symbol, ymd)
	if q == nil || !(q.Price > 0) {
		q = service.TPExStockDay(ctx, m.symbol, ymd)
	}
	if q == nil || !(q.Price > 0) {
		return 0, nil
	}
	err = dbq.New(d.Store.Pool).ReportsSaveClosePrice(ctx, dbq.ReportsSaveClosePriceParams{
		Symbol: m.symbol, YearMonth: m.month, ClosePrice: q.Price, CloseDate: q.Date, UpdatedAt: d.NowMS(),
	})
	if err != nil {
		return 0, err
	}
	return q.Price, nil
}
