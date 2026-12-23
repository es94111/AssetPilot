package transactions_test

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/es94111/AssetPilot/server/internal/categories"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/transactions"
)

// crowd 建立開滿連線的測試庫。locks 為 false 時擁有者鎖失去作用，用來做對照組或模擬 Node 的程序。
func crowd(t *testing.T, locks bool) env {
	t.Helper()
	const conns = testdb.Workers + 3 // 多一個刪除分類的工作，再加上 gated 自己用的兩條
	e := prepare(t, testdb.NewSize(t, conns))
	if !locks {
		testdb.DisableLocks(t, e.s)
	}
	testdb.SlowWrites(t, e.s, "transactions")
	testdb.Warm(t, e.s, conns)
	return e
}

// gated 同時執行 n 個工作，等每一個都已完成或卡在鎖上，才放行 transactions 的寫入。
// 這樣不管電腦多忙，每個工作都已經讀完、還沒寫入，對照組一定會出錯。
func (e env) gated(n int, work func(i int)) {
	e.t.Helper()
	gate, err := e.s.Pool.Begin(e.t.Context())
	e.must(err)
	defer func() { _ = gate.Rollback(context.WithoutCancel(e.t.Context())) }()
	_, err = gate.Exec(e.t.Context(), "LOCK TABLE transactions IN SHARE MODE")
	e.must(err)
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
		if ready = int(done.Load())+waiting(e.t, e.s) >= n; ready {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	e.must(gate.Commit(e.t.Context()))
	<-finished
	if !ready {
		e.t.Error("不是每個工作都走到寫入前")
	}
}

// send 用 gated 送出 Workers 個請求。
func (e env) send(request func(i int) *http.Request) []*httptest.ResponseRecorder {
	e.t.Helper()
	requests := make([]*http.Request, testdb.Workers)
	responses := make([]*httptest.ResponseRecorder, testdb.Workers)
	for i := range requests {
		requests[i], responses[i] = request(i), httptest.NewRecorder()
	}
	e.gated(testdb.Workers, func(i int) { e.ServeHTTP(responses[i], requests[i]) })
	return responses
}

// waiting 是卡在資料庫鎖的連線數。
func waiting(t *testing.T, s *store.Store) int {
	t.Helper()
	return testdb.One[int](t, s, "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'")
}

func deadlocked(err error) bool {
	pg, ok := errors.AsType[*pgconn.PgError](err)
	return ok && pg.Code == "40P01"
}

func rejected(err error) bool {
	_, ok := errors.AsType[*httpapi.RejectError](err)
	return ok
}

// 重送靠唯一索引擋住。DisableLocks 模擬 Node 程序同時寫入，拿掉索引的對照組會存進很多筆。
func TestResendTogether(t *testing.T) {
	for _, c := range []struct{ name, route, body, main string }{
		{"支出", path, `{"type":"expense","amount":10,"accountId":"card","fxFee":3,"clientRef":"` + ref("a") + `"}`, "type = 'expense' AND is_fx_fee = 0"},
		{"轉帳", path + "/transfer", `{"fromId":"bank","toId":"cash","amount":10,"clientRef":"` + ref("a") + `"}`, "type = 'transfer_out'"},
	} {
		for _, indexed := range []bool{false, true} {
			t.Run(fmt.Sprintf("%s/唯一索引=%v", c.name, indexed), func(t *testing.T) {
				e := crowd(t, false)
				if !indexed {
					testdb.Exec(t, e.s, "DROP INDEX idx_transactions_client_ref")
				}
				responses := e.send(func(int) *http.Request { return e.Request("u", "POST", c.route, c.body) })
				saved := e.count(c.main)
				if got := testdb.Statuses(responses); got[201] != testdb.Workers {
					t.Fatalf("重送全部都要成功：%v", got)
				}
				if indexed != (saved == 1) {
					t.Fatalf("唯一索引=%v 時存了 %d 筆", indexed, saved)
				}
				if !indexed {
					return
				}
				if n := e.count("true"); n != 2 {
					t.Errorf("連動的那一筆也只能有一筆，共 %d 筆", n)
				}
				if c.name == "轉帳" {
					return
				}
				inserted, id := 0, e.row(testapi.Read[created](t, responses[0], 201).ID)["id"]
				for _, w := range responses {
					got := testapi.Read[created](t, w, 201)
					if got.Inserted {
						inserted++
					}
					if got.ID != id || got.FeeID == nil || got.FXFee != 3 {
						t.Errorf("拿到不同的交易：%+v", got)
					}
				}
				if inserted != 1 {
					t.Errorf("有 %d 個回應說自己新增了資料", inserted)
				}
			})
		}
	}
}

// 20 個請求同時把交易記到同一個分類，途中分類被刪除，不能留下指向已刪除分類的交易。
// 新增和改分類都要先拿 transactions 鎖，才檢查分類還在不在。
func TestCategoryDeletedWhileInUse(t *testing.T) {
	const body = `{"type":"expense","amount":1,"date":"2026-01-01","categoryId":"lunch"}`
	for _, edit := range []bool{false, true} {
		// last 是等 20 個請求都檢查過分類、停在寫入前，才開始刪除。不上鎖時一定會出錯。
		for _, c := range []struct{ locks, last bool }{{false, true}, {true, true}, {true, false}} {
			t.Run(fmt.Sprintf("改分類=%v/上鎖=%v/最後才刪除=%v", edit, c.locks, c.last), func(t *testing.T) {
				e := crowd(t, c.locks)
				requests := make([]*http.Request, testdb.Workers)
				for i := range requests {
					requests[i] = e.Request("u", "POST", path, body)
					if edit {
						id := e.create(`{"type":"expense","amount":1}`).ID
						requests[i] = e.Request("u", "PUT", path+"/"+id, body)
					}
				}
				e.gated(testdb.Workers+1, func(i int) {
					if i < testdb.Workers {
						w := httptest.NewRecorder()
						if e.ServeHTTP(w, requests[i]); w.Code != 200 && w.Code != 201 && w.Code != 400 {
							t.Errorf("%d %s", w.Code, w.Body)
						}
						return
					}
					for c.last && waiting(t, e.s) < testdb.Workers {
						time.Sleep(10 * time.Millisecond)
					}
					err := e.s.InTx(t.Context(), func(tx pgx.Tx) error {
						_, err := categories.Delete(t.Context(), tx, "u", "lunch")
						return err
					})
					if err != nil && !rejected(err) {
						t.Error(err)
					}
				})
				orphans := e.count("category_id <> '' AND NOT EXISTS (SELECT 1 FROM categories c WHERE c.id = category_id)")
				if c.locks != (orphans == 0) {
					t.Errorf("上鎖=%v 時有 %d 筆交易的分類已被刪除", c.locks, orphans)
				}
			})
		}
	}
}

// 同一個版本只能修改成功一次。沒有先鎖住資料列的對照組，後面的會蓋掉前面的。
func TestUpdateSameVersionTogether(t *testing.T) {
	e := crowd(t, true)
	tx := e.create(`{"type":"expense","amount":10,"accountId":"card","fxFee":1}`)
	responses := e.send(func(i int) *http.Request {
		return e.Request("u", "PUT", path+"/"+tx.ID, fmt.Sprintf(`{"type":"expense","date":"2026-01-01","amount":%d,"accountId":"card","fxFee":%d,"expectedUpdatedAt":%d}`, 100+i, i%2, tx.UpdatedAt))
	})
	if got := testdb.Statuses(responses); got[200] != 1 || got[409] != testdb.Workers-1 {
		t.Errorf("%v", got)
	}
	version := e.row(tx.ID)["updated_at"]
	overwritten := make([]bool, testdb.Workers)
	e.gated(testdb.Workers, func(i int) {
		if testdb.One[float64](t, e.s, "SELECT updated_at::float8 FROM transactions WHERE id = $1", tx.ID) == version {
			testdb.Exec(t, e.s, "UPDATE transactions SET updated_at = updated_at + 1 WHERE id = $1", tx.ID)
			overwritten[i] = true
		}
	})
	n := 0
	for _, ok := range overwritten {
		if ok {
			n++
		}
	}
	if n < 2 {
		t.Error("對照組沒有出錯，這個測試抓不到問題")
	}
}

// 不送版本的修改一個接一個完成，手續費最後不能多出來或變成孤兒。
func TestFeeStaysPairedTogether(t *testing.T) {
	e := crowd(t, true)
	id := e.create(`{"type":"expense","amount":10,"accountId":"card"}`).ID
	responses := e.send(func(i int) *http.Request {
		return e.Request("u", "PUT", path+"/"+id, fmt.Sprintf(`{"type":"expense","date":"2026-01-01","amount":10,"accountId":"card","fxFee":%d}`, i%3))
	})
	if got := testdb.Statuses(responses); got[200] != testdb.Workers {
		t.Errorf("%v", got)
	}
	linked, _ := e.row(id)["linked_id"].(string)
	if fees := e.count("is_fx_fee = 1"); fees > 1 || fees != e.count("is_fx_fee = 1 AND id = $1 AND linked_id = $2", linked, id) || (linked == "") != (fees == 0) {
		t.Errorf("手續費有 %d 筆，原交易連到 %q", fees, linked)
	}
}

// waitForLock 等到有連線卡在資料庫的鎖。
func waitForLock(t *testing.T, s *store.Store) {
	t.Helper()
	for range 500 {
		if waiting(t, s) > 0 {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Fatal("沒有任何連線在等鎖")
}

// 修改交易是先鎖資料列，提交時才由觸發器拿發票鎖。刪除必須用同樣的順序。
// 這裡自己開交易，不用 InTx，它會重跑死結而看不出問題。
func TestDeleteTakesRowsBeforeInvoiceLock(t *testing.T) {
	invoiceFirst := func(ctx context.Context, tx pgx.Tx, id string) error {
		if err := store.LockOwner(ctx, tx, "expense-invoices", "u"); err != nil {
			return err
		}
		_, err := tx.Exec(ctx, "DELETE FROM transactions WHERE id = $1", id)
		return err
	}
	for _, reversed := range []bool{true, false} {
		t.Run(fmt.Sprintf("順序相反=%v", reversed), func(t *testing.T) {
			e, ctx := setup(t), t.Context()
			id := e.create(`{"type":"expense","amount":10}`).ID
			editing, err := e.s.Pool.Begin(ctx)
			e.must(err)
			defer func() { _ = editing.Rollback(context.WithoutCancel(ctx)) }()
			_, err = editing.Exec(ctx, "UPDATE transactions SET amount = 20 WHERE id = $1", id)
			e.must(err)
			deleting := make(chan error, 1)
			go func() {
				deleting <- pgx.BeginFunc(ctx, e.s.Pool, func(tx pgx.Tx) error {
					if reversed {
						return invoiceFirst(ctx, tx, id)
					}
					_, err := transactions.Delete(ctx, tx, e.d, transactions.DeleteInput{OwnerID: "u", TxID: id})
					return err
				})
			}()
			waitForLock(t, e.s)
			commitErr := editing.Commit(ctx)
			deleteErr := <-deleting
			if got := deadlocked(commitErr) || deadlocked(deleteErr); got != reversed {
				t.Errorf("死結=%v：修改 %v，刪除 %v", got, commitErr, deleteErr)
			}
			if !reversed && (commitErr != nil || deleteErr != nil || e.count("true") != 0) {
				t.Errorf("兩邊都應成功：%v %v", commitErr, deleteErr)
			}
		})
	}
}

// 轉帳的兩邊同時各自修改或刪除，要依 id 的順序上鎖。先鎖自己、再鎖另一筆的對照組會死結。
func TestTransferLegsLockInOrder(t *testing.T) {
	for _, ordered := range []bool{false, true} {
		t.Run(fmt.Sprintf("依序上鎖=%v", ordered), func(t *testing.T) {
			e := crowd(t, false) // Node 不拿擁有者鎖，只剩資料列的順序可以依靠
			var ids [][2]string
			for range testdb.Workers / 2 {
				pair := e.pair(transfer(""))
				ids = append(ids, [2]string{pair.Out.ID, pair.In.ID})
			}
			errs := make([]error, testdb.Workers)
			e.gated(testdb.Workers, func(i int) {
				ctx, own, other := t.Context(), ids[i/2][i%2], ids[i/2][1-i%2]
				errs[i] = pgx.BeginFunc(ctx, e.s.Pool, func(tx pgx.Tx) error {
					if !ordered {
						for _, id := range []string{own, other} {
							if _, err := tx.Exec(ctx, "UPDATE transactions SET note = '' WHERE id = $1", id); err != nil {
								return err
							}
						}
						return nil
					}
					if i%4 == 0 {
						_, err := transactions.Update(ctx, tx, e.d, transactions.UpdateInput{OwnerID: "u", TxID: own, Body: jsin.Body{
							"type": "transfer_out", "amount": 5.0, "date": "2026-01-01", "accountId": "bank",
						}})
						return err
					}
					_, err := transactions.Delete(ctx, tx, e.d, transactions.DeleteInput{OwnerID: "u", TxID: own})
					return err
				})
			})
			n := 0
			for _, err := range errs {
				if deadlocked(err) {
					n++
				} else if err != nil && !rejected(err) {
					t.Error(err)
				}
			}
			if ordered != (n == 0) {
				t.Errorf("依序上鎖=%v 時有 %d 次死結", ordered, n)
			}
		})
	}
}

// 新增、修改、刪除、轉帳和發票自動配對同時進行。不能死結，配對的結果也要和交易相符。
func TestMixedWritesWithInvoiceMatching(t *testing.T) {
	e := crowd(t, true)
	ctx := t.Context()
	var ids []string
	for i := range 5 {
		ids = append(ids, e.create(fmt.Sprintf(`{"type":"expense","amount":%d,"accountId":"card","fxFee":1,"date":"2026-01-01"}`, 100+i)).ID)
		testdb.Exec(t, e.s, `INSERT INTO expense_invoices (id, user_id, invoice_number, issue_date, issued_at, period, seller_name, seller_id, invoice_total, allocation_method)
			VALUES ($1, 'u', $1, '2026-01-01', '2026-01-01T00:00:00Z', '11502', '商店', '1', $2, 'proportional')`, fmt.Sprint("AB1234567", i), 100+i)
	}
	errs := make([]error, testdb.Workers)
	e.gated(testdb.Workers, func(i int) {
		id := ids[i%5]
		errs[i] = pgx.BeginFunc(ctx, e.s.Pool, func(tx pgx.Tx) error {
			switch i / 5 {
			case 0:
				_, err := tx.Exec(ctx, "SELECT match_expense_invoices('u')")
				return err
			case 1: // Node 過渡期只鎖資料列
				_, err := tx.Exec(ctx, "UPDATE transactions SET amount = amount + 1 WHERE id = $1", id)
				return err
			}
			if err := transactions.Lock(ctx, tx, "u"); err != nil {
				return err
			}
			var err error
			switch {
			case i/5 == 2:
				_, err = transactions.Update(ctx, tx, e.d, transactions.UpdateInput{OwnerID: "u", TxID: id, Body: jsin.Body{
					"type": "expense", "amount": float64(100 + (i+1)%5), "date": "2026-01-01", "accountId": "card", "fxFee": float64(i % 2),
				}})
			case i%2 == 0:
				_, err = transactions.Delete(ctx, tx, e.d, transactions.DeleteInput{OwnerID: "u", TxID: id})
			default:
				in := expense("")
				in.TWD, in.Currency, in.Date = float64(100+i%5), "TWD", "2026-01-01"
				_, err = transactions.InsertIncomeExpense(ctx, tx, now, in)
			}
			return err
		})
	})
	for i, err := range errs {
		if err != nil && !rejected(err) {
			t.Errorf("第 %d 個工作失敗：%v", i, err)
		}
	}
	if n := testdb.One[int](t, e.s, `SELECT count(*) FROM expense_invoices i WHERE transaction_id IS NOT NULL
		AND NOT EXISTS (SELECT 1 FROM transactions t WHERE t.id = i.transaction_id AND t.type = 'expense' AND t.is_fx_fee = 0)`); n != 0 {
		t.Errorf("有 %d 張發票連到不存在的交易", n)
	}
	if n := e.count("is_fx_fee = 1 AND NOT EXISTS (SELECT 1 FROM transactions m WHERE m.id = transactions.linked_id AND m.linked_id = transactions.id)"); n != 0 {
		t.Errorf("有 %d 筆手續費失去原交易", n)
	}
}
