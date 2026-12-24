package dividends_test

import (
	"encoding/json"
	"fmt"
	"math"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/dividends"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func gift(t testing.TB, s *store.Store, id, stock, date string, shares float64) {
	t.Helper()
	testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares, note) VALUES ($1, 'u', $2, $3, 0, $4, '舊')`, id, stock, date, shares)
}

// 同步要查哪些股票、從哪一年開始，也要算進只有股利紀錄、沒有買進的配股。
func TestSyncFindsSharesWithoutBuys(t *testing.T) {
	event := func(symbol, date string) payout {
		return payout{symbol: symbol, date: date, kind: "息", cash: "10", per1000: "0", shown: "10"}
	}
	for _, c := range []struct {
		name  string
		event payout
		seed  func(s *store.Store)
		want  string
	}{
		{"賣光後只剩配股", event("2330", "2026-07-15"), func(s *store.Store) {
			trade(t, s, "a", "tw", "2025-01-02", "buy", 1000, 500)
			gift(t, s, "old", "tw", "2025-08-01", 100)
			trade(t, s, "b", "tw", "2025-10-01", "sell", 1000, 500)
		}, "2025-08-01 0 100, 2026-07-15 1000 0"},
		{"台股完全沒有買進", event("2330", "2026-07-15"), func(s *store.Store) { gift(t, s, "old", "tw", "2025-08-01", 100) }, "2025-08-01 0 100, 2026-07-15 1000 0"},
		{"美股完全沒有買進", event("AAPL", "2026-07-15"), func(s *store.Store) { gift(t, s, "old", "us", "2025-08-01", 100) }, "2025-08-01 0 100, 2026-07-15 1000 0"},
		{"配股早於第一次買進的年度", event("2330", "2025-07-15"), func(s *store.Store) {
			gift(t, s, "old", "tw", "2024-08-01", 100)
			trade(t, s, "a", "tw", "2026-01-02", "buy", 1000, 500)
		}, "2024-08-01 0 100, 2025-07-15 1000 0"},
		{"已連結的配股備註被改過，不能算兩次", event("2330", "2026-07-15"), func(s *store.Store) {
			trade(t, s, "a", "tw", "2025-01-02", "buy", 1000, 500)
			gift(t, s, "old", "tw", "2025-08-01", 100)
			trade(t, s, "g", "tw", "2025-08-01", "buy", 100, 0)
			testdb.Exec(t, s, `UPDATE stock_transactions SET note = '贈股', linked_dividend_id = 'old' WHERE id = 'g'`)
		}, "2025-08-01 0 100, 2026-07-15 11000 0"},
	} {
		t.Run(c.name, func(t *testing.T) {
			t.Parallel()
			both(t, exchange(c.event), c.seed, []request{syncNow}, func(s *store.Store, answers []response) string {
				if got := paidOut(t, s); got != c.want {
					return "得到 " + got + "，應為 " + c.want + "，回應 " + answers[0].Text
				}
				return ""
			})
		})
	}
}

// 同一份舊帳在每個地方算出的股數與成本都要相同：同步用的持股、持股頁、賣出檢查，以及兩支已實現損益 API。
// 帳是共用案例裡的台股，每個案例一檔。應有的股數另外從案例加總，不靠正式程式。
func TestEveryPageAgreesAfterSync(t *testing.T) {
	const probe, day = "2026-12-15", "2026-12-20" // 最後另外除息每股 1 元，領到的金額就是同步認定的股數
	type book struct {
		name, id string
		held     float64
	}
	var books []book
	var events []payout
	var seeds []func(s *store.Store)
	for i, c := range dividends.RuleCases(t) {
		if c.Market != "TW" {
			continue
		}
		b := book{name: c.Name, id: fmt.Sprintf("r%03d", i)}
		symbol := strings.ToUpper(b.id)
		for _, v := range c.Events {
			e := payout{symbol: symbol, date: v[0].(string), kind: v[1].(string), shown: jsin.Text(v[2]), cash: jsin.Text(v[2])}
			if d := c.Details[e.date]; d != nil {
				e.cash, e.per1000 = jsin.Text(d[0]), jsin.Text(d[1])
			}
			events = append(events, e)
		}
		events = append(events, payout{symbol: symbol, date: probe, kind: "息", shown: "1"})
		for _, v := range c.Trades {
			if len(v) == 2 { // 配股產生的買進和股利紀錄是同一批股票，只算紀錄那邊
				b.held += v[1].(float64)
			}
		}
		for _, v := range c.Recorded {
			b.held += v[2].(float64)
		}
		for _, line := range c.Want {
			var date string
			var cash, shares float64
			if _, err := fmt.Sscan(line, &date, &cash, &shares); err != nil {
				t.Fatal(err)
			}
			b.held += shares
		}
		b.held = math.Round(b.held*1000) / 1000
		books = append(books, b)
		seeds = append(seeds, func(s *store.Store) {
			testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, market, stock_type, currency, current_price) VALUES ($1, 'u', $2, '', 'TW', 'stock', 'TWD', 10)`, b.id, symbol)
			for k, v := range c.Recorded {
				testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares, note) VALUES ($1, 'u', $2, $3, $4, $5, $6)`,
					fmt.Sprint(b.id, "-", k), b.id, v[0], v[1], v[2], v[3])
			}
			for k, v := range c.Trades {
				id, shares, kind, price := fmt.Sprint(b.id, "-", k), v[1].(float64), "buy", 5.0
				if shares < 0 {
					shares, kind = -shares, "sell"
				}
				if len(v) > 2 {
					price = 0
				}
				trade(t, s, id, b.id, v[0].(string), kind, shares, price)
				if len(v) > 2 && v[2] == "已連結" {
					testdb.Exec(t, s, `UPDATE stock_transactions SET note = '贈股', linked_dividend_id = $2 WHERE id = $1`, id, b.id+"-0")
				} else if len(v) > 2 {
					testdb.Exec(t, s, `UPDATE stock_transactions SET note = $2 WHERE id = $1`, id, dividends.StockNotePrefix)
				}
			}
		})
	}
	requests := []request{syncNow, {"u", "GET", "/api/stocks", ""}}
	sellAt := map[string]int{} // 第一個賣出請求的位置：多賣一股、全部賣光
	for _, b := range books {
		sellAt[b.id] = len(requests)
		for _, shares := range []float64{math.Floor(b.held) + 1, b.held} {
			requests = append(requests, request{"u", "POST", "/api/stock-transactions", fmt.Sprintf(`{"stockId":%q,"date":%q,"type":"sell","shares":%s,"price":9,"fee":0,"tax":0}`, b.id, day, jsin.Text(shares))})
		}
	}
	last := len(requests)
	requests = append(requests, request{"u", "GET", "/api/stocks", ""}, request{"u", "GET", "/api/stock-realized", ""}, request{"u", "GET", "/api/stock-realized-pl", ""})
	both(t, exchange(events...), func(s *store.Store) {
		for _, seed := range seeds {
			seed(s)
		}
	}, requests, func(s *store.Store, answers []response) string {
		var wrong []string
		complain := func(b book, format string, args ...any) {
			wrong = append(wrong, b.name+"："+fmt.Sprintf(format, args...))
		}
		type sale struct {
			StockID  string  `json:"stockId"`
			Date     string  `json:"date"`
			SellDate string  `json:"sellDate"`
			Cost     float64 `json:"totalCost"`
			Revenue  float64 `json:"sellRevenue"`
			Gain     float64 `json:"realizedPL"`
		}
		type page struct {
			Stocks []struct {
				ID     string  `json:"id"`
				Shares float64 `json:"totalShares"`
				Cost   float64 `json:"totalCost"`
			} `json:"stocks"`
		}
		var before, after page
		var realized []sale
		var report struct {
			Entries []sale `json:"entries"`
		}
		for i, to := range map[int]any{1: &before, last: &after, last + 1: &realized, last + 2: &report} {
			if err := json.Unmarshal([]byte(answers[i].Text), to); err != nil {
				return err.Error()
			}
		}
		shares, cost, left := map[string]float64{}, map[string]float64{}, map[string]float64{}
		for _, v := range before.Stocks {
			shares[v.ID], cost[v.ID] = v.Shares, v.Cost
		}
		for _, v := range after.Stocks {
			left[v.ID] = v.Shares + v.Cost
		}
		final := func(list []sale) map[string]sale {
			out := map[string]sale{}
			for _, v := range list {
				if v.Date == day || v.SellDate == day {
					v.Date, v.SellDate = "", ""
					out[v.StockID] = v
				}
			}
			return out
		}
		sold, reported := final(realized), final(report.Entries)
		probed := 0
		for _, b := range books {
			if shares[b.id] != b.held {
				complain(b, "持股頁是 %v 股，應為 %v 股", shares[b.id], b.held)
			}
			paid := testdb.One[string](t, s, `SELECT COALESCE(max(trim_scale(cash_dividend)::text), '沒有') FROM stock_dividends WHERE stock_id = $1 AND date = $2`, b.id, probe)
			waiting := strings.Contains(answers[0].Text, strings.ToUpper(b.id)+" "+probe) // 前面的除權還查不到明細，這次先不算
			switch {
			case waiting || b.held < 1:
				if paid != "沒有" {
					complain(b, "同步不應該有股利，得到 %s", paid)
				}
			case paid != jsin.Text(math.Floor(b.held)):
				complain(b, "同步認定 %s 股，應為 %v 股", paid, b.held)
			default:
				probed++
			}
			more, all := answers[sellAt[b.id]], answers[sellAt[b.id]+1]
			if limit := fmt.Sprintf("當下持有 (%s 股)", jsin.Text(b.held)); more.Status != 400 || !strings.Contains(more.Text, limit) {
				complain(b, "多賣一股得到 %d %s，應該說「%s」", more.Status, more.Text, limit)
			}
			if b.held != math.Floor(b.held) || b.held == 0 {
				continue // 台股只能賣整數股
			}
			if all.Status != 201 {
				complain(b, "賣光得到 %d %s", all.Status, all.Text)
			}
			if left[b.id] != 0 {
				complain(b, "賣光後持股頁還剩 %v", left[b.id])
			}
			if v := sold[b.id]; v != reported[b.id] || v.Cost != cost[b.id] || v.Revenue != b.held*9 || v.Gain != v.Revenue-cost[b.id] {
				complain(b, "持股頁成本 %v，已實現損益 %+v 與 %+v", cost[b.id], v, reported[b.id])
			}
		}
		if probed < 40 {
			wrong = append(wrong, fmt.Sprintf("只核對到 %d 檔", probed))
		}
		return strings.Join(wrong, "\n")
	})
}
