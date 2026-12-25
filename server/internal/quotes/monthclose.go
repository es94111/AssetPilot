package quotes

import (
	"context"
	"fmt"
	"slices"
	"sync"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

const (
	closeRetry = 10 * time.Minute // 查不到的隔多久才再查一次
	maxCloses  = 20000            // 排隊與查不到的紀錄各最多幾筆
)

// MonthClose 是一檔股票的一個月份。Symbol 是 stock_month_close_prices 的 symbol，見 stocks.CloseKey；Month 是 YYYY-MM。
type MonthClose struct{ Symbol, Month string }

// LoadMonthCloses 讀出已經存好的月底收盤價，沒有的不會出現在結果裡。
// 年度月表與總資產走勢都從這裡讀，同一個月底才會是同一個金額。不對外連線。
func LoadMonthCloses(ctx context.Context, db dbq.DBTX, symbols, months []string) (map[MonthClose]float64, error) {
	prices := map[MonthClose]float64{}
	if len(symbols) == 0 || len(months) == 0 {
		return prices, nil
	}
	rows, err := dbq.New(db).ReportsClosePrices(ctx, dbq.ReportsClosePricesParams{Symbols: symbols, YearMonths: months})
	for _, r := range rows {
		prices[MonthClose{r.Symbol, r.YearMonth}] = r.ClosePrice
	}
	return prices, err
}

// MonthCloses 在背景補抓台股的月底收盤價。整個程式共用一份，所以不管幾個人在等，
// 同一筆只查一次，全部加起來也最多同時查 DefaultLimit 筆。
type MonthCloses struct {
	d      *core.Deps
	quotes *Service
	missed *httpapi.TTLMap[MonthClose, bool] // 最近查不到的，沒有這份紀錄時畫面會一直重查

	mu      sync.Mutex
	queue   []MonthClose
	waiting map[MonthClose]chan struct{} // 排隊中或正在查的，查完時關閉
	running bool
}

// MonthClosesFrom 取得共用的補抓佇列。
func MonthClosesFrom(d *core.Deps) *MonthCloses {
	return core.Shared(d, func(d *core.Deps) *MonthCloses {
		return &MonthCloses{
			d: d, quotes: From(d), waiting: map[MonthClose]chan struct{}{},
			missed: httpapi.NewTTLMap[MonthClose, bool](closeRetry, maxCloses, d.Now),
		}
	})
}

// Fetch 把還沒有的收盤價排進背景補抓，最多等 limit，抓到的存進資料表。
// 時間到了還沒抓完時 pending 是 true。等待的人離開不影響補抓，下次打開就有了。
//
// 會對外連線，不能在資料庫交易裡呼叫。
func (m *MonthCloses) Fetch(ctx context.Context, items []MonthClose, limit time.Duration) (pending bool, err error) {
	timeout := time.NewTimer(limit)
	defer timeout.Stop()
	for _, done := range m.enqueue(items) {
		select {
		case <-done:
		case <-timeout.C:
			return true, nil
		case <-ctx.Done():
			return true, ctx.Err()
		}
	}
	return false, nil
}

func (m *MonthCloses) enqueue(items []MonthClose) []chan struct{} {
	m.mu.Lock()
	defer m.mu.Unlock()
	var waits []chan struct{}
	for _, item := range items {
		done := m.waiting[item]
		if done == nil {
			if _, missed := m.missed.Get(item); missed || len(m.queue) >= maxCloses {
				continue
			}
			done = make(chan struct{})
			m.waiting[item] = done
			m.queue = append(m.queue, item)
		}
		waits = append(waits, done)
	}
	if !m.running {
		m.start()
	}
	return waits
}

// start 要先拿到 mu。關機時不再接受新工作，放棄排隊的，等待的人才不會等到時間上限。
func (m *MonthCloses) start() {
	m.running = len(m.queue) > 0 && m.d.Tasks.Go("month-close", m.next)
	if !m.running {
		m.finish(m.queue)
		m.queue = nil
	}
}

func (m *MonthCloses) finish(items []MonthClose) {
	for _, item := range items {
		if done := m.waiting[item]; done != nil {
			close(done)
			delete(m.waiting, item)
		}
	}
}

// next 查一批，再把下一批交給新的背景工作，關機時就不必等整個佇列做完。
func (m *MonthCloses) next(ctx context.Context) error {
	m.mu.Lock()
	n := min(len(m.queue), DefaultLimit)
	batch := slices.Clone(m.queue[:n])
	m.queue = m.queue[n:]
	m.mu.Unlock()
	defer func() {
		m.mu.Lock()
		defer m.mu.Unlock()
		m.finish(batch)
		m.start()
	}()
	for _, r := range FetchAll(ctx, batch, DefaultLimit, m.fetch) {
		if r.Err != nil {
			m.d.Log.Warn("月結收盤價補抓失敗", "symbol", r.Item.Symbol, "month", r.Item.Month, "err", r.Err)
		}
		if r.Err != nil || !r.Value {
			m.missed.Set(r.Item, true)
		}
	}
	return nil
}

// fetch 對應 fetchMonthClosePrice：先查證交所再查櫃買，取得當月最後一個交易日的收盤價。查不到時是 false。
func (m *MonthCloses) fetch(ctx context.Context, item MonthClose) (bool, error) {
	first, err := time.Parse("2006-01", item.Month)
	if err != nil {
		return false, fmt.Errorf("月份 %q: %w", item.Month, err)
	}
	ymd := first.AddDate(0, 1, -1).Format("20060102")
	q := m.quotes.TWSEStockDay(ctx, item.Symbol, ymd)
	if q == nil || !(q.Price > 0) {
		q = m.quotes.TPExStockDay(ctx, item.Symbol, ymd)
	}
	if q == nil || !(q.Price > 0) {
		return false, nil
	}
	return true, dbq.New(m.d.Store.Pool).ReportsSaveClosePrice(ctx, dbq.ReportsSaveClosePriceParams{
		Symbol: item.Symbol, YearMonth: item.Month, ClosePrice: q.Price, CloseDate: q.Date, UpdatedAt: m.d.NowMS(),
	})
}
