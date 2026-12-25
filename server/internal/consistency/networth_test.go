package consistency

import (
	"slices"
	"testing"
)

type worthPoint struct {
	Date                      string
	Total, Cash, Stocks, Debt float64
	Complete                  bool
}

// 總資產：首頁、走勢圖、年度月表，以及帳戶頁與持股頁的加總。沒有匯率的泰銖不算進去，也不當成 1 比 1。
func TestNetWorth(t *testing.T) {
	newHouse(t).each(func(t *testing.T, h house, b book) {
		home := get[struct {
			NetWorth struct {
				worthPoint
				UnpricedStocks int
				MissingRates   []string
			}
		}](h, b, "/api/home").NetWorth
		if !slices.Equal(home.MissingRates, []string{"THB"}) || home.UnpricedStocks != 1 {
			t.Errorf("首頁缺匯率 %v，缺股價 %d 檔", home.MissingRates, home.UnpricedStocks)
		}
		points := get[struct{ Points []worthPoint }](h, b, "/api/net-worth?months=12").Points
		now := points[11]
		if now.Date != b.today || now.Complete {
			t.Errorf("走勢的最後一點是 %+v", now)
		}
		now.Date, now.Complete = "", false
		if home.worthPoint != now {
			t.Errorf("首頁是 %+v，走勢的最後一點是 %+v", home.worthPoint, now)
		}

		cash, debt := 0.0, 0.0
		for _, a := range get[[]struct {
			Category, Currency string
			TWDAccumulated     float64
			ExcludeFromTotal   bool
		}](h, b, "/api/accounts") {
			switch {
			case a.ExcludeFromTotal || a.Currency == "THB":
			case a.Category == "credit_card" && a.TWDAccumulated < 0:
				debt += a.TWDAccumulated
			default:
				cash += a.TWDAccumulated
			}
		}
		same(t, "帳戶頁加起來的現金", home.Cash, cash)
		same(t, "帳戶頁加起來的欠款", home.Debt, debt)
		same(t, "持股頁的市值", home.Stocks, get[struct {
			PortfolioSummary struct{ TotalMarketValue float64 }
		}](h, b, "/api/stocks").PortfolioSummary.TotalMarketValue)

		if b.ledger != "" {
			return // 年度月表永遠是自己的個人帳本
		}
		months := get[board](h, b, "/api/reports?include=infoBoard").InfoBoard
		if !slices.Equal(months.MissingRates, []string{"THB"}) || months.UnpricedStocks != 1 {
			t.Errorf("年度月表缺匯率 %v，缺股價 %d 檔", months.MissingRates, months.UnpricedStocks)
		}
		for m := range 12 {
			worth := 0.0
			for _, s := range months.Sections {
				for _, r := range s.Rows {
					switch s.Tone {
					case "asset":
						worth += r.Values[m]
					case "debt":
						worth -= r.Values[m]
					}
				}
			}
			same(t, points[m].Date+" 年度月表的淨值", worth, points[m].Total)
		}
	})
}
