package reports

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"slices"
	"strconv"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/networth"
	"github.com/es94111/AssetPilot/server/internal/quotes"
	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// monthValues 是 1 月到 12 月的金額，台幣。帳戶最多兩位小數，其他是整數。還沒到的月份是 0。
type monthValues [12]float64

// BoardRow 是資訊看板的一列。
type BoardRow struct {
	Group  string      `json:"group"`
	Item   string      `json:"item"`
	Values monthValues `json:"values"`
	Tone   string      `json:"tone,omitzero"` // 只有投資類的支出是 investment
}

// BoardSection 是資訊看板的一個區塊。TotalMode 是 change（看增減）或 sum（看合計）。
type BoardSection struct {
	Title      string     `json:"title"`
	TotalLabel string     `json:"totalLabel"`
	TotalMode  string     `json:"totalMode"`
	Tone       string     `json:"tone"`
	Rows       []BoardRow `json:"rows"`
}

// InfoBoard 對應 FullMoonInfoBoardData，是登入的人今年各月的資產、收入、負債與支出。
type InfoBoard struct {
	Year                int            `json:"year"`
	VisibleThroughMonth int            `json:"visibleThroughMonthIndex"` // 本月，1 月是 0
	Sections            []BoardSection `json:"sections"`
	HasRecordedData     bool           `json:"hasRecordedData"`
	// 有持股卻沒有當月收盤價的月份，1 月是 0。這些月份用目前的股價代替，所以不完整。
	IncompleteMonths []int `json:"incompleteMonths"`
	PricesPending    bool  `json:"pricesPending"` // 還在背景補抓，過幾秒再讀就有
	// 和首頁的總資產相同：本月有餘額但沒有匯率的幣別，以及有持股但沒有股價的檔數，都沒有算進去。
	MissingRates   []string `json:"missingRates"`
	UnpricedStocks int      `json:"unpricedStocks"`
}

// closeWait 是打開看板時最多等多久的收盤價。
const closeWait = 3 * time.Second

// LoadInfoBoard 對應 getFullMoonInfoBoardData。userID 傳 Identity.ActorID，看板不隨帳本改變。
//
// 可能會向證交所補抓月底收盤價，不能在資料庫交易裡呼叫。最多等 closeWait，沒抓完的在背景繼續。
func LoadInfoBoard(ctx context.Context, d *core.Deps, userID string) (InfoBoard, error) {
	var b board
	err := d.Store.ReadSnapshot(ctx, func(tx pgx.Tx) error {
		var err error
		b, err = readBoard(ctx, tx, d, userID)
		return err
	})
	if err != nil {
		return InfoBoard{}, err
	}
	closes, err := b.closes(ctx, d)
	if err != nil {
		return InfoBoard{}, err
	}
	missing := b.missing(closes)
	if len(missing) == 0 {
		return b.build(closes)
	}
	pending, err := quotes.MonthClosesFrom(d).Fetch(ctx, missing, closeWait)
	if err != nil {
		return InfoBoard{}, err
	}
	if closes, err = b.closes(ctx, d); err != nil {
		return InfoBoard{}, err
	}
	out, err := b.build(closes)
	out.PricesPending = pending && len(b.missing(closes)) > 0
	return out, err
}

// closes 讀出已經結束的月份的收盤價，本月用目前的股價。
func (b *board) closes(ctx context.Context, d *core.Deps) (map[quotes.MonthClose]float64, error) {
	return quotes.LoadMonthCloses(ctx, d.Store.Pool, b.book.CloseKeys(), b.months[:b.visible])
}

// missing 列出月底有持股卻沒有收盤價的台股。美股沒有收盤價的來源，一律用目前的股價。
func (b *board) missing(closes map[quotes.MonthClose]float64) []quotes.MonthClose {
	var out []quotes.MonthClose
	for _, s := range b.book.Stocks {
		for m, date := range b.dates[:b.visible] {
			key := quotes.MonthClose{Symbol: s.CloseKey, Month: b.months[m]}
			if _, ok := closes[key]; !ok && s.Symbol != "" && s.Market == stocks.TW && s.Shares(date) > 0 {
				out = append(out, key)
			}
		}
	}
	return out
}

// board 是從資料庫讀出、還沒算市值的看板。
type board struct {
	year, visible int
	today         string
	months        []string // 今年各月的 YYYY-MM
	dates         []string // 到本月為止各月的月底，最後一個是 networth.Latest
	book          networth.Book
	income        []BoardRow
	expense       []BoardRow
}

func readBoard(ctx context.Context, tx pgx.Tx, d *core.Deps, userID string) (board, error) {
	db := NodePlan(tx)
	q := dbq.New(db)
	timezone, err := q.ReportsTimezone(ctx, userID)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return board{}, err
	}
	today, err := usertime.Today(d.Now(), deref(timezone))
	if err != nil {
		return board{}, err
	}
	b := board{today: today}
	if b.year, err = strconv.Atoi(today[:4]); err != nil {
		return board{}, err
	}
	month, err := strconv.Atoi(today[5:7])
	if err != nil {
		return board{}, err
	}
	b.visible = month - 1
	for m := range 12 {
		b.months = append(b.months, fmt.Sprintf("%04d-%02d", b.year, m+1))
	}
	for _, month := range b.months[:b.visible] {
		b.dates = append(b.dates, LastDate(month))
	}
	b.dates = append(b.dates, networth.Latest)
	if b.book, err = networth.Load(ctx, tx, userID); err != nil {
		return board{}, err
	}
	r := boardReader{db: db, q: q, board: &b, userID: userID, rate: rateLookup(ctx, tx, userID)}
	if b.income, err = r.categories(ctx, "income"); err != nil {
		return board{}, err
	}
	if err := r.dividends(ctx); err != nil {
		return board{}, err
	}
	b.expense, err = r.categories(ctx, "expense")
	return b, err
}

// rateLookup 查詢匯率，每個幣別只查一次。
func rateLookup(ctx context.Context, db dbq.DBTX, userID string) func(currency string) (float64, error) {
	known := map[string]float64{}
	return func(currency string) (float64, error) {
		if _, ok := known[currency]; !ok {
			rate, err := rates.ToTWD(ctx, db, userID, currency)
			if err != nil {
				return 0, err
			}
			known[currency] = rate
		}
		return known[currency], nil
	}
}

// build 組出看板。資產與負債的每一格都來自 networth，所以資產減負債就是那個月底的總資產，本月是現在的。
func (b *board) build(closes map[quotes.MonthClose]float64) (InfoBoard, error) {
	totals, err := b.book.Totals(b.dates, closes)
	if err != nil {
		return InfoBoard{}, err
	}
	now := totals[b.visible]
	out := InfoBoard{
		Year: b.year, VisibleThroughMonth: b.visible, IncompleteMonths: []int{},
		MissingRates: append([]string{}, now.MissingRates...), UnpricedStocks: now.Unpriced,
	}
	for m, t := range totals {
		if t.Estimated {
			out.IncompleteMonths = append(out.IncompleteMonths, m)
		}
	}
	assets, overpaid, debts := []BoardRow{}, []BoardRow{}, []BoardRow{}
	for _, a := range b.book.Accounts {
		row := BoardRow{Group: cmp.Or(accountGroups[a.Category], "帳戶"), Item: a.Name}
		credit := row
		for m, v := range a.Values(b.dates) {
			switch {
			case a.Category != accounts.CreditCard:
				row.Values[m] = v.TWD
			case v.TWD < 0:
				row.Values[m] = -v.TWD
			default:
				credit.Values[m] = v.TWD
			}
		}
		if a.Category != accounts.CreditCard {
			assets = append(assets, row)
			continue
		}
		debts = append(debts, row)
		if credit.Values != (monthValues{}) { // 多繳的錢是資產
			overpaid = append(overpaid, credit)
		}
	}
	assets = append(assets, overpaid...)
	for _, s := range b.book.Stocks {
		values, err := s.Values(b.dates, closes)
		if err != nil {
			return InfoBoard{}, err
		}
		row := BoardRow{Group: "投資", Item: textx.Trim(s.Symbol + " " + s.Name)}
		for m, v := range values {
			row.Values[m] = v.TWD
		}
		if row.Values != (monthValues{}) { // 今年都沒有持股就不列出
			assets = append(assets, row)
		}
	}
	out.Sections = []BoardSection{
		{"資產市值", "資產總計", "change", "asset", assets},
		{"收入", "收入總計", "sum", "income", b.income},
		{"負債", "負債總計", "sum", "debt", debts},
		{"支出", "支出總計", "sum", "expense", b.expense},
	}
	for _, s := range out.Sections {
		out.HasRecordedData = out.HasRecordedData || slices.ContainsFunc(s.Rows, func(r BoardRow) bool { return r.Values != (monthValues{}) })
	}
	return out, nil
}
