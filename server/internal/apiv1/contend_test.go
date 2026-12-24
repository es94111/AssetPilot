package apiv1

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/categories"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// crowd 建立開滿連線的測試庫。locks 為 false 時擁有者鎖失去作用，用來做對照組。
func crowd(t *testing.T, locks bool) *env {
	t.Helper()
	const conns = testdb.Workers + 3 // 多一個刪除的工作，再加上 gated 自己用的兩條
	e := prepare(t, testdb.NewSize(t, conns))
	e.basics("u", "")
	if !locks {
		testdb.DisableLocks(t, e.s)
	}
	testdb.Warm(t, e.s, conns)
	return e
}

// waiting 是卡在資料庫鎖的連線數。
func (e *env) waiting() int {
	e.t.Helper()
	return testdb.One[int](e.t, e.s, "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'")
}

// gated 同時執行 n 個工作，等每一個都已完成或卡在鎖上，才放行 table 的寫入。
// 不管電腦多忙，每個工作都已經讀完、還沒寫入，對照組一定會出錯。
func (e *env) gated(table string, n int, work func(i int)) {
	e.t.Helper()
	gate, err := e.s.Pool.Begin(e.t.Context())
	if err != nil {
		e.t.Fatal(err)
	}
	defer func() { _ = gate.Rollback(context.WithoutCancel(e.t.Context())) }()
	if _, err = gate.Exec(e.t.Context(), "LOCK TABLE "+table+" IN SHARE MODE"); err != nil {
		e.t.Fatal(err)
	}
	var done atomic.Int64
	finished := make(chan struct{})
	go func() {
		defer close(finished)
		testdb.Together(n, func(i int) {
			defer done.Add(1)
			work(i)
		})
	}()
	ready := false
	for range 2000 {
		if ready = int(done.Load())+e.waiting() >= n; ready {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	if err := gate.Commit(e.t.Context()); err != nil {
		e.t.Error(err)
	}
	<-finished
	if !ready {
		e.t.Error("不是每個工作都走到寫入前")
	}
}

// send 用 gated 同時送出 Workers 個請求，回傳各狀態碼的次數。
func (e *env) send(table string, request func(i int) *http.Request) map[int]int {
	e.t.Helper()
	requests := make([]*http.Request, testdb.Workers)
	responses := make([]*httptest.ResponseRecorder, testdb.Workers)
	for i := range requests {
		requests[i], responses[i] = request(i), httptest.NewRecorder()
	}
	e.gated(table, testdb.Workers, func(i int) { e.ServeHTTP(responses[i], requests[i]) })
	return testdb.Statuses(responses)
}

const orphans = `transactions t WHERE (t.category_id <> '' AND NOT EXISTS (SELECT 1 FROM categories c WHERE c.id = t.category_id))
	OR (t.account_id <> '' AND NOT EXISTS (SELECT 1 FROM accounts a WHERE a.id = t.account_id))`

// 20 個請求同時使用一個分類或帳戶，途中它被刪除，不能留下指向已刪除資料的交易。
// last 是等 20 個請求都檢查過、停在寫入前才開始刪除，不上鎖時一定會出錯。
func TestDeletedWhileInUse(t *testing.T) {
	for _, target := range []string{"分類", "帳戶"} {
		for _, c := range []struct{ locks, last bool }{{false, true}, {true, true}, {true, false}} {
			t.Run(fmt.Sprintf("%s/上鎖=%v/最後才刪除=%v", target, c.locks, c.last), func(t *testing.T) {
				e := crowd(t, c.locks)
				body := `{"type":"expense","amount":1,"date":"2026-01-01","categoryId":"lunch"}`
				if target == "帳戶" {
					body = `{"type":"expense","amount":1,"date":"2026-01-01","accountId":"bank"}`
				}
				requests := make([]*http.Request, testdb.Workers)
				for i := range requests { // 一半新增，一半修改既有的交易
					requests[i] = e.request("u", "POST", "/transactions", body)
					if i%2 == 1 {
						id := fmt.Sprintf("old%d", i)
						e.spend(id, "u", "expense", 1, "2026-01-01", 1, nil, nil, "")
						requests[i] = e.request("u", "PATCH", "/transactions/"+id, body)
					}
				}
				e.gated("transactions", testdb.Workers+1, func(i int) {
					if i < testdb.Workers {
						w := httptest.NewRecorder()
						if e.ServeHTTP(w, requests[i]); w.Code != 200 && w.Code != 201 && w.Code != 400 {
							t.Errorf("%d %s", w.Code, w.Body)
						}
						return
					}
					for c.last && e.waiting() < testdb.Workers {
						time.Sleep(10 * time.Millisecond)
					}
					// 有交易時會被拒絕，那也是正確的結果。
					_ = e.s.InTx(t.Context(), func(tx pgx.Tx) error {
						if target == "帳戶" {
							return accounts.Delete(t.Context(), tx, "u", "bank", nil)
						}
						_, err := categories.Delete(t.Context(), tx, "u", "lunch")
						return err
					})
				})
				if n := e.count(orphans); c.locks != (n == 0) {
					t.Errorf("上鎖=%v 時有 %d 筆交易指向已刪除的%s", c.locks, n, target)
				}
			})
		}
	}
}

// 只改分類的路由另外鎖住分類的資料列，所以連 Node 同時刪除分類都擋得住。
// 對照組照同樣的順序檢查，但不鎖任何資料。
func TestSetCategoryWhileDeleted(t *testing.T) {
	for _, locks := range []bool{false, true} {
		t.Run(fmt.Sprintf("上鎖=%v", locks), func(t *testing.T) {
			e := crowd(t, locks)
			for i := range testdb.Workers {
				e.spend(fmt.Sprint(i), "u", "expense", 1, "2026-01-01", 1, nil, nil, "")
			}
			e.gated("transactions", testdb.Workers+1, func(i int) {
				if i == testdb.Workers {
					for e.waiting() < testdb.Workers {
						time.Sleep(10 * time.Millisecond)
					}
					_ = e.s.InTx(t.Context(), func(tx pgx.Tx) error {
						_, err := categories.Delete(t.Context(), tx, "u", "lunch")
						return err
					})
					return
				}
				if locks {
					w := httptest.NewRecorder()
					e.ServeHTTP(w, e.request("u", "PATCH", fmt.Sprintf("/transactions/%d/category", i), `{"categoryId":"lunch","expectedCategoryId":null}`))
					if w.Code != 200 {
						t.Errorf("%d %s", w.Code, w.Body)
					}
					return
				}
				if e.count("categories WHERE id = 'lunch'") == 1 {
					e.exec("UPDATE transactions SET category_id = 'lunch' WHERE id = $1", fmt.Sprint(i))
				}
			})
			if n := e.count(orphans); locks != (n == 0) {
				t.Errorf("上鎖=%v 時有 %d 筆交易指向已刪除的分類", locks, n)
			}
		})
	}
}

// 20 個請求都以為原本沒有分類，只能成功一個。修改與刪除同一個版本也只能成功一次。
// 對照組先讀再寫、不鎖資料列，後面的會蓋掉前面的。
func TestSameVersionTogether(t *testing.T) {
	setup := func(t *testing.T) *env {
		e := crowd(t, true)
		e.spend("t", "u", "expense", 1, "2026-01-01", 5, nil, nil, "")
		for i := range testdb.Workers {
			e.exec(`INSERT INTO categories (id, user_id, name, type, color, parent_id, sort_order, is_default) VALUES ($1, 'u', $1, 'expense', '#112233', 'food', 9, 0)`, fmt.Sprint("c", i))
		}
		return e
	}
	for name, request := range map[string]func(e *env, i int) *http.Request{
		"改分類": func(e *env, i int) *http.Request {
			return e.request("u", "PATCH", "/transactions/t/category", fmt.Sprintf(`{"categoryId":"c%d","expectedCategoryId":null}`, i))
		},
		"修改": func(e *env, i int) *http.Request {
			return e.request("u", "PATCH", "/transactions/t", fmt.Sprintf(`{"type":"expense","date":"2026-01-01","amount":%d,"expectedUpdatedAt":5}`, i+1))
		},
	} {
		t.Run(name, func(t *testing.T) {
			e := setup(t)
			if got := e.send("transactions", func(i int) *http.Request { return request(e, i) }); got[200] != 1 || got[409] != testdb.Workers-1 {
				t.Errorf("得到 %v", got)
			}
		})
	}
	t.Run("刪除", func(t *testing.T) {
		e := setup(t)
		got := e.send("transactions", func(int) *http.Request { return e.request("u", "DELETE", "/transactions/t?expectedUpdatedAt=5", "") })
		if got[200] != 1 || got[404] != testdb.Workers-1 {
			t.Errorf("得到 %v", got)
		}
	})
	t.Run("不上鎖的對照組", func(t *testing.T) {
		e := setup(t)
		var written atomic.Int64
		e.gated("transactions", testdb.Workers, func(i int) {
			if e.count("transactions WHERE id = 't' AND category_id IS NULL") == 1 {
				e.exec("UPDATE transactions SET category_id = $1 WHERE id = 't'", fmt.Sprint("c", i))
				written.Add(1)
			}
		})
		if written.Load() < 2 {
			t.Error("對照組沒有出錯，這個測試抓不到問題")
		}
	})
}

// 同名的分類與標籤只能建立一個，最後兩個帳戶不能同時刪光。分類與帳戶靠擁有者鎖，標籤靠唯一索引。
func TestResourcesTogether(t *testing.T) {
	for _, locks := range []bool{false, true} {
		t.Run(fmt.Sprintf("分類/上鎖=%v", locks), func(t *testing.T) {
			e := crowd(t, locks)
			got := e.send("categories", func(int) *http.Request {
				return e.request("u", "POST", "/categories", `{"name":"同名","type":"expense","color":"#112233"}`)
			})
			if n := e.count("categories WHERE name = '同名'"); locks != (n == 1) || n != got[201] {
				t.Errorf("上鎖=%v 時建立 %d 個，狀態碼 %v", locks, n, got)
			}
		})
		t.Run(fmt.Sprintf("帳戶/上鎖=%v", locks), func(t *testing.T) {
			e := crowd(t, locks)
			ids := []string{"bank", "usd", "card", "off", "unset"}
			got := e.send("accounts", func(i int) *http.Request { return e.request("u", "DELETE", "/accounts/"+ids[i%5], "") })
			if n := e.count("accounts"); locks != (n == 1) {
				t.Errorf("上鎖=%v 時剩下 %d 個帳戶，狀態碼 %v", locks, n, got)
			}
		})
		t.Run(fmt.Sprintf("標籤/唯一索引=%v", locks), func(t *testing.T) {
			e := crowd(t, false)
			if !locks {
				e.exec("DROP INDEX idx_transaction_tags_name")
			}
			got := e.send("transaction_tags", func(int) *http.Request { return e.request("u", "POST", "/tags", `{"name":"同名"}`) })
			if n := e.count("transaction_tags WHERE name = '同名'"); locks != (n == 1) || locks && got[409] != testdb.Workers-1 {
				t.Errorf("唯一索引=%v 時建立 %d 個，狀態碼 %v", locks, n, got)
			}
		})
	}
}
