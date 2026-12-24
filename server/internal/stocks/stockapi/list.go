package stockapi

import (
	"context"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"net/http"
	"slices"
	"strconv"
	"strings"

	"github.com/cockroachdb/apd/v3"
	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// object 對應 { ...row, 其他欄位 }：先照資料表的欄位順序輸出，再接上新增的欄位。
type object struct {
	names  []string
	values map[string]any
}

func readObject(row pgx.CollectableRow) (object, error) {
	values, err := store.RowMap(row)
	o := object{values: values}
	for _, f := range row.FieldDescriptions() {
		o.names = append(o.names, f.Name)
	}
	return o, err
}

// set 覆寫原有欄位時位置不變，和 JavaScript 相同。
func (o *object) set(name string, value any) {
	if _, ok := o.values[name]; !ok {
		o.names = append(o.names, name)
	}
	o.values[name] = value
}

func (o object) MarshalJSONTo(enc *jsontext.Encoder) error {
	if err := enc.WriteToken(jsontext.BeginObject); err != nil {
		return err
	}
	for _, name := range o.names {
		if err := enc.WriteToken(jsontext.String(name)); err != nil {
			return err
		}
		if err := json.MarshalEncode(enc, o.values[name]); err != nil {
			return err
		}
	}
	return enc.WriteToken(jsontext.EndObject)
}

// number 對應 Number(v || 0)，v 是 store.RowMap 讀出的欄位。
func number(v any) float64 {
	switch x := v.(type) {
	case int64:
		return float64(x)
	case float64: // 從 SQLite 搬來的資料庫，整數欄位是 double precision
		return x
	case jsontext.Value:
		n, _ := strconv.ParseFloat(string(x), 64) // NUMERIC 的 NaN 是 null，當成 0
		return n
	}
	return 0
}

func optional(p *float64) float64 {
	if p == nil {
		return 0
	}
	return finite(*p)
}

func decimal(x float64) *apd.Decimal {
	d := new(apd.Decimal)
	_, _ = d.SetFloat64(finite(x)) // 有限的浮點數一定能轉換
	return d
}

type summary struct {
	MarketValue jsontext.Value `json:"totalMarketValue"`
	Cost        jsontext.Value `json:"totalCost"`
	PL          jsontext.Value `json:"totalPL"`
	DividendTWD jsontext.Value `json:"totalDividendTwd"`
	ReturnRate  jsontext.Value `json:"totalReturnRate"`
}

type listBody struct {
	Stocks  []object `json:"stocks"`
	Summary summary  `json:"portfolioSummary"`
}

func (h handlers) list(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	today, err := usertime.Today(h.d.Now(), id.Timezone)
	if err != nil {
		return nil, err
	}
	var out listBody
	err = h.d.Store.ReadSnapshot(r.Context(), func(tx pgx.Tx) (err error) {
		out, err = portfolio(r.Context(), tx, id.OwnerID, today)
		return err
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, out)
}

// portfolio 讀取全部持股。Node 每檔股票各查一次交易與股利，這裡一次讀完再分組，每檔裡的先後不變。
func portfolio(ctx context.Context, tx pgx.Tx, ownerID, today string) (listBody, error) {
	settings, err := stocks.LoadSettings(ctx, tx, ownerID)
	if err != nil {
		return listBody{}, err
	}
	rows, err := tx.Query(ctx, "SELECT * FROM stocks WHERE user_id = $1 ORDER BY symbol", ownerID)
	if err != nil {
		return listBody{}, err
	}
	out := listBody{}
	if out.Stocks, err = pgx.CollectRows(rows, readObject); err != nil {
		return listBody{}, err
	}
	q := dbq.New(tx)
	history, err := q.StockAPITrades(ctx, ownerID)
	if err != nil {
		return listBody{}, err
	}
	received, err := q.StockAPIDividends(ctx, ownerID)
	if err != nil {
		return listBody{}, err
	}
	trades, dividends := map[string][]dbq.StockAPITradesRow{}, map[string][]dbq.StockAPIDividendsRow{}
	for _, t := range history {
		trades[t.StockID] = append(trades[t.StockID], t)
	}
	for _, d := range received {
		dividends[d.StockID] = append(dividends[d.StockID], d)
	}
	fx := map[string]float64{}
	var total holding // 只用台幣的四個合計
	for i := range out.Stocks {
		s := &out.Stocks[i]
		stockID, _ := s.values["id"].(string)
		name, _ := s.values["market"].(string)
		market := stocks.NormalizeMarket(name)
		currency := stocks.Currency(market)
		if _, ok := fx[currency]; !ok {
			if fx[currency], err = rates.ToTWD(ctx, tx, ownerID, currency); err != nil {
				return listBody{}, err
			}
		}
		held, err := evaluate(s, market, fx[currency], today, settings, trades[stockID], dividends[stockID])
		if err != nil {
			return listBody{}, err
		}
		total.valueTWD += finite(held.valueTWD)
		total.costTWD += finite(held.costTWD)
		total.dividendTWD += finite(held.dividendTWD)
	}
	n := store.JSNumber
	gain := total.valueTWD - total.costTWD
	out.Summary = summary{
		MarketValue: n(money.JSRound(total.valueTWD)), Cost: n(money.JSRound(total.costTWD)), PL: n(money.JSRound(gain)),
		DividendTWD: n(money.JSRound(total.dividendTWD)), ReturnRate: jsontext.Value("null"),
	}
	if total.costTWD > 0 {
		out.Summary.ReturnRate = n(money.JSRound(float64(gain/total.costTWD)*10000) / 100)
	}
	return out, nil
}

// holding 是一檔股票換算成台幣並取整後的金額，用來加總。
type holding struct{ valueTWD, costTWD, dividendTWD float64 }

// evaluate 計算一檔股票的持股與損益，並把結果接在 s 後面。
//
// 運算順序和 Node 相同，十進位的最後一位才會一樣。
func evaluate(s *object, market string, fx float64, today string, settings stocks.Settings, trades []dbq.StockAPITradesRow, dividends []dbq.StockAPIDividendsRow) (holding, error) {
	var list []stocks.Trade
	var recorded []stocks.DividendShares
	dividend := new(apd.Decimal)
	for _, d := range dividends {
		recorded = append(recorded, stocks.DividendShares{ID: d.ID, Date: d.Date, Shares: optional(d.StockDividendShares)})
	}
	trades, err := stocks.WithUnbooked(trades, recorded,
		func(t dbq.StockAPITradesRow) stocks.TradeShares {
			return stocks.TradeShares{Date: t.Date, Type: t.Type, Shares: t.Shares, Price: t.Price, Note: t.Note, DividendID: t.LinkedDividendID}
		},
		func(d stocks.DividendShares) dbq.StockAPITradesRow {
			return dbq.StockAPITradesRow{Date: d.Date, Type: "buy", Shares: d.Shares}
		})
	if err != nil {
		return holding{}, err
	}
	for _, t := range trades {
		if t.Type != "buy" && t.Type != "sell" {
			continue
		}
		list = append(list, stocks.Trade{
			Date: t.Date, Sell: t.Type == "sell", Shares: decimal(t.Shares), Price: decimal(t.Price),
			Fee: decimal(optional(t.Fee)), Tax: decimal(optional(t.Tax)),
		})
	}
	months := []float64{}
	for _, d := range dividends {
		cash, shares := optional(d.CashDividend), optional(d.StockDividendShares)
		if _, err := money.Default.Add(dividend, dividend, decimal(cash)); err != nil {
			return holding{}, err
		}
		month := jsin.Number(strings.TrimPrefix(textx.Slice(d.Date, 7), textx.Slice(d.Date, 5)))
		if (cash > 0 || shares > 0) && month >= 1 && month <= 12 && !slices.Contains(months, month) {
			months = append(months, month)
		}
	}
	slices.Sort(months)
	fifo, err := stocks.CalcFIFO(list)
	if err != nil {
		return holding{}, err
	}
	shares, err := fifo.TotalShares.Float64()
	if err != nil {
		return holding{}, err
	}
	price := number(s.values["current_price"])
	kind, _ := s.values["stock_type"].(string)
	symbol, _ := s.values["symbol"].(string)
	fee, err := stocks.CalcFeeForTrade(shares, price, settings, market)
	if err != nil {
		return holding{}, err
	}
	tax, err := stocks.CalcTaxForTrade(shares, price, kind, settings, market, false, today, symbol)
	if err != nil {
		return holding{}, err
	}
	// 金額全部用十進位計算，剛好在整數或半分邊界時才不會少 1 元或 1 分。
	c := apd.MakeErrDecimal(money.Default)
	cost, realized, rateTWD := fifo.TotalCost, fifo.RealizedPL, decimal(fx)
	var average, value, net, profit, rate, valueTWD, costTWD, profitTWD, dividendTWD apd.Decimal
	if shares > 0 {
		c.Quo(&average, cost, decimal(shares))
	}
	// 賣超的舊帳沒有市值，和儀表板、報表信相同。它不列在持股裡，算成負的會讓總市值和看得到的對不起來。
	c.Mul(&value, decimal(max(0, shares)), decimal(price))
	c.Sub(&net, c.Sub(&net, &value, decimal(fee)), decimal(tax))
	c.Sub(&profit, &net, cost)
	if cost.Sign() > 0 {
		c.Mul(&rate, c.Quo(&rate, &profit, cost), apd.New(100, 0))
	}
	c.Mul(&valueTWD, &value, rateTWD)
	c.Mul(&costTWD, cost, rateTWD)
	c.Mul(&profitTWD, &profit, rateTWD)
	c.Mul(&dividendTWD, dividend, rateTWD)
	if err := c.Err(); err != nil {
		return holding{}, err
	}
	out := holding{stocks.RoundPlaces(&valueTWD, 0), stocks.RoundPlaces(&costTWD, 0), stocks.RoundPlaces(&dividendTWD, 0)}
	cents := func(d *apd.Decimal) any { return store.JSNumber(stocks.RoundPlaces(d, 2)) }
	delisted := number(s.values["delisted"]) != 0
	var source any
	if delisted {
		source = "frozen"
	}
	n := store.JSNumber
	for _, f := range []struct {
		name  string
		value any
	}{
		{"market", market}, {"currency", stocks.Currency(market)}, {"fxRateToTwd", n(fx)}, {"totalShares", n(shares)},
		{"avgCost", cents(&average)}, {"totalCost", cents(cost)}, {"totalCostTwd", n(out.costTWD)},
		{"marketValue", cents(&value)}, {"marketValueTwd", n(out.valueTWD)}, {"estSellFee", n(fee)}, {"estSellTax", n(tax)},
		{"estimatedNet", cents(&net)}, {"estimatedProfit", cents(&profit)}, {"estimatedProfitTwd", n(stocks.RoundPlaces(&profitTWD, 0))},
		{"returnRate", cents(&rate)}, {"realizedPL", cents(realized)}, {"totalDividend", cents(dividend)},
		{"totalDividendTwd", n(out.dividendTWD)}, {"dividendMonths", months}, {"currentPrice", n(price)}, {"updatedAt", s.values["updated_at"]},
		{"stockType", s.values["stock_type"]}, {"delisted", delisted}, {"lastQuotedAt", s.values["updated_at"]}, {"priceSource", source},
	} {
		s.set(f.name, f.value)
	}
	return out, nil
}

// retax 依新的類型重算自動計算的賣出稅，手動填過的不動，回傳重算的筆數。要在上鎖後呼叫。
//
// 已經標記當沖的賣出維持當沖稅率。改成 ETF 或權證時當沖優惠不適用，改回股票後會再套用。
func retax(ctx context.Context, tx pgx.Tx, ownerID, stockID, symbol, kind, market string) (int, error) {
	settings, err := stocks.LoadSettings(ctx, tx, ownerID)
	if err != nil {
		return 0, err
	}
	q := dbq.New(tx)
	sales, err := q.StockAPIAutoTaxedSales(ctx, dbq.StockAPIAutoTaxedSalesParams{UserID: ownerID, StockID: stockID})
	if err != nil || len(sales) == 0 {
		return 0, err
	}
	arg := dbq.StockAPISetTaxesParams{UserID: ownerID}
	for _, t := range sales {
		arg.Ids = append(arg.Ids, t.ID)
		tax, err := stocks.CalcTaxForTrade(finite(t.Shares), finite(t.Price), kind, settings, market, stocks.Flag(t.DayTrade), t.Date, symbol)
		if err != nil {
			return 0, err
		}
		arg.Taxes = append(arg.Taxes, tax)
	}
	return len(sales), q.StockAPISetTaxes(ctx, arg)
}
