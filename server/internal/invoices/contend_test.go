package invoices

import (
	"context"
	"net/http"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 20 張發票同時搶同一筆支出，只有一張綁得到，其他的都要得到明確的理由。
func TestOnePaymentBindsOneInvoice(t *testing.T) {
	testdb.LockCases(t, []string{"expense_invoices"}, func(t *testing.T, db *store.Store, locked bool) {
		testdb.User(t, db, "u1")
		s := open(t, db, nil)
		s.expense("u1", "pay", "2026-11-08", 120)
		rows := make([]obj, testdb.Workers)
		for i := range rows {
			rows[i] = receipt(i+1, "2026-11-07", 150)
		}
		s.load(rows...)
		ids := make([]string, len(rows))
		for i := range ids {
			ids[i] = s.invoice(i + 1)
		}
		responses := testdb.Contend(t, db, s, func(i int) *http.Request {
			return s.Request("u1", "PATCH", "/api/invoices/"+ids[i], `{"transactionId":"pay"}`)
		})
		got := testdb.Statuses(responses)
		clean := got[200] == 1 && got[409] == testdb.Workers-1
		if clean != locked {
			t.Errorf("上鎖 %v 時的狀態碼是 %v", locked, got)
		}
	})
}

// 兩個程式同時補上同一張發票的品項，不能重複，也不能有人失敗。
func TestResyncUnderContention(t *testing.T) {
	testdb.LockCases(t, []string{"expense_invoice_items"}, func(t *testing.T, db *store.Store, locked bool) {
		testdb.User(t, db, "u1")
		first := open(t, db, nil)
		first.expense("u1", "pay", "2026-11-08", 120)
		first.load(receipt(1, "2026-11-08", 120, item("食材", "100")))
		var arrived sync.WaitGroup
		arrived.Add(testdb.Workers)
		sites := make([]*site, testdb.Workers) // 同一個程式裡同一個人不能同時同步，所以各開一個
		for i := range sites {
			sites[i] = open(t, db, nil)
			sites[i].provider.hold = func() { arrived.Done(); arrived.Wait() } // 全部查完才開始寫入
			sites[i].provider.pages = [][]obj{{receipt(1, "2026-11-08", 120, item("食材", "100"), item("紙巾", "50"))}}
		}
		failed := 0
		var mu sync.Mutex
		testdb.Together(testdb.Workers, func(i int) {
			if w := sites[i].Do("u1", "POST", "/api/invoices/sync", "{}"); w.Code != 200 {
				mu.Lock()
				failed++
				mu.Unlock()
			}
		})
		if (failed == 0) != locked {
			t.Errorf("上鎖 %v 時有 %d 個同步失敗", locked, failed)
		}
		if d := first.detail(first.invoice(1)); column(d, "netAmount") != "[80 40]" {
			t.Errorf("得到 %v", d)
		}
	})
}

// 同時換連線時只有一個成功，其他人要重新設定，不能默默蓋掉別人剛存好的金鑰。
//
// 沒有不上鎖的對照組：寫入前會先更新同一列 user_settings，少了發票鎖也會排隊。
func TestConnectionIsReplacedOnce(t *testing.T) {
	db := testdb.NewSize(t, testdb.Workers)
	testdb.User(t, db, "u1")
	s := open(t, db, nil)
	s.connect("u1")
	testdb.Warm(t, db, testdb.Workers)
	var arrived sync.WaitGroup
	arrived.Add(testdb.Workers)
	s.provider.verify = func() { arrived.Done(); arrived.Wait() } // 全部都讀到舊的版本才繼續
	responses := testdb.Contend(t, db, s, func(int) *http.Request {
		return s.Request("u1", "PUT", "/api/invoices/settings", `{"allocationMethod":"manual","token":"`+goodToken+`"}`)
	})
	if got := testdb.Statuses(responses); got[200] != 1 || got[409] != testdb.Workers-1 {
		t.Errorf("狀態碼是 %v", got)
	}
}

// 刪除交易的人先鎖交易、再拿發票鎖。發票端挑選交易時不等待，兩邊同時進行才不會互相卡住。
func TestDeletingTransactionsWhileBinding(t *testing.T) {
	db := testdb.NewSize(t, testdb.Workers)
	testdb.User(t, db, "u1")
	s := open(t, db, nil)
	pays := []string{"p0", "p1", "p2", "p3", "p4"}
	for _, id := range pays {
		s.expense("u1", id, "2026-11-08", 120)
	}
	s.load(receipt(1, "2026-11-07", 150), receipt(2, "2026-11-07", 150))
	ids := []string{s.invoice(1), s.invoice(2)}
	testdb.SlowWrites(t, db, "expense_invoices")
	testdb.Warm(t, db, testdb.Workers)
	testdb.Together(testdb.Workers, func(i int) {
		if i%2 == 0 {
			w := s.Do("u1", "PATCH", "/api/invoices/"+ids[i/2%2], `{"transactionId":"`+pays[i%5]+`"}`)
			if w.Code != 200 && w.Code != 404 && w.Code != 409 {
				t.Errorf("綁定得到 %d %s", w.Code, w.Body)
			}
			return
		}
		err := db.InTx(t.Context(), func(tx pgx.Tx) error {
			lock := func() error {
				return LockTransactionDeletion(t.Context(), tx, "u1", []string{pays[i%5], pays[(i+1)%5]})
			}
			if i == 1 {
				lock = func() error { return LockAllTransactionDeletion(t.Context(), tx, "u1") }
			}
			if err := lock(); err != nil {
				return err
			}
			_, err := tx.Exec(t.Context(), "DELETE FROM transactions WHERE id = ANY($1)", []string{pays[i%5], pays[(i+1)%5]})
			return err
		})
		if err != nil {
			t.Errorf("刪除交易失敗：%v", err)
		}
	})
	if n := testdb.One[int](t, db, "SELECT count(*) FROM expense_invoices WHERE transaction_id IS NOT NULL"); n != 0 {
		t.Errorf("交易都刪了，還有 %d 張發票綁定", n)
	}
}

// 交易正被別人修改時先略過配對，之後補做。別的程式正在寫入這本帳本時不等待。
func TestRetryMatches(t *testing.T) {
	s := newSite(t)
	s.expense("u1", "pay", "2026-11-08", 120)
	s.connect("u1")
	editing := begin(t, s.db)
	if _, err := editing.Exec(t.Context(), "SELECT id FROM transactions WHERE id = 'pay' FOR UPDATE"); err != nil {
		t.Fatal(err)
	}
	s.load(receipt(1, "2026-11-08", 120))
	id := s.invoice(1)
	if d := s.detail(id); d["matchReason"] != "pending" {
		t.Errorf("交易被鎖住時得到 %v", d)
	}
	if err := editing.Rollback(t.Context()); err != nil { // 放棄修改不會觸發配對
		t.Fatal(err)
	}

	bound := func() bool { return s.detail(id)["bindingStatus"] == "linked" }
	svc := From(s.d)
	svc.RetryMatches(t.Context())
	if bound() {
		t.Error("沒有交給 Go 的工作仍執行了")
	}
	s.d.Env = config.FromMap(map[string]string{"ASSETPILOT_GO_JOBS": "webhook, invoice-match"})
	writing := begin(t, s.db)
	if err := LockChanges(t.Context(), writing, "u1"); err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(t.Context(), 5*time.Second)
	defer cancel()
	svc.RetryMatches(ctx)
	if ctx.Err() != nil || bound() {
		t.Errorf("別人持有發票鎖時應略過：%v，已配對 %v", ctx.Err(), bound())
	}
	if err := writing.Rollback(t.Context()); err != nil {
		t.Fatal(err)
	}
	svc.RetryMatches(t.Context())
	if !bound() {
		t.Error("沒有補做配對")
	}
}

func begin(t *testing.T, db *store.Store) pgx.Tx {
	t.Helper()
	tx, err := db.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = tx.Rollback(context.Background()) })
	return tx
}

// 使用者中途離開時同步仍會做完，和 Node 相同。
func TestSyncFinishesAfterTheUserLeaves(t *testing.T) {
	s := newSite(t)
	s.provider.pages = [][]obj{{receipt(1, "2026-11-08", 120)}}
	s.connect("u1")
	ctx, leave := context.WithCancel(t.Context())
	s.provider.hold = leave
	r := s.Request("u1", "POST", "/api/invoices/sync", "{}").WithContext(ctx)
	w := &strings.Builder{}
	s.ServeHTTP(discard{w}, r)
	if n := testdb.One[int](t, s.db, "SELECT count(*) FROM expense_invoices"); n != 1 {
		t.Errorf("離開後匯入了 %d 張：%s", n, w)
	}
}

type discard struct{ *strings.Builder }

func (discard) Header() http.Header { return http.Header{} }
func (discard) WriteHeader(int)     {}
