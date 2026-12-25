package consistency

import (
	"encoding/json"
	"math"
	"strconv"
	"testing"
)

type stock struct {
	ID, Currency, Market                         string
	TotalShares, TotalDividend, TotalDividendTwd float64
	RealizedPL, RealizedPLTwd                    float64
	EstimatedProfitTwd, FxRateToTwd              float64
	CurrentPrice                                 float64
}

// 已領股利只算到帳本的今天：持股頁、股利頁（逐筆換算）、績效頁與年度月表相同。已賣出損益與總報酬也對得起來。
func TestDividendsAndReturn(t *testing.T) {
	newHouse(t).each(func(t *testing.T, h house, b book) {
		portfolio := get[struct {
			Stocks           []stock
			PortfolioSummary struct {
				TotalDividendTwd, RealizedTwd, BookProfitTwd, TotalReturnTwd float64
			}
		}](h, b, "/api/stocks")
		sum := portfolio.PortfolioSummary
		// 台積電 25.5 元取整是 26，23 日的 3 元在洛杉磯還沒發；蘋果 1.27 美元是 41 元；賣光的 0050 領過 7 元。
		want := 26.0 + 3 + 41 + 7
		if b.ledger != "" {
			want -= 3
		}
		same(t, "已領股利", sum.TotalDividendTwd, want)

		// 股利頁：和網頁 dividendYear.ts、App dividend_year.dart 相同，每一筆換算後取整再加總，今天以後的是等入帳。
		rates, native, received, waiting := map[string]float64{}, map[string]float64{}, 0.0, 0
		for _, s := range portfolio.Stocks {
			rates[s.ID] = s.FxRateToTwd
		}
		for _, d := range get[[]struct {
			StockID string      `json:"stock_id"`
			Date    string      `json:"date"`
			Cash    json.Number `json:"cash_dividend"`
		}](h, b, "/api/stock-dividends") {
			cash, _ := d.Cash.Float64()
			if d.Date > b.today {
				waiting++
				continue
			}
			native[d.StockID] += cash
			received += math.Floor(cash*rates[d.StockID] + 0.5)
		}
		if waiting < 2 {
			t.Fatalf("只有 %d 筆還沒發放", waiting)
		}
		same(t, "股利頁的已領股利", received, want)

		markets := map[string]float64{}
		book, realized, paid := 0.0, 0.0, 0.0
		for _, s := range portfolio.Stocks {
			same(t, s.ID+" 的股利", s.TotalDividend, native[s.ID])
			markets[s.Market] += s.TotalDividend
			realized, paid = realized+s.RealizedPLTwd, paid+s.TotalDividendTwd
			if s.TotalShares > 0 && s.CurrentPrice > 0 {
				book += s.EstimatedProfitTwd
			}
		}
		same(t, "各檔加起來的股利", paid, sum.TotalDividendTwd)
		same(t, "各檔加起來的已賣出", realized, sum.RealizedTwd)
		same(t, "各檔加起來的帳面", book, sum.BookProfitTwd)
		same(t, "總報酬", sum.TotalReturnTwd, sum.BookProfitTwd+sum.RealizedTwd+sum.TotalDividendTwd)
		page := get[struct {
			Summary struct{ TotalRealizedPLTwd float64 }
		}](h, b, "/api/stock-realized-pl")
		same(t, "損益頁的已賣出", page.Summary.TotalRealizedPLTwd, sum.RealizedTwd)

		for market, amount := range markets {
			text := get[struct{ Summary struct{ Dividends string } }](h, b, "/api/stock-performance?market="+market+"&from=2026-01-01").Summary.Dividends
			got, err := strconv.ParseFloat(text, 64)
			if err != nil {
				t.Fatal(err)
			}
			same(t, "績效頁 "+market+" 的股利", got, amount)
		}

		if b.ledger != "" {
			return // 年度月表永遠是自己的個人帳本
		}
		total := 0.0
		for _, s := range get[board](h, b, "/api/reports?include=infoBoard").InfoBoard.Sections {
			for _, r := range s.Rows {
				if s.Tone == "income" && r.Item == "現金股利" {
					for _, v := range r.Values {
						total += v
					}
				}
			}
		}
		same(t, "年度月表的現金股利", total, want)
	})
}
