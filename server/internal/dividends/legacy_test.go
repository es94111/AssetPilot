package dividends

import (
	"fmt"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const (
	unmatched = "此股票有無法配對的舊版股票股利合成紀錄，無法安全%s；請先整理後再試"
	orphaned  = "舊版股票股利合成紀錄無法歸屬至此股利，無法安全%s；請先整理後再試"
)

// 舊版的股票股利沒有連結欄位，只能用備註、日期和股數辨認。每一種情況都對單筆修改、單筆刪除、
// 批次刪除各做一次：能確定時一起處理，分不清楚時拒絕，而且不能動到任何資料。
func TestLegacyDividends(t *testing.T) {
	type dividend struct {
		id, date string
		cash     float64
		shares   float64
	}
	lot := func(id, date string, shares float64) trade {
		return trade{id: id, date: date, shares: shares, note: "[SYNTH] 股票股利配發", created: 3}
	}
	d1 := dividend{"d1", day, 0, 10}
	for _, c := range []struct {
		name      string
		dividends []dividend
		trades    []trade
		single    string // 單筆修改與刪除的錯誤，空字串代表成功
		batch     string
		left      string // 成功刪除後剩下的筆數
	}{
		{"剛好一筆", []dividend{d1}, []trade{lot("l1", day, 10)}, "", "", "0 0"},
		{"更早的備註格式", []dividend{d1}, []trade{{id: "l1", date: day, shares: 10, note: "股票股利配發 | 舊"}}, "", "", "0 0"},
		{"股數差不到千分之一", []dividend{d1}, []trade{lot("l1", day, 10.0004)}, "", "", "0 0"},
		{"合成買進已經不見", []dividend{d1}, nil, "", "", "0 0"},
		{"同股票另一筆也能配對", []dividend{d1, {"d2", "2026-01-06", 0, 10}}, []trade{lot("l1", day, 10), lot("l2", "2026-01-06", 10)}, "", "", "1 1"},
		{"同日股數不同", []dividend{d1, {"d2", day, 0, 20}}, []trade{lot("l1", day, 10), lot("l2", day, 20)}, "", "", "1 1"},
		{"一般買進不算", []dividend{d1}, []trade{{id: "b", date: day, shares: 10, price: 5, note: "一般"}}, "", "", "0 1"},
		{"別檔股票的不算", []dividend{d1}, []trade{{id: "l1", stock: "tw2", date: day, shares: 9, note: "[SYNTH] 股票股利配發"}}, "", "", "0 1"},

		{"日期對不到", []dividend{d1}, []trade{lot("l1", "2026-01-06", 10)}, unmatched, unmatched, ""},
		{"股數對不到", []dividend{d1}, []trade{lot("l1", day, 9)}, unmatched, unmatched, ""},
		{"多一筆買進", []dividend{d1}, []trade{lot("l1", day, 10), lot("l2", day, 10)}, unmatched, unmatched, ""},
		{"兩筆相同的股利與買進", []dividend{d1, {"d2", day, 0, 10}}, []trade{lot("l1", day, 10), lot("l2", day, 10)}, unmatched, unmatched, ""},
		{"買進屬於另一筆股利", []dividend{d1, {"d2", "2026-01-06", 0, 5}}, []trade{lot("l2", "2026-01-06", 5)}, orphaned, orphaned, ""},
		// 買進 9.9995 對得到 10，對不到 10.0008，但這兩筆股利彼此又差不到千分之一。
		{"兩筆幾乎相同的股利", []dividend{d1, {"d2", day, 0, 10.0008}}, []trade{lot("l1", day, 9.9995)},
			"同日有重複的舊版股票股利合成紀錄，無法安全%s；請先整理重複股利紀錄", "同日有無法區分的舊版股票股利合成紀錄，無法安全%s；請先整理重複股利紀錄", ""},
		// 單筆會檢查整檔股票；批次只檢查有股票股利的，所以只有現金時可以刪除。
		{"只有現金但股票有問題", []dividend{{"d1", day, 5, 0}}, []trade{lot("l1", day, 9)}, unmatched, "", "0 1"},
	} {
		t.Run(c.name, func(t *testing.T) {
			s := testdb.New(t)
			seed(t, s)
			h := testapi.New(t, s, Register)
			reset := func() {
				testdb.Exec(t, s, "DELETE FROM stock_transactions")
				testdb.Exec(t, s, "DELETE FROM stock_dividends")
				for _, d := range c.dividends {
					testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares) VALUES ($1, 'u', 'tw', $2, $3, $4)`,
						d.id, d.date, d.cash, d.shares)
				}
				addTrades(t, s, c.trades...)
			}
			dump := func() string {
				return testdb.One[string](t, s, `SELECT (SELECT jsonb_agg(d ORDER BY id)::text FROM stock_dividends d) || COALESCE((SELECT jsonb_agg(x ORDER BY id)::text FROM stock_transactions x), '')`)
			}
			d := c.dividends[0]
			for _, op := range []struct{ action, method, path, body, message string }{
				{"更新", "PUT", "/d1", fmt.Sprintf(`{"date":"2026-01-07","cashDividend":%v,"stockDividendShares":%v}`, d.cash, d.shares), c.single},
				{"刪除", "DELETE", "/d1", "", c.single},
				{"批次刪除", "POST", "/batch-delete", `{"ids":["d1"]}`, c.batch},
			} {
				reset()
				before := dump()
				if op.message != "" {
					h.Want("u", op.method, api+op.path, op.body, 409, `{"error":"`+fmt.Sprintf(op.message, op.action)+`"}`)
					if dump() != before {
						t.Errorf("%s被拒絕後資料改變", op.action)
					}
					continue
				}
				if w := h.Do("u", op.method, api+op.path, op.body); w.Code != 200 {
					t.Errorf("%s得到 %d %s", op.action, w.Code, w.Body)
				}
				if got := rows(t, s); op.method != "PUT" && got != c.left {
					t.Errorf("%s後剩 %s，應為 %s", op.action, got, c.left)
				}
			}
		})
	}
}

// 修改舊資料後會補上連結，並沿用原本的識別碼與建立時間（包含沒有時間）。
func TestUpdateLinksLegacyBuy(t *testing.T) {
	for _, created := range []any{int64(3), nil} {
		s, h := ledger(t)
		testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, stock_dividend_shares) VALUES ('d1', 'u', 'tw', $1, 10)`, day)
		addTrades(t, s, trade{id: "l1", date: day, shares: 10, note: "[SYNTH] 股票股利配發", created: created})
		h.Want("u", "PUT", api+"/d1", `{"date":"2026-01-07","stockDividendShares":12,"note":"新"}`, 200, `{"ok":true}`)
		got := testdb.One[string](t, s, `SELECT id || ' ' || date || ' ' || trim_scale(shares) || ' ' || COALESCE(created_at::text, '空') || ' ' || linked_dividend_id || ' ' || note FROM stock_transactions`)
		stamp := "空"
		if created != nil {
			stamp = "3"
		}
		if want := "l1 2026-01-07 12 " + stamp + " d1 [SYNTH] 股票股利配發 | 新"; got != want {
			t.Errorf("得到 %s\n應為 %s", got, want)
		}
	}
}
