package stockapi

import (
	"cmp"
	"context"
	"encoding/json/jsontext"
	"errors"
	"sync"
	"time"

	"github.com/cockroachdb/apd/v3"
	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/quotes"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// 持股清單的每日漲跌。清單只看 quotes 記在記憶體的報價，缺少的交給背景補查，下次讀取才會有。

const (
	dayQueue = 500              // 等待補查的檔數上限
	dayPause = 10 * time.Minute // 一個市場查詢失敗後，暫停多久
)

// dayGap 是補查兩檔台股之間的間隔。證交所會擋下太密集的查詢，連帶影響現價與定期定額。
var dayGap = 2 * time.Second

// dayQuotes 在背景逐檔補查昨收，同時只有一個在執行，整個程式共用一份。
type dayQuotes struct {
	d      *core.Deps
	quotes *quotes.Service

	mu      sync.Mutex
	running bool
	queue   []quotes.Symbol
	paused  map[bool]time.Time // 鍵值是不是美股，內容是暫停到什麼時候
}

func newDays(d *core.Deps) *dayQuotes {
	return core.Shared(d, func(d *core.Deps) *dayQuotes {
		return &dayQuotes{d: d, quotes: quotes.From(d), paused: map[bool]time.Time{}}
	})
}

// board 是讀取一次清單時，兩個市場現在的交易日。
type board struct {
	quotes *quotes.Service
	tw, us quotes.Session
}

func (q *dayQuotes) board() board {
	return board{q.quotes, q.quotes.TaiwanSession(), quotes.USSession(q.d.Now(), usOpen)}
}

func usOpen(day time.Time) bool {
	w := day.Weekday()
	return w != time.Saturday && w != time.Sunday && !usHoliday(day.Year(), day.Format(time.DateOnly))
}

// dayQuote 是一檔股票現價的日期與昨收。
type dayQuote struct {
	quotes.Day
	symbol   quotes.Symbol
	session  string // 這個市場最近的交易日，不知道時是帳本的今天。昨收知道時一定等於 Date
	delisted bool
	stale    bool // 可以再補查
}

func (b board) quote(s *object, market, today string) dayQuote {
	code, _ := s.values["symbol"].(string)
	price := number(s.values["current_price"])
	out, session := dayQuote{symbol: quotes.Symbol{US: market == stocks.US, Code: code}}, b.tw
	if out.symbol.US {
		session = b.us
	}
	out.session, out.delisted = cmp.Or(session.Latest, today), number(s.values["delisted"]) != 0
	if b.quotes == nil || code == "" || out.delisted || !(price > 0) {
		return out
	}
	out.Day = b.quotes.Day(out.symbol, price, session)
	out.stale = out.Previous == 0 && b.quotes.DayStale(out.symbol, session)
	return out
}

// dayPosition 是一檔股票在某個交易日的持股與買賣，金額是原幣。
type dayPosition struct {
	before, after apd.Decimal // 前一天收盤與當天收盤的持股
	bought, sold  apd.Decimal // 當天買進與賣出的金額，不含手續費與稅
	traded        bool
	unclear       bool // 當天有單價 0 的異動（配股、減資），或持股是負的，算不出賺賠
}

// positionOn 整理 trades 在 date 當天的持股。日期在 date 以後的交易和當天無關。
func positionOn(trades []stocks.Trade, date string) (p dayPosition, err error) {
	c := apd.MakeErrDecimal(money.Default)
	for _, t := range trades {
		if t.Date > date {
			continue
		}
		move, total := c.Add, &p.bought
		if t.Sell {
			move, total = c.Sub, &p.sold
		}
		move(&p.after, &p.after, t.Shares)
		if t.Date < date {
			move(&p.before, &p.before, t.Shares)
			continue
		}
		p.traded, p.unclear = true, p.unclear || t.Price.Sign() <= 0
		var amount apd.Decimal
		c.Add(total, total, c.Mul(&amount, t.Shares, t.Price))
	}
	p.unclear = p.unclear || p.before.Sign() < 0 || p.after.Sign() < 0
	return p, c.Err()
}

// dayMove 是一檔股票最近一個交易日的漲跌。
type dayMove struct {
	change, percent, previous float64 // 每股，原幣

	known         bool    // 算得出賺賠，而且有匯率可以換算台幣
	noRate        bool    // 知道漲跌，但沒有匯率
	gain, baseTWD float64 // 賺賠是台幣整數。base 是前一天的市值加上當天買進的金額，還沒取整
}

// newDayMove 計算每股漲跌，以及這一天真正的賺賠。沒有昨收時是 nil。
//
// 賺賠＝當天收盤的持股×現價＋賣出金額−前一天的持股×昨收−買進金額。也就是當天買進的從買價算起，
// 賣出的算到賣價，當沖兩個都是。
func newDayMove(p dayPosition, price, previous, fx float64, noRate bool) (*dayMove, error) {
	if !(previous > 0) {
		return nil, nil
	}
	c := apd.MakeErrDecimal(money.Default)
	var change, percent, gain, base, value apd.Decimal
	now, before, rate := decimal(price), decimal(previous), decimal(fx)
	c.Sub(&change, now, before)
	c.Mul(&percent, c.Quo(&percent, &change, before), apd.New(100, 0))
	c.Add(&base, c.Mul(&base, &p.before, before), &p.bought)
	c.Sub(&gain, c.Add(&gain, c.Mul(&value, &p.after, now), &p.sold), &base)
	c.Mul(&gain, &gain, rate)
	c.Mul(&base, &base, rate)
	if err := c.Err(); err != nil {
		return nil, err
	}
	return &dayMove{
		change: stocks.RoundPlaces(&change, 4), percent: stocks.RoundPlaces(&percent, 2), previous: previous,
		known: !p.unclear && !noRate, noRate: noRate, gain: stocks.RoundPlaces(&gain, 0), baseTWD: stocks.RoundPlaces(&base, 6),
	}, nil
}

// describeDay 接上一檔股票的欄位。不知道的一律是 null。
func describeDay(s *object, quote dayQuote, held holding) {
	var previous, change, percent, date, gain any
	if quote.Date != "" {
		date = quote.Date
	}
	if m := held.move; m != nil {
		previous, change, percent = store.JSNumber(m.previous), store.JSNumber(m.change), store.JSNumber(m.percent)
		if held.today && m.known {
			gain = store.JSNumber(m.gain)
		}
	}
	s.set("previousClose", previous)
	s.set("dayChange", change)
	s.set("dayChangePercent", percent)
	s.set("dayGainTwd", gain)
	s.set("quoteDate", date)
}

// dayTotal 加總當天的賺賠，只加知道的。
type dayTotal struct {
	twd, base     float64
	date          string // 兩個市場的日期可能不同，採用比較晚的
	known, absent int
	unrated       bool // 有一檔知道漲跌卻沒有匯率，合計就不知道
}

func (t *dayTotal) add(m *dayMove, date string) {
	if m == nil || !m.known {
		t.absent++
		t.unrated = t.unrated || m != nil && m.noRate
		return
	}
	t.known++
	t.twd += m.gain // 和市值相同，每一檔先取整再加總
	t.base += m.baseTWD
	t.date = max(t.date, date)
}

func (t *dayTotal) fill(s *summary) {
	null := jsontext.Value("null")
	s.DayChangeTWD, s.DayChangePercent, s.DayChangeComplete = null, null, t.absent == 0
	if t.known == 0 || t.unrated {
		return
	}
	s.DayChangeTWD, s.DayDate = store.JSNumber(t.twd), &t.date
	if t.base > 0 {
		s.DayChangePercent = store.JSNumber(money.JSRound(float64(t.twd/t.base)*10000) / 100)
	}
}

// rateMissing 和網頁 components/features/stocks/shared/model.ts 的 hasRate 相同：外幣的匯率不能用，或是 1。
// 沒有匯率時其他欄位為了相容仍用 1 換算，等於把美元當成台幣，不能放進新的合計。
func rateMissing(market string, fx float64) bool {
	return stocks.Currency(market) != "TWD" && (!(finite(fx) > 0) || fx == 1)
}

// realizedValue 是一檔已賣出損益的台幣金額，有賣過卻沒有匯率時是 null。
func (h holding) realizedValue() any {
	switch {
	case !h.noRate:
		return store.JSNumber(h.realizedTWD)
	case h.realized:
		return nil
	}
	return store.JSNumber(0)
}

// returnTotal 加總帳面、已賣出與股利。規則和網頁 model.ts 的 totalsOf 相同，
// 由 server/testdata/portfolio-totals.json 讓兩邊用同一組回應互相核對。
type returnTotal struct {
	book, realized, dividend     float64 // 每一檔都已經取整
	held, counted                int
	unknownRealized, unknownPaid bool
}

func (t *returnTotal) add(h holding) {
	if h.shares > 0 {
		t.held++
		if h.price > 0 && !h.noRate { // 沒有股價的不能當成賠光
			t.counted++
			t.book += h.profitTWD
		}
	}
	if h.noRate {
		t.unknownRealized, t.unknownPaid = t.unknownRealized || h.realized, t.unknownPaid || h.paid
		return
	}
	t.realized += h.realizedTWD
	t.dividend += h.dividendTWD
}

func (t *returnTotal) fill(s *summary) {
	null := jsontext.Value("null")
	s.BookTWD, s.RealizedTWD, s.TotalReturnTWD = null, null, null
	known := t.held == 0 || t.counted > 0
	if known {
		s.BookTWD = store.JSNumber(t.book)
	}
	if !t.unknownRealized {
		s.RealizedTWD = store.JSNumber(t.realized)
	}
	if known && !t.unknownRealized && !t.unknownPaid {
		s.TotalReturnTWD = store.JSNumber(t.book + t.realized + t.dividend)
	}
}

// realizedTWD 是一檔股票已賣出的損益。和損益頁相同，每一筆賣出換算後先取整再加總。
func realizedTWD(sells []stocks.SellEntry, fx *apd.Decimal) (float64, error) {
	sum := 0.0
	for _, s := range sells {
		var gain apd.Decimal
		if _, err := money.Default.Mul(&gain, s.RealizedPL, fx); err != nil {
			return 0, err
		}
		sum += stocks.RoundPlaces(&gain, 0)
	}
	return sum, nil
}

// want 把股票排進背景補查，立刻返回。pending 是有沒有還在等的，過幾秒再讀清單就會有結果。
// 股價的自動更新不是由 Go 執行時不補查。
func (q *dayQuotes) want(symbols []quotes.Symbol) (pending bool) {
	if len(symbols) == 0 || !config.GoRuns(q.d.Env, config.JobStockPrice) {
		return false
	}
	q.mu.Lock()
	defer q.mu.Unlock()
	now, waiting := q.d.Now(), map[quotes.Symbol]bool{}
	for _, s := range q.queue {
		waiting[s] = true
	}
	for _, s := range symbols {
		if !waiting[s] && len(q.queue) < dayQueue && !now.Before(q.paused[s.US]) {
			waiting[s] = true
			q.queue = append(q.queue, s)
		}
		pending = pending || waiting[s]
	}
	if len(q.queue) > 0 && !q.running {
		q.running = q.d.Tasks.Go("stock-day", q.next)
	}
	return pending && q.running
}

// next 補查一檔，再把下一檔交給新的背景工作。關機時不再接受新工作，不必等整批做完。
func (q *dayQuotes) next(ctx context.Context) error {
	defer q.continueLater(ctx)
	enabled, err := q.enabled(ctx)
	if err != nil || !enabled {
		q.drop(true)
		q.drop(false)
		return err
	}
	q.mu.Lock()
	if len(q.queue) == 0 {
		q.mu.Unlock()
		return nil
	}
	symbol := q.queue[0]
	q.queue = q.queue[1:]
	q.mu.Unlock()
	board := q.board()
	session := board.tw
	if symbol.US {
		session = board.us
	}
	if !q.quotes.DayStale(symbol, session) { // 排隊時已經有別人查過
		return nil
	}
	if err := q.quotes.RefreshDay(ctx, symbol); err != nil {
		q.drop(symbol.US)
		q.d.Log.Warn("昨收補查失敗，暫停一段時間", "us", symbol.US, "symbol", symbol.Code, "err", err)
	}
	return nil
}

func (q *dayQuotes) continueLater(ctx context.Context) {
	q.mu.Lock()
	left, us := len(q.queue), len(q.queue) > 0 && q.queue[0].US
	q.mu.Unlock()
	if left > 0 && !us {
		timer := time.NewTimer(dayGap)
		defer timer.Stop()
		select {
		case <-timer.C:
		case <-ctx.Done():
		}
	}
	q.mu.Lock()
	defer q.mu.Unlock()
	q.running = len(q.queue) > 0 && q.d.Tasks.Go("stock-day", q.next)
}

// drop 清掉一個市場的排隊，並暫停一段時間。
func (q *dayQuotes) drop(us bool) {
	q.mu.Lock()
	defer q.mu.Unlock()
	kept := q.queue[:0]
	for _, s := range q.queue {
		if s.US != us {
			kept = append(kept, s)
		}
	}
	q.queue, q.paused[us] = kept, q.d.Now().Add(dayPause)
}

// enabled 是管理員有沒有開啟股價自動更新。關閉時也不補查。
func (q *dayQuotes) enabled(ctx context.Context) (bool, error) {
	row, err := dbq.New(q.d.Store.Pool).QuotesSchedule(ctx)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	return err == nil && (row.StockAutoUpdateEnabled == nil || *row.StockAutoUpdateEnabled != 0), err
}
