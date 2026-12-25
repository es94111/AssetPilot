package stockapi

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// totalsFile 是下面每一組持股的回應。網頁的 tests/lib/portfolioTotals.test.ts 用同一份檔案，
// 確認 model.ts 的 totalsOf 算出來的和伺服器的合計完全相同。
const totalsFile = "portfolio-totals.json"

// totalsFields 是網頁計算合計會用到的欄位。其他欄位在新舊兩種資料庫結構不同，不存進檔案。
var totalsFields = []string{
	"symbol", "name", "market", "currency", "delisted", "totalShares", "currentPrice", "totalCost", "totalCostTwd", "marketValue", "marketValueTwd",
	"estimatedProfit", "estimatedProfitTwd", "returnRate", "realizedPL", "realizedPLTwd", "totalDividend", "totalDividendTwd",
	"fxRateToTwd", "fxRateMissing", "previousClose", "dayChange", "dayChangePercent", "dayGainTwd", "quoteDate",
}

type totalsCase struct {
	Name     string `json:"Name"`
	Response struct {
		Stocks           []map[string]any `json:"stocks"`
		PortfolioSummary map[string]any   `json:"portfolioSummary"`
	} `json:"Response"`
}

func TestPortfolioTotals(t *testing.T) {
	t.Parallel()
	s, e := testdb.New(t), &exchange{}
	// 每檔是「代號 市場 現價 交易…」，交易是「日期 b或s或d 股數 單價」，d 是現金股利。
	// 現價是台股 101、美股 9.5 時才知道漲跌。
	const (
		a  = "A TW 12, 2026-01-02 b 1 10, 2026-01-03 s 1 15, 2026-02-02 b 10 10, 2026-03-02 d 0 7"
		b  = "B TW 0, 2026-02-02 b 10 10"
		c  = "C US 12, 2026-02-02 b 10 10"
		d  = "D TW 12, 2026-01-02 b 10 10, 2026-01-03 s 10 13"
		tw = "TW1 TW 101, 2026-02-02 b 10 10"
		us = "US1 US 9.5, 2026-01-02 b 1 10, 2026-01-03 s 1 20, 2026-02-02 b 4 8, 2026-03-02 d 0 3"
	)
	var got []totalsCase
	for _, c := range []struct {
		name, rate string
		stocks     []string
		want       string // 帳面 已賣出 總報酬 當天 完整
	}{
		{"沒有股價或匯率的不算進去，和網頁測試的第一組相同", "1", []string{a, b, c, d}, "18 35 60 null false"},
		{"美股沒有匯率，賣過也領過股利", "1", []string{tw, us}, "906 null null null false"},
		{"美股匯率是 0，當成沒有設定，採用內建的 31.5", "0", []string{tw, us}, "1095 315 1505 -53 true" /* 0 當成沒有設定，採用內建的匯率 */},
		{"美股有匯率", "32", []string{tw, us}, "1098 320 1514 -54 true"},
		{"美股沒有匯率，但沒有賣過也沒有股利", "1", []string{tw, c}, "906 0 906 10 false"},
		{"全部沒有股價", "32", []string{b}, "null 0 null null false"},
		{"全部賣光", "32", []string{d}, "0 30 30 null true"},
		{"沒有股票", "32", nil, "0 0 0 null true"},
		{"下市的股票，另一檔今天賣光", "32", []string{"X TW 50, 2026-02-02 b 10 10, delisted", "Y TW 101, 2026-02-02 b 10 10, 2026-12-23 s 10 103"}, "398 930 1328 30 true"},
	} {
		user := fmt.Sprintf("u%d", len(got))
		testdb.User(t, s, user)
		testdb.Exec(t, s, "INSERT INTO exchange_rates (user_id, currency, rate_to_twd) VALUES ($1, 'USD', $2)", user, c.rate)
		for i, text := range c.stocks {
			parts := strings.Split(text, ", ")
			var symbol, market string
			var price float64
			if _, err := fmt.Sscan(parts[0], &symbol, &market, &price); err != nil {
				t.Fatal(err)
			}
			id := fmt.Sprint(user, "-", i)
			addStock(t, s, user, id, market, price)
			testdb.Exec(t, s, "UPDATE stocks SET symbol = $2, name = $2 WHERE id = $1", id, symbol)
			for k, row := range parts[1:] {
				if row == "delisted" {
					testdb.Exec(t, s, "UPDATE stocks SET delisted = 1 WHERE id = $1", id)
					continue
				}
				var day, kind string
				var shares, unit float64
				if _, err := fmt.Sscan(row, &day, &kind, &shares, &unit); err != nil {
					t.Fatal(err)
				}
				if kind == "d" {
					testdb.Exec(t, s, "INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares) VALUES ($1, $2, $1, $3, $4, 0)", id, user, day, unit)
					continue
				}
				testdb.Exec(t, s, "INSERT INTO stock_transactions (id, user_id, stock_id, type, shares, price, fee, tax, date, created_at) VALUES ($1, $2, $3, $4, $5, $6, 0, 0, $7, $8)",
					fmt.Sprint(id, "-", k), user, id, map[string]string{"b": "buy", "s": "sell"}[kind], shares, unit, day, k)
			}
		}
		site, deps := daySite(t, s, e, "stock-price")
		for range 2 {
			site.Do(user, "GET", "/api/stocks", "")
			deps.Tasks.Wait()
		}
		row := totalsCase{Name: c.name}
		w := site.Do(user, "GET", "/api/stocks", "")
		if err := json.Unmarshal(w.Body.Bytes(), &row.Response); err != nil || w.Code != 200 {
			t.Fatal(w.Code, w.Body)
		}
		for i, stock := range row.Response.Stocks {
			kept := map[string]any{}
			for _, name := range totalsFields {
				value, ok := stock[name]
				if !ok {
					t.Errorf("回應沒有 %s", name)
				}
				kept[name] = value
			}
			row.Response.Stocks[i] = kept
		}
		sum := row.Response.PortfolioSummary
		if text := show(sum["bookProfitTwd"], sum["realizedTwd"], sum["totalReturnTwd"], sum["dayChangeTwd"], sum["dayChangeComplete"]); text != c.want {
			t.Errorf("%s 得到 %s，應為 %s", c.name, text, c.want)
		}
		got = append(got, row)
	}

	b2, err := json.MarshalIndent(got, "", " ")
	if err != nil {
		t.Fatal(err)
	}
	var saved, current []totalsCase
	path := filepath.Join("..", "..", "..", "testdata", totalsFile)
	old, err := os.ReadFile(path)
	if err == nil {
		err = json.Unmarshal(old, &saved)
	}
	if err := json.Unmarshal(b2, &current); err != nil {
		t.Fatal(err)
	}
	if err != nil || !reflect.DeepEqual(saved, current) {
		t.Errorf("回應和 testdata/%s 不同（%v）。確認是刻意的以後，用下面的內容取代，並執行網頁的 portfolioTotals.test.ts\n<<<%s>>>", totalsFile, err, b2)
	}
}
