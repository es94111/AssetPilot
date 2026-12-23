package performance

import (
	"encoding/json"
	"os"
	"testing"
)

// 證交所的收盤價沒有還原，跨過拆股時要先換算。案例與 Node 的 tests/lib/portfolioPerformance.test.ts 共用。
func TestBenchmarkAcrossSplit(t *testing.T) {
	var cases []struct {
		Name       string   `json:"name"`
		Source     string   `json:"source"`
		From       string   `json:"from"`
		To         string   `json:"to"`
		Series     [][2]any `json:"series"`
		Return     *string  `json:"return"`
		StartClose string   `json:"startClose"`
	}
	b, err := os.ReadFile("../../../testdata/rules/benchmark-split.json")
	if err == nil {
		err = json.Unmarshal(b, &cases)
	}
	if err != nil || len(cases) == 0 {
		t.Fatalf("讀不到共用案例：%v", err)
	}
	for _, c := range cases {
		t.Run(c.Name, func(t *testing.T) {
			meta := BenchmarkMeta{Symbol: "0050", Source: "TWSE"}
			if c.Source != "" {
				meta.Source = c.Source
			}
			var series []Quote
			for _, v := range c.Series {
				text, _ := json.Marshal(v[1])
				series = append(series, Quote{Date: v[0].(string), Close: Number(text)})
			}
			twr := "0.05000000"
			got, err := CompareBenchmark(meta, series, false, c.From, c.To, TimeWeighted{Status: "ok", TWR: &twr})
			if err != nil {
				t.Fatal(err)
			}
			if c.Return == nil {
				if got.Available || got.Reason == nil || *got.Reason != "unknown-split" || got.Return != nil || got.Difference != nil {
					t.Errorf("應該不能比較，得到 %+v", got)
				}
				return
			}
			if !got.Available || dec(Number(*got.Return)).Cmp(dec(Number(*c.Return))) != 0 || *got.StartClose != c.StartClose {
				t.Errorf("得到 %+v，應為 %s、期初 %s", got, *c.Return, c.StartClose)
			}
		})
	}
}
