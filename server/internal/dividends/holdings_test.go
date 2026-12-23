package dividends

import (
	"encoding/json"
	"reflect"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 修改與刪除股利的持股檢查和股票交易相同：看每天收盤，而且只擋讓情況更糟的變更。Go 與 Node 的回應要相同。
func TestDividendChangesFollowClosingHoldings(t *testing.T) {
	goDB, nodeDB := testdb.New(t), testdb.New(t)
	for _, s := range []*store.Store{goDB, nodeDB} {
		seed(t, s)
		testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, market) VALUES ('tw3', 'u', '2412', '', 'TW')`)
		testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares, account_id) VALUES
			('same', 'u', 'tw', '2026-01-05', 0, 10, 'bank'), ('old', 'u', 'tw2', '2026-01-05', 0, 10, 'bank'), ('only', 'u', 'tw3', '2026-01-05', 0, 10, 'bank')`)
		addTrades(t, s,
			// tw：配股當天先賣再配，收盤剛好賣光。
			trade{id: "b", date: "2026-01-02", shares: 100, price: 5, created: 1},
			trade{id: "s", date: "2026-01-05", shares: -110, price: 6, created: 2},
			trade{id: "same-buy", date: "2026-01-05", shares: 10, note: StockNotePrefix, linked: "same", created: 3},
			// tw2：2024 年留下 -5 股，配股後是 5 股，之後賣 5 股。
			trade{id: "o1", stock: "tw2", date: "2024-03-01", shares: -5, price: 5, created: 1},
			trade{id: "old-buy", stock: "tw2", date: "2026-01-05", shares: 10, note: StockNotePrefix, linked: "old", created: 2},
			trade{id: "o2", stock: "tw2", date: "2026-01-07", shares: -5, price: 5, created: 3},
			// tw3：配股只有股利紀錄、沒有買進，連配股一起賣掉 105 股。
			trade{id: "n1", stock: "tw3", date: "2026-01-02", shares: 100, price: 5, created: 1},
			trade{id: "n2", stock: "tw3", date: "2026-01-06", shares: -105, price: 5, created: 2})
	}
	put := func(id, date, shares string) nodeRequest {
		return nodeRequest{"PUT", api + "/" + id, `{"date":"` + date + `","cashDividend":0,"stockDividendShares":` + shares + `,"accountId":"bank","note":"改備註"}`}
	}
	cases := []struct {
		request nodeRequest
		status  int
		text    string
	}{
		{put("same", "2026-01-05", "10"), 200, ""},
		{put("same", "2026-01-05", "9"), 400, "此股利變更會造成 2026-01-05 持有量為負 (預期 -1 股)"},
		{put("same", "2026-01-06", "10"), 400, "此股利變更會造成 2026-01-05 持有量為負 (預期 -10 股)"},
		{nodeRequest{"DELETE", api + "/same", ""}, 409, "刪除此股利會造成 2026-01-05 持有量為負 (預期 -10 股)"},
		{put("old", "2026-01-05", "10"), 200, ""}, // 2024 年本來就是負的，和這次無關
		{put("old", "2026-01-05", "11"), 200, ""},
		{put("old", "2026-01-05", "9"), 400, "此股利變更會造成 2026-01-07 持有量為負 (預期 -1 股)"},
		{nodeRequest{"DELETE", api + "/only", ""}, 409, "刪除此股利會造成 2026-01-06 持有量為負 (預期 -5 股)"},
		{nodeRequest{"POST", api + "/batch-delete", `{"ids":["only"]}`}, 409, "批次刪除會造成 2026-01-06 持有量為負 (預期 -5 股)"},
		{put("only", "2026-01-05", "4"), 400, "此股利變更會造成 2026-01-06 持有量為負 (預期 -1 股)"},
		{put("only", "2026-01-07", "10"), 400, "此股利變更會造成 2026-01-06 持有量為負 (預期 -5 股)"},
		{put("only", "2026-01-06", "5"), 200, ""}, // 修改後會補上買進，只算一次
		{put("only", "2026-01-06", "4"), 400, "此股利變更會造成 2026-01-06 持有量為負 (預期 -1 股)"},
		{nodeRequest{"POST", api + "/batch-delete", `{"ids":["old","same"]}`}, 409, "批次刪除會造成 2026-01-05 持有量為負 (預期 -5 股)"},
	}
	var requests []nodeRequest
	for _, c := range cases {
		requests = append(requests, c.request)
	}
	node := runNode(t, nodeDB, requests, nil)
	h := testapi.New(t, goDB, Register)
	for i, c := range cases {
		w := h.Do("u", c.request.Method, c.request.Path, c.request.Body)
		var got map[string]any
		if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil {
			t.Fatal(err)
		}
		if w.Code != node[i].Status || !reflect.DeepEqual(any(got), node[i].Body) {
			t.Errorf("第 %d 個請求兩邊不同：Go %d %v，Node %d %v", i, w.Code, got, node[i].Status, node[i].Body)
		}
		if text, _ := got["error"].(string); w.Code != c.status || text != c.text {
			t.Errorf("第 %d 個請求 %s %s 得到 %d %q，應為 %d %q", i, c.request.Path, c.request.Body, w.Code, text, c.status, c.text)
		}
	}
}
