// Package stockperf 是投資績效報表的 API：讀取交易與股利、查詢歷史股價，再交給 stocks/performance 計算。
package stockperf

import (
	"context"
	"errors"
	"net/http"
	"net/url"
	"slices"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/export"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/quotes"
	"github.com/es94111/AssetPilot/server/internal/reports"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/stocks/performance"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const maxDays = 1096 // 3 年

type handlers struct{ d *core.Deps }

// Register 登記投資績效。
func Register(rt *httpapi.Router, d *core.Deps) {
	rt.API("stocks", "GET /api/stock-performance", d.Access.User(handlers{d}.report))

	apitoken.BindLedger(rt, d, "GET /api/stock-performance", handlers{d}.report, apitoken.InvestmentsRead)
}

// query 是檢查過的查詢條件。
type query struct {
	format           string // json、csv 或 xlsx
	market, currency string
	base             string // 基準幣別
	from, to         string
}

func (h handlers) parse(r *http.Request, id auth.Identity) (query, error) {
	get := func(name string) string {
		if v := apitoken.QueryValues(r, name); len(v) > 0 {
			return v[0]
		}
		return ""
	}
	bad := func(code string) (query, error) { return query{}, httpapi.Reject(http.StatusBadRequest, code) }
	q := query{format: strings.ToLower(get("format")), from: get("from"), to: get("to")}
	switch q.format {
	case "":
		q.format = "json"
	case "json", "csv", "xlsx":
	default:
		return bad("invalid-format")
	}
	var ok bool
	if q.base, ok = reports.ResolveBaseCurrency(get("baseCurrency")); !ok {
		return bad("invalid-currency")
	}
	q.market = stocks.NormalizeMarket(get("market"))
	q.currency = stocks.Currency(q.market)

	zone := id.Timezone
	if zone == "" {
		zone = "Asia/Taipei"
	}
	today, err := usertime.Today(h.d.Now(), zone)
	if err != nil {
		return query{}, err
	}
	if q.from == "" {
		q.from = shift(today, -364)
	}
	if q.to == "" {
		q.to = today
	}
	from, e1 := time.Parse(time.DateOnly, q.from)
	to, e2 := time.Parse(time.DateOnly, q.to)
	switch {
	case e1 != nil || e2 != nil:
		return bad("invalid-date")
	case from.After(to):
		return bad("invalid-period")
	case days(from, to) > maxDays:
		return query{}, httpapi.RejectBody(http.StatusBadRequest,
			map[string]string{"error": "invalid-period", "message": "查詢期間不可超過 3 年（1096 天）"})
	}
	return q, nil
}

func days(from, to time.Time) int { return int(to.Sub(from).Hours() / 24) }

// shift 把 YYYY-MM-DD 移動 n 天，date 要先檢查過。
func shift(date string, n int) string {
	day, _ := time.Parse(time.DateOnly, date)
	return day.AddDate(0, 0, n).Format(time.DateOnly)
}

type period struct {
	From           string `json:"from"`
	To             string `json:"to"`
	StartValuation string `json:"startValuationDate"`
	Days           int    `json:"days"`
}

type methodology struct {
	DayCount             string     `json:"dayCount"`
	PriceCarryForward    int        `json:"priceCarryForwardDays"`
	XIRRScanSteps        int        `json:"xirrScanSteps"`
	XIRRTolerance        float64    `json:"xirrTolerance"`
	XIRRRateRange        [2]float64 `json:"xirrRateRange"`
	TWRFlowTiming        string     `json:"twrFlowTiming"`
	UnrealizedIsResidual bool       `json:"unrealizedIsResidual"`
	FXMode               string     `json:"fxMode"`
}

// body 對應 PerformanceReport 加上 availableCurrencies。
type body struct {
	Period      period                     `json:"period"`
	Market      string                     `json:"market"`
	Currency    string                     `json:"currency"`
	Summary     performance.Summary        `json:"summary"`
	XIRR        performance.Annualized     `json:"xirr"`
	TWR         performance.TimeWeighted   `json:"twr"`
	Benchmark   performance.Benchmark      `json:"benchmark"`
	Trend       []performance.Point        `json:"trend"`
	Flows       []performance.Flow         `json:"flows"`
	Missing     []performance.MissingPrice `json:"missingPrices"`
	FX          *performance.FXView        `json:"fx"`
	Methodology methodology                `json:"methodology"`
	Currencies  []string                   `json:"availableCurrencies"`
}

func (h handlers) report(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	q, err := h.parse(r, id)
	if err != nil {
		return nil, err
	}
	in, currencies, err := h.load(r.Context(), id.OwnerID, q)
	if err != nil {
		return nil, err
	}
	benchmark, err := h.prices(r.Context(), &in, q) // 對外連線，不能放在交易裡
	if err != nil {
		return nil, err
	}
	result, err := build(q, in, benchmark, currencies)
	if err != nil {
		return nil, err
	}
	if q.format == "json" {
		return httpapi.JSON(http.StatusOK, result)
	}
	rows := exportRows(result, q.base)
	id.IsAdmin = false // 管理員匯出股票資料時，Node 的稽核角色也是 user
	return export.Respond(withFormat(r, q.format), h.d, id, export.File{
		Name: "stock-performance-" + q.market, Action: "export_stock_performance", Range: &[2]string{q.from, q.to},
		Columns: []export.Column{{Header: "區段"}, {Header: "項目"}, {Header: "日期"}, {Header: "代號"}, {Header: "方向"},
			{Header: "數值", Kind: export.Number, Format: "#,##0.00########"}, {Header: "說明"}},
		Rows: func(yield func([]any, error) bool) {
			for _, v := range rows {
				if !yield([]any{v.section, v.item, v.date, v.symbol, v.direction, v.value, v.note}, nil) {
					return
				}
			}
		},
	})
}

// withFormat 把格式換成小寫。這個端點不分大小寫，其他匯出只接受小寫的 xlsx。
func withFormat(r *http.Request, format string) *http.Request {
	r = r.Clone(r.Context())
	r.URL.RawQuery = url.Values{"format": {format}}.Encode()
	return r
}

// load 讀取計算需要的全部資料，都來自同一個時間點。股價之後才查。
func (h handlers) load(ctx context.Context, ownerID string, q query) (in performance.Input, currencies []string, err error) {
	in = performance.Input{From: q.from, To: q.to, Currency: q.currency, Prices: map[string][]performance.Quote{}}
	err = h.d.Store.ReadSnapshot(ctx, func(tx pgx.Tx) error {
		db := dbq.New(tx)
		list, err := db.StockPerfStocks(ctx, ownerID)
		if err != nil {
			return err
		}
		held := map[string]bool{}
		for _, s := range list {
			if stocks.NormalizeMarket(s.Market) == q.market {
				held[s.ID] = true
				in.Stocks = append(in.Stocks, performance.Stock{ID: s.ID, Symbol: s.Symbol, Currency: q.currency})
			}
		}
		if len(held) > 0 {
			if err := loadActivity(ctx, tx, ownerID, held, &in); err != nil {
				return err
			}
		}
		realized, err := stocks.LoadRealized(ctx, tx, h.d.Now(), ownerID, stocks.RealizedOptions{DateFrom: q.from, DateTo: q.to})
		if err != nil {
			return err
		}
		sum := 0.0
		for _, e := range realized.Entries {
			if e.Market == q.market {
				sum += e.RealizedPL
			}
		}
		in.Realized = performance.Number(money.Fixed2(sum))

		native, err := reports.LoadCurrencyContext(ctx, h.d, tx, ownerID, q.currency)
		if err != nil {
			return err
		}
		base, err := reports.LoadCurrencyContext(ctx, h.d, tx, ownerID, q.base)
		if err != nil {
			return err
		}
		in.FX = &performance.FXInput{BaseCurrency: q.base}
		if native != nil {
			in.FX.NativeRate, in.FX.NativeSource, in.FX.NativeFetchedAt = performance.Number(native.Rate.RateToBase), &native.Rate.Source, native.Rate.FetchedAt
		}
		currencies = []string{"TWD", "USD"}
		if base != nil { // 沒有匯率時只顯示原幣
			in.FX.BaseRate, in.FX.BaseSource, in.FX.BaseFetchedAt = performance.Number(base.Rate.RateToBase), &base.Rate.Source, base.Rate.FetchedAt
			currencies = base.AvailableCurrencies
		}
		return nil
	})
	return in, currencies, err
}

func loadActivity(ctx context.Context, tx pgx.Tx, ownerID string, held map[string]bool, in *performance.Input) error {
	db := dbq.New(tx)
	trades, err := db.StockPerfTrades(ctx, ownerID)
	if err != nil {
		return err
	}
	booked := map[string][]stocks.TradeShares{}
	for _, t := range trades {
		if !held[t.StockID] {
			continue
		}
		booked[t.StockID] = append(booked[t.StockID], stocks.TradeShares{
			Date: t.Date, Type: t.Type, Shares: t.Shares, Price: t.Price, Note: t.Note, DividendID: t.LinkedDividendID,
		})
		kind := "sell"
		if t.Type == "buy" {
			kind = "buy"
		}
		in.Transactions = append(in.Transactions, performance.Transaction{
			StockID: t.StockID, Type: kind, Date: t.Date, Shares: number(t.Shares), Price: number(t.Price), Fee: number(t.Fee), Tax: number(t.Tax),
			Synthetic: stocks.IsProtectedTransaction(t.Note) || t.LinkedDividendID != "",
		})
	}
	// 只有股利紀錄、沒有買進的配股也是持股，和持股頁相同。同一天的排在實際交易之後。
	shares, err := stocks.LoadDividendShares(ctx, tx, ownerID, "")
	if err != nil {
		return err
	}
	for _, s := range in.Stocks {
		missing, err := stocks.UnbookedDividends(booked[s.ID], shares[s.ID])
		if err != nil {
			return err
		}
		for _, d := range missing {
			in.Transactions = append(in.Transactions, performance.Transaction{
				StockID: s.ID, Type: "buy", Date: d.Date, Shares: number(d.Shares), Price: number(0), Fee: number(0), Tax: number(0), Synthetic: true,
			})
		}
	}
	in.Transactions = slices.DeleteFunc(in.Transactions, func(t performance.Transaction) bool { return t.Date > in.To })
	slices.SortStableFunc(in.Transactions, func(a, b performance.Transaction) int { return strings.Compare(a.Date, b.Date) })
	given, err := db.StockPerfDividends(ctx, dbq.StockPerfDividendsParams{UserID: ownerID, Date: in.To})
	if err != nil {
		return err
	}
	for _, v := range given {
		if held[v.StockID] {
			in.Dividends = append(in.Dividends, performance.Dividend{
				StockID: v.StockID, Date: v.Date, Cash: number(v.CashDividend), Reinvest: v.Reinvest == 1,
				Shares: number(v.ReinvestShares), Price: number(v.ReinvestPrice),
			})
		}
	}
	return nil
}

func number(x float64) performance.Number { return performance.Number(store.JSNumber(x)) }

type benchmark struct {
	meta   performance.BenchmarkMeta
	series []performance.Quote
	failed bool
}

// prices 查詢每一檔股票和比較對象的歷史股價。往前多查 8 天，期初遇到連假時才有收盤價可以沿用。
//
// 某一檔查詢失敗時當成沒有股價，其他股票照常計算，報表會列出缺價的日期。
func (h handlers) prices(ctx context.Context, in *performance.Input, q query) (benchmark, error) {
	b := benchmark{meta: performance.BenchmarkMeta{Type: "price", Symbol: "0050", Source: "TWSE", Currency: q.currency}}
	if q.market == stocks.US {
		b.meta.Symbol, b.meta.Source = "SPY", "Yahoo Finance"
	}
	service, start := quotes.From(h.d), shift(q.from, -8)
	items := append([]performance.Stock{{Symbol: b.meta.Symbol}}, in.Stocks...)
	results := quotes.FetchAll(ctx, items, quotes.DefaultLimit, func(ctx context.Context, s performance.Stock) ([]performance.Quote, error) {
		var out []performance.Quote
		if q.market == stocks.US {
			points, err := service.USCloseRange(ctx, s.Symbol, start, q.to)
			for _, p := range points {
				out = append(out, performance.Quote{Date: p.Date, Close: number(p.Close)})
			}
			return out, err
		}
		candles, err := service.History(ctx, s.Symbol, start, q.to)
		for _, c := range candles {
			out = append(out, performance.Quote{Date: c.Date, Close: number(c.Close)})
		}
		return out, err
	})
	if err := ctx.Err(); err != nil {
		return b, err
	}
	for i, r := range results {
		if r.Err != nil {
			h.d.Log.Warn("績效報表查不到歷史股價", "symbol", r.Item.Symbol, "err", r.Err, "cause", errors.Unwrap(r.Err))
			r.Value = nil
		}
		if i == 0 {
			b.series, b.failed = r.Value, r.Err != nil
			continue
		}
		in.Prices[r.Item.ID] = r.Value
	}
	return b, nil
}

func build(q query, in performance.Input, b benchmark, currencies []string) (body, error) {
	result, err := performance.Build(in)
	if err != nil {
		return body{}, err
	}
	flows, err := performance.Flows(in)
	if err != nil {
		return body{}, err
	}
	compared, err := performance.CompareBenchmark(b.meta, b.series, b.failed, q.from, q.to, result.TWR)
	if err != nil {
		return body{}, err
	}
	from, _ := time.Parse(time.DateOnly, q.from) // 已經檢查過
	to, _ := time.Parse(time.DateOnly, q.to)
	return body{
		Period: period{q.from, q.to, shift(q.from, -1), days(from, to) + 1}, Market: q.market, Currency: q.currency,
		Summary: result.Summary, XIRR: result.XIRR, TWR: result.TWR, Benchmark: compared, Trend: result.Trend, Flows: flows,
		Missing: result.Missing, FX: result.FX, Currencies: currencies,
		Methodology: methodology{
			DayCount: "Actual/365", PriceCarryForward: performance.CarryDays, XIRRScanSteps: 400, XIRRTolerance: 1e-10,
			XIRRRateRange: [2]float64{-0.99, 100}, TWRFlowTiming: "flows-end-of-day", UnrealizedIsResidual: true, FXMode: "spot",
		},
	}, nil
}
