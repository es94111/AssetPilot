package stocks

import (
	"context"
	"math"
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/rates"
)

// RealizedOptions 對應 StockRealizedPlOptions，留空代表不篩選。日期只篩選結果，不影響先進先出的成本。
type RealizedOptions struct{ DateFrom, DateTo, StockID string }

// RealizedEntry 對應 StockRealizedPlEntry，是一筆賣出的損益。
type RealizedEntry struct {
	TransactionID string  `json:"transactionId"`
	SellDate      string  `json:"sellDate"`
	StockID       string  `json:"stockId"`
	Market        string  `json:"market"`
	Currency      string  `json:"currency"`
	Symbol        string  `json:"symbol"`
	Name          string  `json:"name"`
	Shares        float64 `json:"shares"`
	SellPrice     float64 `json:"sellPrice"`
	CostPrice     float64 `json:"costPrice"`
	FeeAndTax     float64 `json:"feeAndTax"`
	SellRevenue   float64 `json:"sellRevenue"`
	TotalCost     float64 `json:"totalCost"`
	TotalCostTWD  float64 `json:"totalCostTwd"`
	RealizedPL    float64 `json:"realizedPL"`
	RealizedPLTWD float64 `json:"realizedPLTwd"`
	ReturnRate    float64 `json:"returnRate"`
}

// RealizedSummary 對應 StockRealizedPlSummary。沒有成本時報酬率是 null。
type RealizedSummary struct {
	TotalRealizedPL      float64  `json:"totalRealizedPL"`
	TotalRealizedPLTWD   float64  `json:"totalRealizedPLTwd"`
	OverallReturnRate    *float64 `json:"overallReturnRate"`
	OverallReturnRateTWD *float64 `json:"overallReturnRateTwd"`
	YTDRealizedPL        float64  `json:"ytdRealizedPL"`
	YTDRealizedPLTWD     float64  `json:"ytdRealizedPLTwd"`
	Count                int      `json:"count"`
}

// RealizedReport 對應 StockRealizedPlResult，也是 GET /api/stock-realized-pl 的回應內容。
type RealizedReport struct {
	Entries []RealizedEntry `json:"entries"`
	Summary RealizedSummary `json:"summary"`
}

// holding 是一檔股票與它依先後排序的交易。
type holding struct {
	dbq.StockTradesStocksRow
	trades []dbq.StockTradesHistoryRow
}

func sharesOf(t dbq.StockTradesHistoryRow) TradeShares {
	return TradeShares{t.Date, t.Type, t.Shares, t.Price, value(t.Note), value(t.LinkedDividendID)}
}

// loadHoldings 讀取擁有者的股票與交易，包含只有股利紀錄、沒有買進的配股。stockID 留空代表全部。
func loadHoldings(ctx context.Context, db dbq.DBTX, ownerID, stockID string) ([]holding, error) {
	q := dbq.New(db)
	rows, err := q.StockTradesStocks(ctx, ownerID)
	if err != nil {
		return nil, err
	}
	history, err := q.StockTradesHistory(ctx, dbq.StockTradesHistoryParams{UserID: ownerID, StockID: stockID})
	if err != nil {
		return nil, err
	}
	trades := map[string][]dbq.StockTradesHistoryRow{}
	for _, t := range history {
		trades[t.StockID] = append(trades[t.StockID], t)
	}
	dividends, err := LoadDividendShares(ctx, db, ownerID, "")
	if err != nil {
		return nil, err
	}
	var out []holding
	for _, s := range rows {
		if stockID != "" && s.ID != stockID {
			continue
		}
		list, err := WithUnbooked(trades[s.ID], dividends[s.ID], sharesOf,
			func(d DividendShares) dbq.StockTradesHistoryRow {
				return dbq.StockTradesHistoryRow{Date: d.Date, Type: "buy", Shares: d.Shares}
			})
		if err != nil {
			return nil, err
		}
		out = append(out, holding{s, list})
	}
	return out, nil
}

// roundMoney 對應 roundStockMoney：台幣取整數，其他取兩位小數。
func roundMoney(d *apd.Decimal, currency string) float64 {
	if currency == "TWD" {
		return RoundPlaces(d, 0)
	}
	return RoundPlaces(d, 2)
}

// RoundPlaces 是 money.RoundHalfCeil 轉成浮點數的結果。d 是有限的數值，一定能取整。
func RoundPlaces(d *apd.Decimal, places int32) float64 {
	rounded, err := money.RoundHalfCeil(d, places)
	if err != nil {
		return math.NaN()
	}
	if rounded.IsZero() {
		return 0 // JSON.stringify(-0) 是 0
	}
	return number(rounded)
}

// LoadRealized 對應 getStockRealizedPl。now 決定「今年」，和 Node 一樣用伺服器所在時區。
func LoadRealized(ctx context.Context, db dbq.DBTX, now time.Time, ownerID string, o RealizedOptions) (RealizedReport, error) {
	holdings, err := loadHoldings(ctx, db, ownerID, o.StockID)
	if err != nil {
		return RealizedReport{}, err
	}
	report := RealizedReport{Entries: []RealizedEntry{}}
	fx := map[string]float64{}
	for _, h := range holdings {
		market := NormalizeMarket(value(h.Market))
		currency := Currency(market)
		if _, ok := fx[currency]; !ok {
			if fx[currency], err = rates.ToTWD(ctx, db, ownerID, currency); err != nil {
				return RealizedReport{}, err
			}
		}
		sales, err := h.sales()
		if err != nil {
			return RealizedReport{}, err
		}
		for _, s := range sales {
			t := s.trade
			if (o.DateFrom != "" && t.Date < o.DateFrom) || (o.DateTo != "" && t.Date > o.DateTo) {
				continue
			}
			var c calc
			feeAndTax := c.add(decimal(value(t.Fee)), decimal(value(t.Tax)))
			costTWD, gainTWD := c.mul(s.TotalCost, decimal(fx[currency])), c.mul(s.RealizedPL, decimal(fx[currency]))
			if c.err != nil {
				return RealizedReport{}, c.err
			}
			report.Entries = append(report.Entries, RealizedEntry{
				TransactionID: t.ID, SellDate: t.Date, StockID: h.ID, Market: market, Currency: currency, Symbol: h.Symbol, Name: h.Name,
				Shares: finite(t.Shares), SellPrice: finite(t.Price),
				CostPrice:   RoundPlaces(s.CostPerShare, 2),
				FeeAndTax:   roundMoney(feeAndTax, currency),
				SellRevenue: roundMoney(s.SellRevenue, currency),
				TotalCost:   roundMoney(s.TotalCost, currency), TotalCostTWD: RoundPlaces(costTWD, 0),
				RealizedPL: roundMoney(s.RealizedPL, currency), RealizedPLTWD: RoundPlaces(gainTWD, 0),
				ReturnRate: RoundPlaces(s.ReturnRate, 2),
			})
		}
	}
	// 同日的賣出維持原本的先後，和 Array.prototype.sort 一樣穩定。
	slices.SortStableFunc(report.Entries, func(a, b RealizedEntry) int { return strings.Compare(b.SellDate, a.SellDate) })
	report.summarize(strconv.Itoa(now.Local().Year()))
	return report, nil
}

type sale struct {
	SellEntry
	trade dbq.StockTradesHistoryRow
}

func (h holding) sales() ([]sale, error) {
	var trades []Trade
	var source []dbq.StockTradesHistoryRow
	for _, t := range h.trades {
		if t.Type != "buy" && t.Type != "sell" {
			continue
		}
		trades = append(trades, Trade{
			Date: t.Date, Sell: t.Type == "sell", Shares: decimal(t.Shares), Price: decimal(t.Price),
			Fee: decimal(value(t.Fee)), Tax: decimal(value(t.Tax)),
		})
		source = append(source, t)
	}
	fifo, err := CalcFIFO(trades)
	if err != nil {
		return nil, err
	}
	out := make([]sale, len(fifo.Sells))
	for i, s := range fifo.Sells {
		out[i] = sale{s, source[s.TradeIndex]}
	}
	return out, nil
}

func (r *RealizedReport) summarize(year string) {
	s := &r.Summary
	var cost, costTWD float64
	for _, e := range r.Entries {
		s.TotalRealizedPL += e.RealizedPL
		s.TotalRealizedPLTWD += e.RealizedPLTWD
		cost += e.TotalCost
		costTWD += e.TotalCostTWD
		if strings.HasPrefix(e.SellDate, year) {
			s.YTDRealizedPL += e.RealizedPL
			s.YTDRealizedPLTWD += e.RealizedPLTWD
		}
	}
	rate := func(gain, cost float64) *float64 {
		if !(cost > 0) {
			return nil
		}
		v := money.JSRound(float64(gain/cost)*10000) / 100
		return &v
	}
	s.OverallReturnRate = rate(s.TotalRealizedPL, cost)
	s.OverallReturnRateTWD = rate(s.TotalRealizedPLTWD, costTWD)
	s.Count = len(r.Entries)
}
