package stockfiles

import (
	"fmt"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func sellRow(price int, more object) object {
	row := object{"date": "2026-05-04", "type": "sell", "symbol": "2330", "shares": 100, "price": price}
	for k, v := range more {
		row[k] = v
	}
	return row
}

// 同一個程式收到 20 次同一份檔案時，只有一個在執行，其他立刻回 409。
func TestOneImportAtATime(t *testing.T) {
	t.Parallel()
	for path, row := range map[string]object{
		tradesPath:    sellRow(50, nil),
		dividendsPath: {"date": "2026-05-04", "symbol": "2330", "stockDividend": 1, "accountName": "元大"},
	} {
		t.Run(path, func(t *testing.T) {
			s := testdb.NewSize(t, testdb.Workers+2)
			seed(t, s, "u")
			h := newAPI(t, s)
			h.Do("u", "GET", tradesPath, "") // 先建立個人帳本，免得請求在那裡互相等待
			testdb.Warm(t, s, testdb.Workers)
			body := rowsBody(t, row)
			responses := make([]*httptest.ResponseRecorder, testdb.Workers)
			testdb.Held(t, s, "stock_transactions", func(i int) { responses[i] = h.Do("u", "POST", path+"/import", body) })
			if got := testdb.Statuses(responses); got[200] != 1 || got[409] != testdb.Workers-1 {
				t.Fatalf("應只有一個在執行，得到 %v", got)
			}
			for _, w := range responses {
				if w.Code == 409 && w.Body.String() != `{"error":"IMPORT_IN_PROGRESS","message":"您已有匯入進行中，請稍候完成後再試"}` {
					t.Errorf("得到 %s", w.Body)
				}
			}
			// 做完就放開，另一種匯入也不受影響。
			h.Want("u", "POST", path+"/import", body, 200, `{"imported":0,"skipped":1,"errors":[],"warnings":[]}`)
		})
	}
}

// 過渡期與多個程式同時執行時，記憶體裡的鎖擋不住，要靠資料庫的鎖。這裡每個請求都由不同的伺服器處理。
func TestConcurrentImports(t *testing.T) {
	t.Parallel()
	const workers = testdb.Workers
	held := `SELECT sum(CASE WHEN type = 'buy' THEN shares ELSE -shares END)::float8 FROM stock_transactions`
	buy := func(t *testing.T, s *store.Store, date string) {
		testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, account_id, note, linked_dividend_id)
			VALUES ('buy', 'u', 'u-tw', $1, 'buy', 100, 40, 'u-sec', '', '')`, date)
	}
	for _, c := range []struct {
		name, table string
		prepare     func(*testing.T, *store.Store)
		send        func(t *testing.T, s *store.Store, h *testapi.API, i int) *httptest.ResponseRecorder
		count       string  // 查出來的數字
		want        float64 // 上鎖時
		broken      float64 // 不上鎖時
	}{
		{"同一份交易", "stock_transactions", nil, func(t *testing.T, _ *store.Store, h *testapi.API, _ int) *httptest.ResponseRecorder {
			return h.Do("u", "POST", tradesPath+"/import", rowsBody(t, sellRow(50, nil), sellRow(51, nil)))
		}, `SELECT count(*)::float8 FROM stock_transactions`, 2, 2 * workers},
		{"同一份股利", "stock_dividends", nil, func(t *testing.T, _ *store.Store, h *testapi.API, _ int) *httptest.ResponseRecorder {
			return h.Do("u", "POST", dividendsPath+"/import", rowsBody(t, object{"date": "2026-05-04", "symbol": "2330", "cashDividend": 100, "stockDividend": 1,
				"accountName": "元大", "reinvest": "是", "reinvestShares": 1, "reinvestPrice": 50}))
		}, `SELECT ((SELECT count(*) FROM stock_dividends) + (SELECT count(*) FROM stock_transactions))::float8`, 3, 3 * workers},
		{"同一檔新股票", "stocks", nil, func(t *testing.T, s *store.Store, h *testapi.API, i int) *httptest.ResponseRecorder {
			if i%2 == 0 {
				return h.Do("u", "POST", dividendsPath+"/import", rowsBody(t, object{"date": fmt.Sprintf("2026-05-%02d", i+1), "symbol": "9999", "stockDividend": 1, "accountName": "元大"}))
			}
			return h.Do("u", "POST", tradesPath+"/import", rowsBody(t, sellRow(i+1, object{"symbol": "9999"})))
		}, `SELECT count(*)::float8 FROM stocks WHERE symbol = '9999'`, 1, workers},
		// 持有 100 股，手動賣出 100 股的同時匯入同一筆賣出。先後都只會賣掉一次。
		{"匯入與賣出", "stock_transactions", func(t *testing.T, s *store.Store) { buy(t, s, "2026-05-01") }, func(t *testing.T, s *store.Store, h *testapi.API, i int) *httptest.ResponseRecorder {
			if i%2 == 0 {
				return h.Do("u", "POST", tradesPath, `{"stockId":"u-tw","type":"sell","date":"2026-05-04","shares":100,"price":50}`)
			}
			return h.Do("u", "POST", tradesPath+"/import", rowsBody(t, sellRow(50, nil)))
		}, held, 0, 100 - 100*workers},
		// 當天只買 100 股，每個請求都要用它當沖。
		{"現股當沖", "stock_transactions", func(t *testing.T, s *store.Store) { buy(t, s, "2026-05-04") }, func(t *testing.T, s *store.Store, h *testapi.API, i int) *httptest.ResponseRecorder {
			return h.Do("u", "POST", tradesPath+"/import", rowsBody(t, sellRow(i+1, object{"dayTrade": "是", "accountName": "元大"})))
		}, held, 0, 100 - 100*workers},
		// 刪除帳戶會確認沒有當沖交易。不管誰先，都不能留下指向已刪除帳戶的當沖。
		{"刪除帳戶", "stock_transactions", func(t *testing.T, s *store.Store) { buy(t, s, "2026-05-04") }, func(t *testing.T, s *store.Store, h *testapi.API, i int) *httptest.ResponseRecorder {
			if i == 0 { // 等其他請求都讀完帳戶、停在寫入前才刪除
				for range 3000 {
					if testdb.Waiting(t, s) >= workers-1 {
						break
					}
					time.Sleep(10 * time.Millisecond)
				}
				h.Do("u", "DELETE", "/api/accounts/u-sec", "")
				return nil
			}
			return h.Do("u", "POST", tradesPath+"/import", rowsBody(t, sellRow(i+1, object{"dayTrade": "是", "accountName": "元大"})))
		}, `SELECT count(*)::float8 FROM stock_transactions t WHERE day_trade = 1 AND NOT EXISTS (SELECT 1 FROM accounts a WHERE a.id = t.account_id)`, 0, workers - 1},
	} {
		t.Run(c.name, func(t *testing.T) {
			testdb.LockCases(t, nil, func(t *testing.T, s *store.Store, locked bool) {
				seed(t, s, "u")
				if c.prepare != nil {
					c.prepare(t, s)
				}
				servers := make([]*testapi.API, workers)
				for i := range servers {
					servers[i] = newAPI(t, s, accounts.Register)
				}
				servers[0].Do("u", "GET", tradesPath, "")
				testdb.Held(t, s, c.table, func(i int) {
					if w := c.send(t, s, servers[i], i); w != nil && w.Code != 200 && w.Code != 201 && w.Code != 400 {
						t.Errorf("第 %d 個得到 %d %s", i, w.Code, w.Body)
					}
				})
				want := c.want
				if !locked {
					want = c.broken
				}
				if got := testdb.One[float64](t, s, c.count); got != want {
					t.Errorf("得到 %v，應為 %v", got, want)
				}
			})
		})
	}
}

// 20 個使用者同時匯入同一份匯出檔。識別碼全站不能重複，後寫入的要改用新的，不能失敗。
func TestSameFileFromManyUsers(t *testing.T) {
	t.Parallel()
	s := testdb.NewSize(t, testdb.Workers+2)
	h := newAPI(t, s)
	for i := range testdb.Workers {
		seed(t, s, fmt.Sprintf("u%d", i))
		h.Do(fmt.Sprintf("u%d", i), "GET", tradesPath, "")
	}
	testdb.Warm(t, s, testdb.Workers)
	body := rowsBody(t, sellRow(50, object{"transactionId": knownID(1)}), sellRow(51, object{"transactionId": knownID(2)}))
	testdb.Held(t, s, "stock_transactions", func(i int) {
		w := h.Do(fmt.Sprintf("u%d", i), "POST", tradesPath+"/import", body)
		if w.Code != 200 || w.Body.String() != `{"imported":2,"skipped":0,"errors":[],"warnings":[]}` {
			t.Errorf("第 %d 個得到 %d %s", i, w.Code, w.Body)
		}
	})
	if got := testdb.One[string](t, s, `SELECT count(*) || ' ' || count(*) FILTER (WHERE id LIKE '5eed%') FROM stock_transactions`); got != "40 2" {
		t.Errorf("得到 %s", got)
	}
}
