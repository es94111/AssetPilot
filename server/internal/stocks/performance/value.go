// Package performance 核對投資組合的逐日估值、資金流和績效摘要。
package performance

import (
	"cmp"
	"encoding/json/v2"
	"slices"
	"sort"
	"time"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/money"
)

// Number 保留來源十進位字串。Node 同時接受 JSON 數字、字串和 null。
type Number string

func (n *Number) UnmarshalJSON(b []byte) error {
	if len(b) > 0 && b[0] == '"' {
		var s string
		if err := json.Unmarshal(b, &s); err != nil {
			return err
		}
		*n = Number(s)
	} else {
		*n = Number(b)
	}
	return nil
}

func dec(s Number) *apd.Decimal {
	d, _, err := apd.NewFromString(string(s))
	if err != nil || d.Form != apd.Finite {
		return new(apd.Decimal)
	}
	return d
}

// apd.ErrDecimal 累積各步驟的算術錯誤，Build 在回傳前統一檢查。
type calc struct {
	apd.ErrDecimal
	format apd.ErrDecimal
}

func newCalc() *calc {
	// 運算保留 34 位有效數字。顯示時補的整數零和小數位不應佔掉運算精度。
	return &calc{apd.MakeErrDecimal(money.Performance), apd.MakeErrDecimal(money.Performance.WithPrecision(apd.MaxExponent + 10))}
}

func (c *calc) add(a, b *apd.Decimal) *apd.Decimal { return c.Add(new(apd.Decimal), a, b) }
func (c *calc) sub(a, b *apd.Decimal) *apd.Decimal { return c.Sub(new(apd.Decimal), a, b) }
func (c *calc) mul(a, b *apd.Decimal) *apd.Decimal { return c.Mul(new(apd.Decimal), a, b) }
func (c *calc) div(a, b *apd.Decimal) *apd.Decimal { return c.Quo(new(apd.Decimal), a, b) }
func (c *calc) fixed(d *apd.Decimal, places int32) string {
	var rounded apd.Decimal
	c.format.Quantize(&rounded, d, -places)
	if rounded.IsZero() {
		rounded.Negative = false
	}
	return rounded.Text('f')
}
func (c *calc) amount(d *apd.Decimal) *string {
	if d == nil {
		return nil
	}
	s := c.fixed(d, 2)
	return &s
}

func decimalText(d *apd.Decimal) *string {
	if d == nil {
		return nil
	}
	s := money.Text(d)
	return &s
}

type Stock struct {
	ID       string `json:"id"`
	Symbol   string `json:"symbol"`
	Currency string `json:"currency"`
}

type Transaction struct {
	StockID   string `json:"stockId"`
	Type      string `json:"type"`
	Date      string `json:"date"`
	Shares    Number `json:"shares"`
	Price     Number `json:"price"`
	Fee       Number `json:"fee"`
	Tax       Number `json:"tax"`
	Synthetic bool   `json:"synthetic"`
}

type Dividend struct {
	StockID  string `json:"stockId"`
	Date     string `json:"date"`
	Cash     Number `json:"cashDividend"`
	Reinvest bool   `json:"reinvest"`
	Shares   Number `json:"reinvestShares"`
	Price    Number `json:"reinvestPrice"`
}

type Quote struct {
	Date  string `json:"date"`
	Close Number `json:"close"`
}

type Input struct {
	From         string             `json:"from"`
	To           string             `json:"to"`
	Currency     string             `json:"currency"`
	Stocks       []Stock            `json:"stocks"`
	Transactions []Transaction      `json:"transactions"`
	Dividends    []Dividend         `json:"dividends"`
	Prices       map[string][]Quote `json:"prices"`
	CarryDays    *int               `json:"carryForwardDays"`
	Realized     Number             `json:"realizedPl"`
	FX           *FXInput           `json:"fx"`
}

type Valuation struct {
	Value   *string  `json:"value"`
	Missing []string `json:"missing"`
}

type MissingPrice struct {
	Date    string `json:"date"`
	StockID string `json:"stockId"`
	Symbol  string `json:"symbol"`
}

func closeAt(quotes []Quote, date, earliest string) *apd.Decimal {
	_, price := closeOn(quotes, date, earliest)
	return price
}

// closeOn 另外回傳收盤價的日期，找不到時價格是 nil。
func closeOn(quotes []Quote, date, earliest string) (string, *apd.Decimal) {
	// 相同日期先採用最後一筆。非正數價格繼續往前找。
	i := sort.Search(len(quotes), func(i int) bool { return quotes[i].Date > date })
	for i--; i >= 0 && quotes[i].Date >= earliest; i-- {
		if price := dec(quotes[i].Close); price.Sign() > 0 {
			return quotes[i].Date, price
		}
	}
	return "", nil
}

// CarryDays 是收盤價最多往後沿用的天數，涵蓋週末與連假。超過就視為缺價，不會用估計值代替。
const CarryDays = 7

type portfolio struct {
	positions map[string]*apd.Decimal
	order     []string
	trades    []Transaction
	prices    map[string][]Quote
	carry     int
}

func newPortfolio(in Input) *portfolio {
	p := &portfolio{positions: make(map[string]*apd.Decimal), trades: in.Transactions, prices: make(map[string][]Quote), carry: CarryDays}
	if in.CarryDays != nil {
		p.carry = *in.CarryDays
	}
	for id, quotes := range in.Prices {
		q := slices.Clone(quotes)
		slices.SortStableFunc(q, func(a, b Quote) int { return cmp.Compare(a.Date, b.Date) })
		p.prices[id] = q
	}
	return p
}

// 日期遞增時只處理新增交易。保留股票首次出現順序，缺價清單與 Node Map 一致。
func (p *portfolio) advance(c *calc, day time.Time) (*apd.Decimal, []string) {
	date := day.Format(time.DateOnly)
	for len(p.trades) > 0 && p.trades[0].Date <= date {
		tx := p.trades[0]
		p.trades = p.trades[1:]
		current, ok := p.positions[tx.StockID]
		if !ok {
			current = new(apd.Decimal)
			p.order = append(p.order, tx.StockID)
		}
		shares := dec(tx.Shares)
		if tx.Type == "buy" {
			p.positions[tx.StockID] = c.add(current, shares)
		} else {
			p.positions[tx.StockID] = c.sub(current, shares)
		}
	}
	earliest := day.AddDate(0, 0, -p.carry).Format(time.DateOnly)
	total := new(apd.Decimal)
	var missing []string
	for _, id := range p.order {
		held := p.positions[id]
		if held.Sign() <= 0 { // 賣超的舊帳沒有市值，和持股頁相同
			continue
		}
		price := closeAt(p.prices[id], date, earliest)
		if price == nil {
			missing = append(missing, id)
			continue
		}
		total = c.add(total, c.mul(held, price))
	}
	if len(missing) != 0 {
		return nil, missing
	}
	return total, nil
}
