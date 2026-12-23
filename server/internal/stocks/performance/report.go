package performance

import (
	"cmp"
	"errors"
	"slices"
	"time"

	"github.com/cockroachdb/apd/v3"
	"golang.org/x/text/collate"
	"golang.org/x/text/language"
)

type Point struct {
	Date             string  `json:"date"`
	MarketValue      *string `json:"marketValue"`
	NetContributions string  `json:"netContributions"`
}

// Report 包含 extended.mjs 核對的績效欄位，逐日估值另列於 Daily。
type Report struct {
	Daily   []Valuation    `json:"daily"`
	Trend   []Point        `json:"trend"`
	Summary Summary        `json:"summary"`
	TWR     TimeWeighted   `json:"twr"`
	XIRR    Annualized     `json:"xirr"`
	Missing []MissingPrice `json:"missingPrices"`
	FX      *FXView        `json:"fx,omitzero"`
}

func Build(in Input) (Report, error) {
	from, e1 := time.Parse(time.DateOnly, in.From)
	end, e2 := time.Parse(time.DateOnly, in.To)
	if e1 != nil || e2 != nil {
		return Report{}, errors.New("invalid-date")
	}
	if from.After(end) {
		return Report{}, errors.New("invalid-period")
	}
	symbols := map[string]string{}
	for _, s := range in.Stocks {
		if s.Currency != in.Currency {
			return Report{}, errors.New("mixed-currency")
		}
		symbols[s.ID] = s.Symbol
	}
	in.Transactions = slices.Clone(in.Transactions)
	slices.SortStableFunc(in.Transactions, func(a, b Transaction) int { return cmp.Compare(a.Date, b.Date) })
	c := newCalc()
	b := c.cashFlows(in)
	p := newPortfolio(in)
	start := from.AddDate(0, 0, -1)
	first := start.Format(time.DateOnly)
	points := []string{first}
	values := make(map[string]*apd.Decimal)
	cumulative := new(apd.Decimal)
	var result Report
	var bySymbol *collate.Collator
	for day := start; !day.After(end); day = day.AddDate(0, 0, 1) {
		date := day.Format(time.DateOnly)
		v, missing := p.advance(c, day)
		if !day.Equal(start) {
			result.Daily = append(result.Daily, Valuation{decimalText(v), missing})
		}
		f := b.days[date]
		if f != nil {
			cumulative = c.sub(c.add(cumulative, f.in), f.out)
		}
		trend := day.Equal(start) || day.Equal(end) || day.AddDate(0, 0, 1).Day() == 1
		if trend {
			result.Trend = append(result.Trend, Point{date, c.amount(v), c.fixed(cumulative, 2)})
		}
		if day.Equal(end) || f != nil {
			points = append(points, date)
		}
		// 逐日清單保留各日缺價，但報表僅標記期初、期末、現金流和趨勢用到的日期。
		if !trend && f == nil {
			continue
		}
		values[date] = v
		offset := len(result.Missing)
		for _, id := range missing {
			symbol, ok := symbols[id]
			if !ok {
				symbol = id
			}
			result.Missing = append(result.Missing, MissingPrice{date, id, symbol})
		}
		// 逐日估值保留持股順序。只有報表的同日缺價清單按 Node 的 en-US 排序。
		if len(missing) > 1 {
			if bySymbol == nil {
				bySymbol = collate.New(language.AmericanEnglish)
			}
			slices.SortStableFunc(result.Missing[offset:], func(a, b MissingPrice) int {
				return bySymbol.CompareString(a.Symbol, b.Symbol)
			})
		}
	}
	result.Summary = c.summary(values[first], values[in.To], dec(in.Realized), b)
	result.TWR = c.timeWeighted(points, values, b)
	result.XIRR = c.annualized(first, in.To, values, b)
	result.FX = c.convert(result.Summary, in.Currency, in.FX)
	if err := errors.Join(c.Err(), c.format.Err()); err != nil {
		return Report{}, err
	}
	return result, nil
}
