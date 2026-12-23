package performance

import (
	"cmp"
	"slices"
	"time"
)

// Flow 對應 PerformanceFlow，是一筆進出投資組合的現金。Amount 是正數。
type Flow struct {
	Date      string `json:"date"`
	StockID   string `json:"stockId"`
	Symbol    string `json:"symbol"`
	Kind      string `json:"kind"`      // buy、sell、dividend 或 drip-residual
	Direction string `json:"direction"` // in 是投入，out 是取回
	Amount    string `json:"amount"`
}

// Flows 列出報表期間的現金流，和 Build 的投入與取回金額是同一批資料。in 要先通過 Build 的檢查。
func Flows(in Input) ([]Flow, error) {
	symbols := map[string]string{}
	for _, s := range in.Stocks {
		symbols[s.ID] = s.Symbol
	}
	in.Transactions = slices.Clone(in.Transactions)
	slices.SortStableFunc(in.Transactions, func(a, b Transaction) int { return cmp.Compare(a.Date, b.Date) })
	c := newCalc()
	var out []Flow
	for _, f := range c.flows(in) {
		symbol, ok := symbols[f.stockID]
		if !ok {
			symbol = f.stockID
		}
		direction := "out"
		if f.contribution {
			direction = "in"
		}
		out = append(out, Flow{f.date, f.stockID, symbol, f.kind, direction, c.fixed(f.amount, 2)})
	}
	return out, cmp.Or(c.Err(), c.format.Err())
}

// BenchmarkMeta 說明比較對象的計算方式，會原樣放進回應。
type BenchmarkMeta struct {
	Type                string `json:"type"` // 固定是 price，只算價格漲跌
	Symbol              string `json:"symbol"`
	Source              string `json:"source"`
	DividendsReinvested bool   `json:"dividendsReinvested"`
	Currency            string `json:"currency"`
	FeesIncluded        bool   `json:"feesIncluded"`
}

// Benchmark 對應 BenchmarkResult。不能比較時 Available 為 false，原因在 Reason。
type Benchmark struct {
	Available  bool          `json:"available"`
	Meta       BenchmarkMeta `json:"meta"`
	Reason     *string       `json:"reason"`
	StartDate  *string       `json:"startDate"`
	EndDate    *string       `json:"endDate"`
	StartClose *string       `json:"startClose"`
	EndClose   *string       `json:"endClose"`
	Return     *string       `json:"return"`
	Difference *string       `json:"difference"` // 時間加權報酬率減去 Return
}

// CompareBenchmark 對應 computeBenchmarkReturn，並算出和投資組合的差距。
// 期初採用 from 前一日的收盤價，和投資組合的期初市值相同。failed 代表查詢失敗。
func CompareBenchmark(meta BenchmarkMeta, series []Quote, failed bool, from, to string, twr TimeWeighted) (Benchmark, error) {
	unavailable := func(reason string) (Benchmark, error) { return Benchmark{Meta: meta, Reason: &reason}, nil }
	switch {
	case failed:
		return unavailable("fetch-failed")
	case len(series) == 0:
		return unavailable("no-data")
	}
	first, err := time.Parse(time.DateOnly, from)
	if err != nil {
		return Benchmark{}, err
	}
	last, err := time.Parse(time.DateOnly, to)
	if err != nil {
		return Benchmark{}, err
	}
	series = slices.Clone(series)
	slices.SortStableFunc(series, func(a, b Quote) int { return cmp.Compare(a.Date, b.Date) })
	at := func(day time.Time) (string, string) {
		return day.Format(time.DateOnly), day.AddDate(0, 0, -CarryDays).Format(time.DateOnly)
	}
	date, earliest := at(first.AddDate(0, 0, -1))
	startDate, start := closeOn(series, date, earliest)
	date, earliest = at(last)
	endDate, end := closeOn(series, date, earliest)
	if start == nil || end == nil {
		return unavailable("missing-price")
	}
	c := newCalc()
	one := dec("1")
	gain := c.fixed(c.sub(c.div(end, start), one), 8)
	b := Benchmark{Available: true, Meta: meta, StartDate: &startDate, EndDate: &endDate,
		StartClose: decimalText(start), EndClose: decimalText(end), Return: &gain}
	if twr.Status == "ok" && twr.TWR != nil {
		difference := c.fixed(c.sub(dec(Number(*twr.TWR)), dec(Number(gain))), 8)
		b.Difference = &difference
	}
	return b, cmp.Or(c.Err(), c.format.Err())
}
