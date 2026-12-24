package dividends_test

import (
	"encoding/json"
	"fmt"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

var syncNow = request{"u", "POST", "/api/stock-dividends/sync", ""}

// 上市櫃公司的公告都寫「計算至元為止，元以下捨去」，1,165.5 元實際入帳 1,165 元，不是四捨五入的 1,166 元。
func TestCashDividendIsTruncated(t *testing.T) {
	both(t, exchange(payout{symbol: "2330", date: "2026-07-15", kind: "息", cash: "3.5", per1000: "0", shown: "3.5"}), func(s *store.Store) {
		trade(t, s, "a", "tw", "2026-01-02", "buy", 333, 500)
	}, []request{syncNow}, func(s *store.Store, _ []response) string {
		if got := paidOut(t, s); got != "2026-07-15 1165 0" {
			return "得到 " + got + "，實際入帳 1165 元"
		}
		return ""
	})
}

// 配股不滿一股的部分改發現金（公司法第 240 條），不會變成零點幾股。台股賣出只能輸入整數，
// 所以留下的 0.7 股永遠賣不掉，成本頁會一直掛著這檔股票。
func TestStockDividendHasNoFraction(t *testing.T) {
	both(t, exchange(payout{symbol: "2330", date: "2026-07-15", kind: "權", cash: "0", per1000: "50", shown: "9"}), func(s *store.Store) {
		trade(t, s, "a", "tw", "2026-01-02", "buy", 1234, 500)
	}, []request{syncNow, {"u", "POST", "/api/stock-transactions", `{"stockId":"tw","date":"2026-10-01","type":"sell","shares":1295,"price":500}`},
		{"u", "POST", "/api/stock-transactions", `{"stockId":"tw","date":"2026-10-01","type":"sell","shares":0.7,"price":500}`}},
		func(s *store.Store, answers []response) string {
			left := testdb.One[string](t, s, `SELECT trim_scale(SUM(CASE WHEN type = 'buy' THEN shares ELSE -shares END))::text FROM stock_transactions`)
			if left != "0" {
				return fmt.Sprintf("配到 %s，賣出 1,295 股後還剩 %s 股，賣剩下的得到 %d %s", paidOut(t, s), left, answers[2].Status, answers[2].Text)
			}
			return ""
		})
}

// 舊版只有股利紀錄、沒有對應買進的配股，持股頁會算成 1,100 股，同步現金股利卻只用 1,000 股計算。
func TestSyncAgreesWithHoldings(t *testing.T) {
	both(t, exchange(payout{symbol: "2330", date: "2026-07-15", kind: "息", cash: "10", per1000: "0", shown: "10"}), func(s *store.Store) {
		trade(t, s, "a", "tw", "2025-01-02", "buy", 1000, 500)
		testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares, note) VALUES ('old', 'u', 'tw', '2025-08-01', 0, 100, '舊')`)
	}, []request{syncNow, {"u", "GET", "/api/stocks", ""}}, func(s *store.Store, answers []response) string {
		var list struct {
			Stocks []struct {
				TotalShares float64 `json:"totalShares"`
			} `json:"stocks"`
		}
		if err := json.Unmarshal([]byte(answers[1].Text), &list); err != nil {
			return err.Error()
		}
		if got := paidOut(t, s); list.Stocks[0].TotalShares*10 != 11000 || !strings.HasSuffix(got, "2026-07-15 11000 0") {
			return fmt.Sprintf("持股頁是 %v 股，每股 10 元的股利卻是 %s", list.Stocks[0].TotalShares, got)
		}
		return ""
	})
}

// 3.3 股 × 2.75 美元 = 9.075 美元，應是 9.08。持股頁已改用十進位計算，股利同步還是浮點數。
func TestUSDividendCent(t *testing.T) {
	both(t, exchange(payout{symbol: "AAPL", date: "2026-07-15", kind: "息", cash: "2.75", per1000: "0", shown: "2.75"}), func(s *store.Store) {
		trade(t, s, "a", "us", "2026-01-02", "buy", 10.2, 100)
		trade(t, s, "b", "us", "2026-01-05", "sell", 0.5, 100)
		trade(t, s, "c", "us", "2026-01-06", "buy", 0.2, 100)
		trade(t, s, "d", "us", "2026-01-07", "sell", 6.6, 100)
	}, []request{syncNow}, func(s *store.Store, _ []response) string {
		if got := paidOut(t, s); got != "2026-07-15 9.08 0" {
			return "得到 " + got + "，應為 9.08"
		}
		return ""
	})
}

// 舊資料的配股股數用浮點數相減，賣光後還剩 0.00000000000003 股，持股頁會一直顯示這檔。
func TestNoLeftoverShares(t *testing.T) {
	list := []string{"33.3", "3.3", "0.7", "0.01", "12.34", "5.55"}
	both(t, exchange(), func(s *store.Store) {
		for i, n := range list {
			day := fmt.Sprintf("202%d-07-15", i)
			testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares, note, created_at) VALUES ($1, 'u', 'tw', $2, 0, $3::text::numeric, '', $4)`, "d"+n, day, n, len(list)-i)
			testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, note, linked_dividend_id, created_at) VALUES ($1, 'u', 'tw', $2, 'buy', $3::text::numeric, 0, '[SYNTH] 股票股利配發 | x', $4, 1)`, "t"+n, day, n, "d"+n)
		}
		testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, note, created_at) SELECT 'sell', 'u', 'tw', '2026-10-01', 'sell', SUM(shares), 9, '', 1 FROM stock_transactions`)
	}, []request{{"u", "GET", "/api/stocks", ""}}, func(_ *store.Store, answers []response) string {
		var list struct {
			Stocks []struct {
				TotalShares json.Number `json:"totalShares"`
			} `json:"stocks"`
		}
		_ = json.Unmarshal([]byte(answers[0].Text), &list)
		if len(list.Stocks) == 0 || list.Stocks[0].TotalShares != "0" {
			return fmt.Sprintf("賣光後還剩 %v 股", list.Stocks)
		}
		return ""
	})
}

// 舊版漏掉「除息日當天賣光」的股利，使用者已經照實際入帳日（除息後約一個月）自己補了一筆。
// 同步不能再補一筆，要請使用者自己確認。
func TestManualDividendIsNotDoubled(t *testing.T) {
	both(t, exchange(payout{symbol: "2330", date: "2026-07-15", kind: "息", cash: "5", per1000: "0", shown: "5"}), func(s *store.Store) {
		trade(t, s, "a", "tw", "2026-01-02", "buy", 1000, 500)
		trade(t, s, "b", "tw", "2026-07-15", "sell", 1000, 510)
		testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, note) VALUES ('mine', 'u', 'tw', '2026-08-12', 5000, '自己補的')`)
	}, []request{syncNow}, func(s *store.Store, answers []response) string {
		if got := paidOut(t, s); got != "2026-08-12 5000 0" {
			return "同一次股利入帳兩次：" + got + "，回應 " + answers[0].Text
		}
		return ""
	})
}

// v5.0.0 以前的定期定額買進沒有記計畫編號。每年一期的計畫其實買過，不能說它沒有買進、可能下市。
func TestEarlyPurchaseIsNotReportedAsStopped(t *testing.T) {
	both(t, exchange(), func(s *store.Store) {
		testdb.Exec(t, s, `INSERT INTO stock_recurring (id, user_id, stock_id, amount, frequency, start_date, account_id, note, is_active, last_generated, created_at, updated_at) VALUES ('p', 'u', 'tw', 5000, 'yearly', '2026-04-10', 'sec', '', 1, '2026-04-10', 1, 1)`)
		trade(t, s, "a", "tw", "2026-04-10", "buy", 10, 500)
		testdb.Exec(t, s, `UPDATE stock_transactions SET note = '定期定額自動'`)
	}, []request{{"u", "GET", "/api/stock-recurring", ""}}, func(_ *store.Store, answers []response) string {
		var list []struct {
			Reason *string `json:"stopReason"`
		}
		if err := json.Unmarshal([]byte(answers[0].Text), &list); err != nil || len(list) != 1 || list[0].Reason != nil {
			return "有買進卻顯示停住：" + answers[0].Text
		}
		return ""
	})
}
