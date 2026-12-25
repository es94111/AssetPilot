package quotes

import (
	"context"
	"errors"
	"math"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/upstream"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// 這個檔案計算「現價是哪一天的、前一個交易日收盤多少」。資料庫只有現價，沒有日期，所以更新股價時順便記在記憶體，
// 重新啟動後由 RefreshDay 補查。算錯比沒有更糟，任何一項核對不過都當成不知道。
//
// 台股即時報價的「昨收」不能直接採用。除息日它是參考價，不是前一天的收盤價；只有現金增資的除權日又是收盤價。
// 全部行情清單在除權息日的漲跌固定是 0，和平盤分不出來。所以一律用個股日成交資訊核對，那裡除權息日寫成 X0.00 或「除權」。

const (
	maxDays       = 5000             // 記住幾檔股票
	maxSightings  = 8                // 每檔記住最近幾次報價。資料庫的現價可能是前幾次查到的
	dayRetry      = 30 * time.Minute // 查完仍然不知道，例如停牌
	dayRetryError = 10 * time.Minute // 查詢失敗
	usWindow      = 10               // 美股往前查幾天的收盤價
)

var newYork = func() *time.Location {
	loc, err := usertime.Location("America/New_York")
	if err != nil {
		panic(err) // 內嵌的時區資料一定有紐約
	}
	return loc
}()

var taipei = time.FixedZone("Asia/Taipei", 8*60*60)

// Session 是一個市場最近的交易日，和它的前一個交易日。不知道時是空字串。
type Session struct{ Latest, Prior string }

// Day 是一檔股票現價的日期與昨收。
type Day struct {
	Date     string  // 現價是哪一個交易日的，不知道時是空字串
	Previous float64 // 前一個交易日的收盤價，不能確定時是 0
}

// Symbol 是一檔股票。US 是 false 時是台股。
type Symbol struct {
	US   bool
	Code string
}

func (s Symbol) normalized() Symbol {
	if s.US {
		return Symbol{true, yahooSymbol(s.Code)}
	}
	return Symbol{false, textx.Upper(textx.Trim(s.Code))}
}

// sighting 是一次有成交的報價。
type sighting struct {
	date             string
	price, reference float64 // reference 是台股的昨收或參考價，0 代表不能用來核對
}

// bar 是一個交易日的收盤價。previous 是資料來源認定的前一個收盤價，除權息或分割的日子是 0。
type bar struct {
	date            string
	close, previous float64
}

type dayRecord struct {
	seen    []sighting
	bars    []bar
	barsDay string // 哪一天查的，以市場當地的日期計
	retryAt time.Time
	used    time.Time
}

type dayMemory struct {
	mu      sync.Mutex
	records map[Symbol]*dayRecord
	// 台股即時報價裡最新的交易日，與看到的時間。
	seenDay string
	seenAt  time.Time
	// 台股大盤有開市的日子，與查詢的日期。
	open    []string
	openDay string
}

// record 要在上鎖後呼叫。滿了就移除最久沒有用到的一檔。
func (m *dayMemory) record(key Symbol, now time.Time) *dayRecord {
	r := m.records[key]
	if r == nil {
		if m.records == nil {
			m.records = map[Symbol]*dayRecord{}
		}
		if len(m.records) >= maxDays {
			var oldest Symbol
			var at time.Time
			for k, v := range m.records {
				if at.IsZero() || v.used.Before(at) {
					oldest, at = k, v.used
				}
			}
			delete(m.records, oldest)
		}
		r = &dayRecord{}
		m.records[key] = r
	}
	r.used = now
	return r
}

func (r *dayRecord) saw(s sighting) {
	r.seen = slices.DeleteFunc(r.seen, func(old sighting) bool { return old.date == s.date && old.price == s.price })
	r.seen = append(r.seen, s)
	if len(r.seen) > maxSightings {
		r.seen = slices.Delete(r.seen, 0, len(r.seen)-maxSightings)
	}
}

func (r *dayRecord) bar(date string) (bar, bool) {
	i := slices.IndexFunc(r.bars, func(b bar) bool { return b.date == date })
	if i < 0 {
		return bar{}, false
	}
	return r.bars[i], true
}

// samePrice 容許浮點數與來源的單精度誤差，遠小於任何一檔的最小跳動單位。
func samePrice(a, b float64) bool { return a > 0 && b > 0 && math.Abs(a-b) <= 1e-7*max(a, b) }

// Day 只看記憶體，不對外連線。session 是這個市場現在的交易日，台股用 TaiwanSession。
//
// 現價要和查到過的報價相同才知道是哪一天的，使用者自己填的價格因此不會算出漲跌。
// 不是最近一個交易日的現價（還沒更新、停牌）只有日期，沒有昨收。
func (s *Service) Day(symbol Symbol, price float64, session Session) Day {
	symbol = symbol.normalized()
	s.days.mu.Lock()
	defer s.days.mu.Unlock()
	r := s.days.records[symbol]
	if r == nil || !(price > 0) {
		return Day{}
	}
	r.used = s.d.Now()
	var out Day
	reference := 0.0
	for _, q := range r.seen {
		if q.date >= out.Date && samePrice(q.price, price) {
			out.Date, reference = q.date, q.reference
		}
	}
	for _, b := range r.bars {
		if b.date > out.Date && samePrice(b.close, price) {
			out.Date = b.date
		}
	}
	// 收盤價要在那一天以後查的，前一個交易日才一定在裡面。
	if out.Date == "" || out.Date != session.Latest || session.Prior == "" || r.barsDay < out.Date {
		return out
	}
	prior, ok := r.bar(session.Prior)
	if !ok { // 前一個交易日停牌，或剛上市
		return out
	}
	if b, published := r.bar(out.Date); published {
		reference = b.previous // 當天的日成交資訊會標示除權息，比即時報價可靠
	}
	if samePrice(reference, prior.close) {
		out.Previous = prior.close
	}
	return out
}

// DayStale 是要不要用 RefreshDay 補查。剛查過的要等一段時間才會再是 true。
func (s *Service) DayStale(symbol Symbol, session Session) bool {
	symbol = symbol.normalized()
	s.days.mu.Lock()
	defer s.days.mu.Unlock()
	r := s.days.records[symbol]
	if r == nil {
		return true
	}
	if s.d.Now().Before(r.retryAt) {
		return false
	}
	if session.Latest == "" || session.Prior == "" || r.barsDay < session.Latest {
		return true
	}
	if symbol.US { // 剛開盤時可能還沒有當天的資料，要靠它才知道有沒有除息
		_, ok := r.bar(session.Latest)
		return !ok
	}
	return !r.covers(session.Latest)
}

// covers 是台股有沒有這一天的收盤價或即時報價，其中一個就夠。
func (r *dayRecord) covers(date string) bool {
	_, ok := r.bar(date)
	return ok || slices.ContainsFunc(r.seen, func(q sighting) bool { return q.date == date })
}

// TaiwanSession 是台股現在最近的交易日，只看記憶體。
//
// 休市日（包含颱風假）無法事先知道，所以要有「最近一個平日開盤以後」看到的報價，
// 或在那之後的日期查到的開市日，才能確定中間沒有漏掉一個交易日。
func (s *Service) TaiwanSession() Session {
	now := s.d.Now().In(taipei)
	s.days.mu.Lock()
	defer s.days.mu.Unlock()
	return s.days.session(now)
}

func (m *dayMemory) session(now time.Time) Session {
	opened := time.Date(now.Year(), now.Month(), now.Day(), 9, 0, 0, 0, taipei)
	for opened.After(now) || opened.Weekday() == time.Saturday || opened.Weekday() == time.Sunday {
		opened = opened.AddDate(0, 0, -1)
	}
	var out Session
	seen := m.seenDay != "" && !m.seenAt.Before(opened)
	if !seen && m.openDay <= opened.Format(time.DateOnly) {
		return out
	}
	if seen {
		out.Latest = m.seenDay
	}
	if n := len(m.open); n > 0 {
		out.Latest = max(out.Latest, m.open[n-1])
	}
	if out.Latest == "" || m.openDay < out.Latest {
		return out
	}
	i, _ := slices.BinarySearch(m.open, out.Latest)
	if i > 0 {
		out.Prior = m.open[i-1]
	}
	return out
}

// sawTaiwan 記下即時報價。開盤以前看到的今天不算，那時還沒有成交，價格是試算的。
func (s *Service) sawTaiwan(q *Quote, info any, now time.Time) {
	now = now.In(taipei)
	today, date := now.Format(time.DateOnly), strings.ReplaceAll(q.Date, "/", "-")
	if !usertime.ValidDate(date) || date > today || date == today && now.Hour() < 9 {
		return
	}
	s.days.mu.Lock()
	defer s.days.mu.Unlock()
	if date >= s.days.seenDay {
		s.days.seenDay, s.days.seenAt = date, now
	}
	r := s.days.record(Symbol{false, q.Symbol}.normalized(), now)
	if q.Realtime && q.Price > 0 && at(info, "ts") != "1" { // ts 是 1 代表試算
		r.saw(sighting{date, q.Price, reference(info)})
	}
}

// reference 是即時報價的昨收。漲跌停的中間值和它不同時代表當天除權，回傳 0。
func reference(info any) float64 {
	y, up, down := price(at(info, "y")), price(at(info, "u")), price(at(info, "w"))
	if up <= 0 || up >= 9999 || down <= 0.01 { // 沒有漲跌幅限制，例如國外成分的 ETF
		return y
	}
	if math.Abs((up+down)/2-y) > tick(up)/2+1e-6 {
		return 0
	}
	return y
}

// tick 是股票的升降單位。ETF 的比較小，用股票的只會比較寬鬆。
func tick(price float64) float64 {
	switch {
	case price < 10:
		return 0.01
	case price < 50:
		return 0.05
	case price < 100:
		return 0.1
	case price < 500:
		return 0.5
	case price < 1000:
		return 1
	}
	return 5
}

// sawUS 記下美股報價的日期。幣別不是美元的不能和現價放在一起算。
func (s *Service) sawUS(payload any, symbol string, price float64) {
	result := chart(payload)
	seconds := jsin.Number(at(result, "meta", "regularMarketTime"))
	if at(result, "meta", "currency") != "USD" || !(price > 0) || !(seconds > 0) {
		return
	}
	now := s.d.Now()
	date := unixTime(seconds).Format(time.DateOnly)
	if date > now.In(newYork).Format(time.DateOnly) {
		return
	}
	s.days.mu.Lock()
	defer s.days.mu.Unlock()
	s.days.record(Symbol{true, symbol}.normalized(), now).saw(sighting{date: date, price: price})
}

func unixTime(seconds float64) time.Time { return time.Unix(int64(seconds), 0).In(newYork) }

// RefreshDay 補查一檔股票的交易日與前幾天的收盤價，會對外連線，在背景呼叫。
// 失敗時回傳錯誤，呼叫端應該暫停一段時間，不要接著查同一個市場的其他股票。
func (s *Service) RefreshDay(ctx context.Context, symbol Symbol) error {
	symbol = symbol.normalized()
	refresh := s.refreshTaiwan
	if symbol.US {
		refresh = s.refreshUS
	}
	bars, day, err := refresh(ctx, symbol.Code)
	if status, ok := errors.AsType[upstream.StatusError](err); ok && status == 404 {
		err = nil // 沒有這個代號，不是服務有問題
	}
	s.days.mu.Lock()
	defer s.days.mu.Unlock()
	now := s.d.Now()
	r := s.days.record(symbol, now)
	r.retryAt = now.Add(dayRetry)
	switch {
	case err != nil:
		r.retryAt = now.Add(dayRetryError)
	case len(bars) > 0:
		r.bars, r.barsDay = bars, day
	}
	return err
}

func (s *Service) refreshTaiwan(ctx context.Context, symbol string) ([]bar, string, error) {
	now := s.d.Now().In(taipei)
	today := now.Format(time.DateOnly)
	months := []string{today[:7]}
	open, err := s.openDays(ctx, today[:7])
	if err == nil && len(open) < 2 { // 月初要接上個月，才有前一個交易日
		last := now.AddDate(0, 0, -now.Day()).Format("2006-01")
		var before []string
		before, err = s.openDays(ctx, last)
		months, open = []string{last, today[:7]}, slices.Concat(before, open)
	}
	if err != nil {
		return nil, "", err
	}
	s.days.mu.Lock()
	s.days.open, s.days.openDay = open, today
	session := s.days.session(now)
	r := s.days.records[Symbol{false, symbol}]
	seen := session.Latest != "" && r != nil && r.covers(session.Latest)
	s.days.mu.Unlock()
	if !seen {
		s.Realtime(ctx, symbol) // 結果由 sawTaiwan 記下
	}
	var candles []Candle
	for _, month := range months {
		rows, err := s.month(ctx, symbol, month)
		if err != nil {
			return nil, "", err
		}
		candles = append(candles, rows...)
	}
	bars := make([]bar, len(candles))
	for i, c := range candles {
		bars[i] = bar{date: c.Date, close: c.Close}
		if c.changed {
			bars[i].previous = c.Close - c.change
		}
	}
	return bars, today, nil
}

func (s *Service) refreshUS(ctx context.Context, symbol string) ([]bar, string, error) {
	now := s.d.Now().In(newYork)
	today := now.Format(time.DateOnly)
	payload, err := s.yahooRange(ctx, symbol, now.AddDate(0, 0, -usWindow).Format(time.DateOnly), today, "&events=div%2Csplits")
	if err != nil || at(chart(payload), "meta", "currency") != "USD" {
		return nil, "", err
	}
	return parseBars(payload), today, nil
}

// parseBars 讀取美股每天的收盤價。除息與分割的日子沒有 previous。
func parseBars(payload any) []bar {
	events := map[string]bool{}
	for _, kind := range []string{"dividends", "splits"} {
		found, _ := at(chart(payload), "events", kind).(map[string]any)
		for _, event := range found {
			if seconds := positive(at(event, "date")); seconds > 0 {
				events[unixTime(seconds).Format(time.DateOnly)] = true
			}
		}
	}
	var bars []bar
	for _, p := range parseCloses(payload) {
		b := bar{date: p.Date, close: single(p.Close)}
		if n := len(bars); n > 0 && !events[b.date] {
			b.previous = bars[n-1].close
		}
		bars = append(bars, b)
	}
	return bars
}

// single 還原單精度的股價：Yahoo 把 342.43 寫成 342.42999267578125。
func single(x float64) float64 {
	if float64(float32(x)) != x {
		return x
	}
	short, _ := strconv.ParseFloat(strconv.FormatFloat(x, 'g', -1, 32), 64)
	return short
}

var signed = regexp.MustCompile(`^[+-]?\d+(\.\d+)?$`)

// parseChange 讀取日成交資訊的漲跌。除權息日寫成 X0.00、除權、除息等，ok 是 false。
func parseChange(v any) (change float64, ok bool) {
	text, _ := v.(string)
	text = strings.ReplaceAll(jsin.Trim(text), ",", "")
	if !signed.MatchString(text) {
		return 0, false
	}
	change, err := strconv.ParseFloat(text, 64)
	return change, err == nil
}

// USSession 由最近的交易日往前找出 Session。open 判斷 YYYY-MM-DD 有沒有開市。
func USSession(now time.Time, open func(day time.Time) bool) Session {
	at := now.In(newYork)
	if at.Hour()*60+at.Minute() < 9*60+30 {
		at = at.AddDate(0, 0, -1)
	}
	back := func() string {
		for !open(at) {
			at = at.AddDate(0, 0, -1)
		}
		day := at.Format(time.DateOnly)
		at = at.AddDate(0, 0, -1)
		return day
	}
	return Session{Latest: back(), Prior: back()}
}
