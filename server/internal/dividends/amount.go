package dividends

import (
	"slices"
	"strings"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/stocks"
)

func decimal(x float64) *apd.Decimal {
	d := new(apd.Decimal)
	if _, err := d.SetFloat64(x); err != nil || d.Form != apd.Finite {
		return new(apd.Decimal)
	}
	return d
}

// sharesBefore 對應 sharesBeforeExDate：除權息日前一天收盤後的持股，算法和持股頁相同。
// 最後買進日是除權息日的前一個交易日，所以除權息日當天的買賣都不影響這次領多少。
// given 是這次同步剛配到、還不在 trades 裡的股票。
func (held *holdings) sharesBefore(h *holding, exDate string, given []dbq.StockTradesHistoryRow) (*apd.Decimal, error) {
	var trades []stocks.Trade
	var booked []stocks.TradeShares
	for i, t := range slices.Concat(h.trades, given) {
		if t.Date >= exDate || t.Type != "buy" && t.Type != "sell" {
			continue
		}
		trades = append(trades, stocks.Trade{
			Date: t.Date, Sell: t.Type == "sell", Shares: decimal(t.Shares), Price: decimal(t.Price), Fee: new(apd.Decimal), Tax: new(apd.Decimal),
		})
		if i < len(h.trades) {
			booked = append(booked, stocks.TradeShares{Date: t.Date, Type: t.Type, Shares: t.Shares, Price: t.Price, Note: value(t.Note), DividendID: value(t.LinkedDividendID)})
		}
	}
	slices.SortStableFunc(trades, func(a, b stocks.Trade) int { return strings.Compare(a.Date, b.Date) })
	var recorded []stocks.DividendShares
	for _, r := range held.recorded[h.stockID] {
		if r.date < exDate {
			recorded = append(recorded, stocks.DividendShares{Date: r.date, Shares: r.shares})
		}
	}
	fifo, err := stocks.CalcFIFO(trades)
	if err != nil {
		return nil, err
	}
	missing, err := stocks.UnbookedDividends(booked, recorded)
	if err != nil {
		return nil, err
	}
	shares := new(apd.Decimal)
	for _, d := range missing {
		if _, err := money.Default.Add(shares, shares, decimal(d.Shares)); err != nil {
			return nil, err
		}
	}
	_, err = money.Default.Add(shares, shares, fifo.TotalShares)
	return shares, err
}

// record 對應 entitlement，算出一次除權息的金額、股數與備註。
//
// 上市櫃公司的現金股利計算至元，元以下捨去；美股到分。配股不滿一股的部分依公司法第 240 條由公司折付現金，
// 金額要看公司公告，這裡不猜，只寫在備註。hasRest 代表有這一部分。
func (e event) record(stockID string, shares *apd.Decimal, cash, per1000 float64) (_ Record, hasRest bool, _ error) {
	c := apd.MakeErrDecimal(money.Default)
	var paid, stock, whole, rest apd.Decimal
	c.Mul(&paid, shares, decimal(cash))
	amount := &paid
	if e.market == stocks.US {
		rounded, err := money.RoundHalfCeil(&paid, 2)
		if err != nil {
			return Record{}, false, err
		}
		amount = rounded
	} else {
		c.Floor(&paid, &paid)
	}
	c.Mul(&stock, shares, decimal(per1000))
	c.Quo(&stock, &stock, apd.New(1000, 0))
	c.Floor(&whole, &stock)
	c.Sub(&rest, &stock, &whole)
	c.Mul(&rest, &rest, apd.New(10000, 0)) // 只寫到小數四位
	c.Floor(&rest, &rest)
	c.Quo(&rest, &rest, apd.New(10000, 0))
	r := Record{StockID: stockID, Date: e.date}
	if err := c.Err(); err != nil {
		return Record{}, false, err
	}
	var err error
	if r.Cash, err = amount.Float64(); err != nil {
		return Record{}, false, err
	}
	if r.StockShares, err = whole.Float64(); err != nil {
		return Record{}, false, err
	}
	extra := ""
	if per1000 > 0 {
		extra = ", 每千股配" + jsin.Text(per1000) + "股"
	}
	r.Note = e.source() + "自動同步（每股$" + jsin.Text(cash) + extra + "）"
	if hasRest = rest.Sign() > 0; hasRest {
		rest.Reduce(&rest)
		r.Note += "；不滿一股的 " + rest.Text('f') + " 股由公司折付現金，請依實際入帳金額調整"
	}
	r.StockBuy.Note = StockNotePrefix + " | " + r.Note
	return r, hasRest, nil
}
