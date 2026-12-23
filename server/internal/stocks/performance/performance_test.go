package performance

import (
	"encoding/json/v2"
	"slices"
	"testing"
)

func TestValuation(t *testing.T) {
	var input Input
	if err := json.Unmarshal([]byte(`{
  "from":"2024-02-29","to":"2024-03-01","currency":"TWD",
  "transactions":[
   {"type":"buy","stockId":"b","date":"2024-02-20","shares":2},
   {"type":"buy","stockId":"a","date":"2024-02-21","shares":"3"},
   {"type":"sell","stockId":"a","date":"2024-03-02","shares":3}
  ],
  "prices":{"a":[{"date":"2024-02-28","close":0},{"date":"2024-02-22","close":10}],"b":[{"date":"2024-02-22","close":"1.125"}]}
 }`), &input); err != nil {
		t.Fatal(err)
	}
	r, err := Build(input)
	if err != nil {
		t.Fatal(err)
	}
	if len(r.Daily) != 2 || r.Daily[0].Value == nil || *r.Daily[0].Value != "32.25" || r.Daily[1].Value != nil ||
		!slices.Equal(r.Daily[1].Missing, []string{"b", "a"}) || r.TWR.Status != "incomplete" || r.XIRR.Reason != "missing-valuation" {
		t.Fatalf("計價日、閏日或缺價順序有誤：%+v", r)
	}
	if input.Prices["a"][0].Date != "2024-02-28" {
		t.Fatal("不可以修改呼叫端的報價順序")
	}
}

func TestCashFlows(t *testing.T) {
	var input Input
	if err := json.Unmarshal([]byte(`{
 "from":"2026-01-01","to":"2026-01-02","currency":"TWD",
 "transactions":[
 {"type":"buy","stockId":"a","date":"2026-01-01","shares":1,"price":10,"fee":1},
 {"type":"buy","stockId":"a","date":"2026-01-02","shares":2,"price":10,"synthetic":true,"fee":3}
 ],
 "dividends":[{"stockId":"a","date":"2026-01-02","cashDividend":25,"reinvest":true,"reinvestShares":2,"reinvestPrice":10}],
 "prices":{"a":[{"date":"2026-01-01","close":"10.125"}]}
 }`), &input); err != nil {
		t.Fatal(err)
	}
	r, err := Build(input)
	if err != nil {
		t.Fatal(err)
	}
	if r.Summary.Contributions != "11.00" || r.Summary.Withdrawals != "5.00" || r.Summary.Dividends != "25.00" ||
		r.Summary.FeesAndTaxes != "1.00" || r.Summary.EndValue == nil || *r.Summary.EndValue != "30.38" ||
		r.Trend[1].NetContributions != "6.00" {
		t.Fatalf("再投入或手續費重複計算：%+v", r.Summary)
	}
}

func TestPerformanceInput(t *testing.T) {
	for _, in := range []Input{
		{From: "2025-02-29", To: "2025-03-02"},
		{From: "2026-01-02", To: "2026-01-01"},
		{From: "2026-01-01", To: "2026-01-01", Currency: "TWD", Stocks: []Stock{{Currency: "USD"}}},
	} {
		if _, err := Build(in); err == nil {
			t.Fatal("無效日期、期間或混幣應拒絕")
		}
	}
}

func TestXIRR(t *testing.T) {
	c := newCalc()
	multiple := c.xirr([]payment{{0, -100}, {1, 230}, {2, -132}})
	if multiple.Reason != "multiple-roots" || multiple.RootCount == nil || *multiple.RootCount != 2 {
		t.Fatalf("多解時不可擇一回傳：%+v", multiple)
	}
	if got := c.xirr([]payment{{0, -100}, {2, 121}}); got.Rate != "0.10000000" || got.Iterations == nil || *got.Iterations != 29 {
		t.Fatalf("兩年報酬率或求解次數不同：%+v", got)
	}
	if got := c.xirr([]payment{{0, -100}, {0, 100}}); got.Reason != "zero-period" {
		t.Fatalf("同日收支應無年化報酬率：%+v", got)
	}
}

func TestValuationDecimalPlaces(t *testing.T) {
	for _, tc := range []struct {
		price      Number
		daily, end string
	}{
		{"1e-7", "1e-7", "0.00"}, {"0.000001", "0.000001", "0.00"},
		{"0.125", "0.125", "0.12"}, {"1e+21", "1e+21", "1000000000000000000000.00"},
		{"1e+34", "1e+34", "10000000000000000000000000000000000.00"},
	} {
		const date = "2026-01-01"
		report, err := Build(Input{From: date, To: date, Transactions: []Transaction{{Type: "buy", Date: date, StockID: "x", Shares: "1", Price: "1"}},
			Prices: map[string][]Quote{"x": {{Date: date, Close: tc.price}}}})
		if err != nil {
			t.Errorf("估值 %s：%v", tc.price, err)
			continue
		}
		if got := report.Daily[0].Value; got == nil || *got != tc.daily || report.Summary.EndValue == nil || *report.Summary.EndValue != tc.end {
			t.Errorf("收盤價 %s 的逐日估值或金額格式錯誤", tc.price)
		}
	}
}

func TestMissingPricesOrder(t *testing.T) {
	const date = "2026-01-02"
	in := Input{From: date, To: date}
	for _, s := range []string{"ABC", "abc", "AA.B", "AA_B", "A-1", "a", "033"} {
		in.Stocks = append(in.Stocks, Stock{ID: s, Symbol: s})
		in.Transactions = append(in.Transactions, Transaction{Type: "buy", Date: date, StockID: s, Shares: "1", Price: "10"})
	}
	r, err := Build(in)
	if err != nil {
		t.Fatal(err)
	}
	var names []string
	for _, m := range r.Missing {
		names = append(names, m.Symbol)
	}
	if !slices.Equal(names, []string{"033", "a", "A-1", "AA_B", "AA.B", "abc", "ABC"}) {
		t.Fatalf("同日缺價順序不同：%v", names)
	}
}
