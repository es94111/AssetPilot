package dividends

import (
	"context"
	"errors"
	"net/http"
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/quotes"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/store"
)

const (
	listGap     = 2 * time.Second        // 每查一年停一下，避免被證交所封鎖
	detailGap   = 500 * time.Millisecond // 每筆明細之前
	syncTimeout = 10 * time.Minute
)

type syncBody struct {
	Synced  int      `json:"synced"`
	Skipped int      `json:"skipped"`
	Errors  []string `json:"errors"`
	Message string   `json:"message,omitempty"`
}

// sync 分成三段：讀取持股、對外查詢、上鎖後寫入。查詢要好幾秒到好幾分鐘，
// 不能佔住交易或鎖，所以上鎖後會用當時的資料重新判斷一次才寫入。
func (h handlers) sync(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	var year int
	if v := query(r).Get("year"); v != "" {
		n := parseInt(v)
		if !(n >= 2010 && n <= 2099) {
			return nil, badRequest("year 參數必須為 2010-2099")
		}
		year = int(n)
	}
	// 使用者等不及離開後仍要做完，和 Node 相同。
	ctx, cancel := context.WithTimeout(context.WithoutCancel(r.Context()), syncTimeout)
	defer cancel()
	var held *holdings
	err := h.d.Store.ReadSnapshot(ctx, func(tx pgx.Tx) (err error) {
		held, err = loadHoldings(ctx, tx, id.OwnerID)
		return err
	})
	if err != nil {
		return nil, err
	}
	out := syncBody{Errors: []string{}}
	if held.stocks == 0 {
		return httpapi.JSON(http.StatusOK, out)
	}
	if len(held.keys) == 0 {
		out.Message = "尚無交易紀錄"
		return httpapi.JSON(http.StatusOK, out)
	}
	s := From(h.d)
	events, failed, err := s.events(ctx, held, year)
	if err != nil {
		return nil, err
	}
	if out, err = s.save(ctx, id.OwnerID, held, events); err != nil {
		return nil, err
	}
	out.Errors = append(failed, out.Errors...)
	out.Errors = out.Errors[:min(10, len(out.Errors))]
	return httpapi.JSON(http.StatusOK, out)
}

type (
	period  struct{ start, end string } // end 是空字串代表還持有
	holding struct {
		stockID, market, symbol string
		trades                  []dbq.StockTradesHistoryRow
		periods                 []period
	}
)

// holdings 是同步要用到的所有資料。
type holdings struct {
	stocks    int  // 股票總數，包含沒有交易的
	hasTaiwan bool // 有任何一檔台股
	keys      []string
	byKey     map[string]*holding // 鍵值是 stocks.MarketKey，只有曾經持有的股票
	recorded  map[string][]record // 每檔股票已經有的股利，依日期排序
}

func loadHoldings(ctx context.Context, tx pgx.Tx, ownerID string) (*holdings, error) {
	q := dbq.New(tx)
	list, err := q.StockTradesStocks(ctx, ownerID)
	if err != nil {
		return nil, err
	}
	trades, err := q.StockTradesHistory(ctx, dbq.StockTradesHistoryParams{UserID: ownerID})
	if err != nil {
		return nil, err
	}
	dividends, err := q.DividendsRecorded(ctx, ownerID)
	if err != nil {
		return nil, err
	}
	byStock := map[string][]dbq.StockTradesHistoryRow{}
	for _, t := range trades {
		byStock[t.StockID] = append(byStock[t.StockID], t)
	}
	out := &holdings{stocks: len(list), byKey: map[string]*holding{}, recorded: map[string][]record{}}
	for _, d := range dividends {
		out.recorded[d.StockID] = append(out.recorded[d.StockID], record{d.Date, value(d.Note), value(d.CashDividend), value(d.StockDividendShares)})
	}
	for _, s := range list {
		h := &holding{stockID: s.ID, market: stocks.NormalizeMarket(value(s.Market)), symbol: s.Symbol, trades: byStock[s.ID]}
		out.hasTaiwan = out.hasTaiwan || h.market == stocks.TW
		if h.periods = periods(h.trades); len(h.periods) == 0 {
			continue
		}
		key := stocks.MarketKey(h.market, h.symbol)
		if out.byKey[key] == nil {
			out.keys = append(out.keys, key)
		}
		out.byKey[key] = h // 同一個代號有兩檔時，Node 也是採用後面那一檔
	}
	return out, nil
}

// periods 找出曾經持有的期間。股數和 Node 一樣用浮點數累計。
func periods(trades []dbq.StockTradesHistoryRow) (out []period) {
	shares, start := 0.0, ""
	for _, t := range trades {
		if t.Type == "buy" {
			if shares == 0 {
				start = t.Date
			}
			shares += t.Shares
			continue
		}
		if shares -= t.Shares; shares <= 0 {
			if start != "" {
				out = append(out, period{start, t.Date})
			}
			shares, start = 0, ""
		}
	}
	if shares > 0 && start != "" {
		out = append(out, period{start, ""})
	}
	return out
}

// sharesBefore 對應 calcSharesBefore。最後買進日是除權息日的前一個交易日，
// 所以除權息日當天的買賣都不影響這次領多少。given 是這次同步剛配到、還不在 trades 裡的股票。
func (h *holding) sharesBefore(exDate string, given []dbq.StockTradesHistoryRow) float64 {
	shares := 0.0
	for _, list := range [][]dbq.StockTradesHistoryRow{h.trades, given} {
		for _, t := range list {
			switch {
			case t.Date >= exDate:
			case t.Type == "buy":
				shares += t.Shares
			default:
				shares -= t.Shares
			}
		}
	}
	return shares
}

// events 向證交所與 Yahoo 查詢這些股票的除權息，並去除重複。year 是 0 時從第一次買進的年度開始。
// 證交所某一年查不到時寫進 failed，其他來源照常；Yahoo 失敗則整次同步失敗，都和 Node 相同。
func (s *Service) events(ctx context.Context, held *holdings, year int) (_ []event, failed []string, _ error) {
	today := s.d.Now().Local().Format(time.DateOnly) // Node 用伺服器所在時區的日期
	thisYear, _ := strconv.Atoi(today[:4])
	first, last := year, year
	if year == 0 {
		first, last = thisYear, thisYear
		for _, key := range held.keys {
			for _, p := range held.byKey[key].periods {
				if n := parseInt(p.start[:min(4, len(p.start))]); held.byKey[key].market == stocks.TW && n < float64(first) {
					first = int(n)
				}
			}
		}
	}
	var all []event
	if held.hasTaiwan {
		for y := first; y <= last; y++ {
			end := strconv.Itoa(y) + "1231"
			if y == last { // 指定過去的年度時也是查到今天，和 Node 相同
				end = strings.ReplaceAll(today, "-", "")
			}
			list, err := s.list(ctx, strconv.Itoa(y)+"0101", end)
			if err != nil { // 少了這一年的配股，之後年度的股數就算不出來，等下次一起同步
				s.warn("證交所除權息清單查詢失敗", err)
				since := ""
				if y < last {
					since = "起"
				}
				failed = append(failed, "台股 "+strconv.Itoa(y)+" 年"+since+"的除權息清單查詢失敗，請稍後再同步")
				break
			}
			all = append(all, list...)
			if y < last {
				if err := s.wait(ctx, listGap); err != nil {
					return nil, nil, err
				}
			}
		}
	}
	for _, key := range held.keys {
		h := held.byKey[key]
		if h.market != stocks.US {
			continue
		}
		from, to := h.periods[0].start, today
		if year != 0 {
			from = strconv.Itoa(year) + "-01-01"
			if year != thisYear {
				to = strconv.Itoa(year) + "-12-31"
			}
		}
		paid, err := quotes.From(s.d).USDividends(ctx, h.symbol, from, to)
		if err != nil {
			s.warn("美股配息查詢失敗", err)
			return nil, nil, httpapi.Reject(http.StatusInternalServerError, "同步失敗："+err.Error())
		}
		for _, d := range paid {
			all = append(all, event{market: stocks.US, symbol: h.symbol, date: d.Date, perShare: d.AmountPerShare, kind: "息",
				key: "US:" + h.symbol + ":" + d.Date})
		}
	}
	seen := map[string]bool{}
	return slices.DeleteFunc(all, func(e event) bool {
		key := e.key
		if key == "" {
			key = e.market + ":" + e.symbol + "," + e.date
		}
		if held.byKey[stocks.MarketKey(e.market, e.symbol)] == nil || seen[key] {
			return true
		}
		seen[key] = true
		return false
	}), failed, nil
}

// errDetailMissing 代表上鎖後的資料和查詢時不同，需要還沒查過的明細。
var errDetailMissing = errors.New("需要先查詢除權明細")

// save 查好需要的明細，再上鎖寫入。寫入時才發現還缺明細，就放掉鎖查完再重來，
// 每次至少多查一筆，所以一定會結束。
func (s *Service) save(ctx context.Context, ownerID string, held *holdings, events []event) (syncBody, error) {
	details := map[event]*detail{}
	fetch := func(e event) (*detail, error) {
		if d, ok := details[e]; ok {
			return d, nil
		}
		if err := s.wait(ctx, detailGap); err != nil {
			return nil, err
		}
		details[e] = s.detail(ctx, e.symbol, strings.ReplaceAll(e.date, "-", ""))
		return details[e], nil
	}
	known := func(e event) (*detail, error) {
		if d, ok := details[e]; ok {
			return d, nil
		}
		return nil, errDetailMissing
	}
	for {
		if _, err := held.plan(events, fetch, func(Record) error { return nil }); err != nil {
			return syncBody{}, err
		}
		var out syncBody
		err := s.d.Store.InTx(ctx, func(tx pgx.Tx) (err error) {
			for _, name := range []string{"accounts", "stocks"} {
				if err := store.LockOwner(ctx, tx, name, ownerID); err != nil {
					return err
				}
			}
			if held, err = loadHoldings(ctx, tx, ownerID); err != nil {
				return err
			}
			clock := NewClock(s.d.NowMS)
			out, err = held.plan(events, known, func(r Record) error {
				account, err := LastBuyAccount(ctx, tx, ownerID, r.StockID)
				if err != nil {
					return err
				}
				if account != "" {
					r.AccountID, r.StockBuy.AccountID = &account, &account
				}
				_, err = Insert(ctx, tx, ownerID, r, clock)
				return err
			})
			return err
		})
		if !errors.Is(err, errDetailMissing) {
			return out, err
		}
	}
}

// plan 對應 planDividendSync，依日期先後判斷每一筆除權息要不要寫入，要寫入的交給 write。不修改 held。
func (held *holdings) plan(events []event, detailOf func(event) (*detail, error), write func(Record) error) (syncBody, error) {
	out := syncBody{Errors: []string{}}
	matchers := map[string]*matcher{}
	given := map[string][]dbq.StockTradesHistoryRow{} // 這次剛配到的股票，後面的除權息也要計入
	unknown := map[string]string{}                    // 查不到除權明細的日期，之後的持股算不出來
	events = slices.Clone(events)
	slices.SortStableFunc(events, func(a, b event) int { return strings.Compare(a.date, b.date) })
	for _, e := range events {
		if h := held.byKey[stocks.MarketKey(e.market, e.symbol)]; h != nil {
			if matchers[h.stockID] == nil {
				list := held.recorded[h.stockID]
				matchers[h.stockID] = &matcher{recorded: slices.Clone(list), used: make([]bool, len(list)), dates: map[string]bool{}}
			}
			matchers[h.stockID].dates[e.date] = true
		}
	}
	for _, e := range events {
		h := held.byKey[stocks.MarketKey(e.market, e.symbol)]
		if h == nil {
			out.Skipped++
			continue
		}
		shares := h.sharesBefore(e.date, given[h.stockID])
		if shares <= 0 || matchers[h.stockID].has(e) {
			out.Skipped++
			continue
		}
		if day := unknown[h.stockID]; day != "" {
			out.Skipped++
			out.Errors = append(out.Errors, e.symbol+" "+e.date+" 要等 "+day+" 的除權入帳才能計算，請稍後再同步，或手動新增 "+day+" 的股利")
			continue
		}
		cash, per1000 := e.perShare, 0.0
		if e.market == stocks.TW && e.kind != "息" {
			d, err := detailOf(e)
			if err != nil {
				return syncBody{}, err
			}
			if d == nil { // 清單上的金額含有權值，沒有明細就不知道現金和配股各多少，留給下次同步
				out.Skipped++
				out.Errors = append(out.Errors, e.symbol+" "+e.date+" 無法取得除權明細")
				unknown[h.stockID] = e.date
				continue
			}
			cash, per1000 = d.cashPerShare, d.sharesPer1000
		} else if cash <= 0 {
			out.Skipped++
			out.Errors = append(out.Errors, e.symbol+" "+e.date+" 的每股股利無法辨識")
			continue
		}
		r := e.record(h.stockID, shares, cash, per1000)
		if r.Cash == 0 && r.StockShares == 0 {
			out.Skipped++
			continue
		}
		if err := write(r); err != nil {
			return syncBody{}, err
		}
		matchers[h.stockID].add(record{r.Date, r.Note, r.Cash, r.StockShares})
		if r.StockShares > 0 {
			given[h.stockID] = append(given[h.stockID], dbq.StockTradesHistoryRow{Date: r.Date, Type: "buy", Shares: r.StockShares})
		}
		out.Synced++
	}
	return out, nil
}

// record 算出金額與股數。台股現金股利取整數元，美股取到分，配股取到小數兩位。
func (e event) record(stockID string, shares, cash, per1000 float64) Record {
	precision := 1.0
	if e.market == stocks.US {
		precision = 100
	}
	r := Record{StockID: stockID, Date: e.date, Cash: money.JSRound(float64(float64(shares*cash)*precision)) / precision}
	extra := ""
	if per1000 > 0 {
		r.StockShares = money.Round2(float64(shares*per1000) / 1000)
		extra = ", 每千股配" + jsin.Text(per1000) + "股"
	}
	r.Note = e.source() + "自動同步（每股$" + jsin.Text(cash) + extra + "）"
	r.StockBuy.Note = StockNotePrefix + " | " + r.Note
	return r
}
