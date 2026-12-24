package dividends

import (
	"context"
	"fmt"
	"net/http"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/stocks/stockapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tasks"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 賣出、定期定額手動執行、同步股利、刪除股利、手動新增股利同時送出，最後檢查整本帳是否一致。
func TestMixedWrites(t *testing.T) {
	contend(t, "混合寫入", func(t *testing.T, s *store.Store, locked bool, start func()) {
		addTrades(t, s, trade{id: "a", date: "2026-01-02", shares: 1000, price: 5, created: 1})
		testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, stock_dividend_shares, note) VALUES ('d', 'u', 'tw', '2026-07-15', 100, '手動')`)
		addTrades(t, s, trade{id: "bd", date: "2026-07-15", shares: 100, note: StockNotePrefix, linked: "d", created: 2})
		testdb.Exec(t, s, `INSERT INTO stock_recurring (id, user_id, stock_id, amount, frequency, start_date, account_id, note, is_active, created_at, updated_at, freq, shares, price)
			VALUES ('p', 'u', 'tw2', 5000, 'monthly', '2026-10-05', 'sec', '', 1, 1, 1, '', 0, 0)`)
		// 只靠鎖，不靠唯一索引。
		testdb.Exec(t, s, `DROP INDEX idx_stock_tx_recurring_period`)
		opened := [][]any{{"115/10/05"}, {"115/11/05"}, {"115/12/07"}}
		m := &market{replies: map[string]any{
			twseList:   listOf(exRight("115年07月15日", "2330", "5", "權息"), exRight("115年09月15日", "2330", "5", "息")),
			twseDetail: detailOf("1", "100"), "holidaySchedule": "[]", "FMTQIK": object{"stat": "OK", "data": opened},
			"STOCK_DAY": object{"stat": "OK", "data": [][]any{
				{"115/10/05", "1", "1", "1", "1", "1", "50"}, {"115/11/05", "1", "1", "1", "1", "1", "50"}, {"115/12/07", "1", "1", "1", "1", "1", "50"},
			}},
		}}
		h := testapi.New(t, s, func(rt *httpapi.Router, d *core.Deps) {
			d.HTTP, d.Tasks = &http.Client{Transport: m}, tasks.New(d.Log)
			t.Cleanup(d.Tasks.Wait)
			From(d).wait = func(context.Context, time.Duration) error { return nil }
			Register(rt, d)
			stocks.RegisterTrades(rt, d)
			stockapi.Register(rt, d)
		})
		h.Do("u", "GET", api, "")
		start()
		requests := make([]*http.Request, testdb.Workers)
		for i := range requests {
			switch i % 5 {
			case 0:
				requests[i] = h.Request("u", "POST", "/api/stock-transactions", `{"stockId":"tw","type":"sell","date":"2026-08-08","shares":1000,"price":5}`)
			case 1:
				requests[i] = h.Request("u", "POST", "/api/stock-recurring/process", "")
			case 2:
				requests[i] = h.Request("u", "POST", api+"/sync", "")
			case 3:
				requests[i] = h.Request("u", "DELETE", api+"/d", "")
			case 4:
				requests[i] = h.Request("u", "PUT", api+"/d", `{"date":"2026-07-15","stockDividendShares":50}`)
			}
		}
		got := gated(t, s, h, requests)
		var problems []string
		check := func(name, sql string) {
			if n := testdb.One[int](t, s, sql); n != 0 {
				problems = append(problems, fmt.Sprintf("%s %d", name, n))
			}
		}
		check("賣超的日子", `SELECT count(*) FROM (SELECT sum(sum(CASE WHEN type = 'buy' THEN shares ELSE -shares END)) OVER (PARTITION BY stock_id ORDER BY date) AS held
			FROM stock_transactions GROUP BY stock_id, date) x WHERE held < 0`)
		check("重複的定期定額", `SELECT count(*) - count(DISTINCT period_start_date) FROM stock_transactions WHERE recurring_plan_id = 'p'`)
		check("定期定額少買", `SELECT 3 - count(DISTINCT period_start_date) FROM stock_transactions WHERE recurring_plan_id = 'p'`)
		check("重複的股利", `SELECT count(*) - count(DISTINCT (stock_id, date)) FROM stock_dividends`)
		check("找不到股利的配股", `SELECT count(*) FROM stock_transactions t WHERE COALESCE(linked_dividend_id, '') <> '' AND NOT EXISTS (SELECT 1 FROM stock_dividends d WHERE d.id = t.linked_dividend_id)`)
		check("和股利不符的配股", `SELECT count(*) FROM stock_dividends d WHERE stock_dividend_shares <> COALESCE((SELECT sum(shares) FROM stock_transactions t WHERE t.linked_dividend_id = d.id), 0)`)
		check("死結", `SELECT deadlocks FROM pg_stat_database WHERE datname = current_database()`)
		t.Logf("回應 %v，問題 %v", got, problems)
		if locked && (len(problems) != 0 || got[500]+got[503] != 0) {
			t.Error("上鎖後帳仍不一致")
		}
		if !locked && len(problems) == 0 {
			t.Error("對照組沒有出錯，這個測試抓不到問題")
		}
	})
}
