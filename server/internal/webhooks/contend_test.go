package webhooks

import (
	"context"
	"fmt"
	"net/http"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 20 個投遞同時執行，分屬兩個程式，每筆只能送一次。
// 對照組讓領取沒有效果，必須看得到重複投遞。
func TestEachEventIsSentOnce(t *testing.T) {
	for _, claiming := range []bool{false, true} {
		t.Run(fmt.Sprintf("領取=%v", claiming), func(t *testing.T) {
			db := testdb.NewSize(t, testdb.Workers)
			testdb.User(t, db, "u1")
			var mu sync.Mutex
			sent := map[string]int{}
			receive := func(_ http.ResponseWriter, r *http.Request) {
				mu.Lock()
				sent[r.Header.Get("X-AssetPilot-Delivery")]++
				mu.Unlock()
				time.Sleep(20 * time.Millisecond)
			}
			programs := []*fixture{setup(t, db, receive), setup(t, db, receive)}
			programs[0].subscribe("u1", "transaction.created")
			for range 5 {
				programs[0].emit("u1", "tx")
			}
			if !claiming {
				testdb.Exec(t, db, `CREATE FUNCTION ignore_claim() RETURNS trigger LANGUAGE plpgsql AS
					'BEGIN IF NEW.status = ''pending'' THEN NEW.next_retry_at := OLD.next_retry_at; END IF; RETURN NEW; END'`)
				testdb.Exec(t, db, "CREATE TRIGGER ignore_claim BEFORE UPDATE ON webhook_deliveries FOR EACH ROW EXECUTE FUNCTION ignore_claim()")
			}
			testdb.Warm(t, db, testdb.Workers)
			var processed atomic.Int64
			testdb.Together(testdb.Workers, func(i int) {
				n, _, err := programs[i%2].deliverDue(t.Context(), nil)
				if err != nil {
					t.Error(err)
				}
				processed.Add(int64(n))
			})
			repeated := 0
			for _, n := range sent {
				repeated += n - 1
			}
			if len(sent) != 5 || claiming && (repeated != 0 || processed.Load() != 5) || !claiming && repeated == 0 {
				t.Errorf("領取有效 %v：送出 %v，處理 %d 筆", claiming, sent, processed.Load())
			}
		})
	}
}

func TestSubscriptionLimitUnderContention(t *testing.T) {
	testdb.LockCases(t, []string{"webhook_subscriptions"}, func(t *testing.T, s *store.Store, locked bool) {
		testdb.User(t, s, "u1")
		f := setup(t, s, nil)
		var refused atomic.Int32
		testdb.Race(t, s, func(int) {
			if _, _, err := f.create(t.Context(), always, "u1", hookURL, nil); rejected(err) == (rejection{"Webhook 訂閱已達上限（10 組），請先刪除既有訂閱", "SubscriptionLimitReached", 400}) {
				refused.Add(1)
			} else if err != nil {
				t.Error(err)
			}
		})
		n := testdb.One[int](t, s, "SELECT count(*) FROM webhook_subscriptions")
		if locked && (n != 10 || refused.Load() != 10) || !locked && n <= 10 {
			t.Errorf("上鎖 %v：建立 %d 組，拒絕 %d 次", locked, n, refused.Load())
		}
	})
}

// withoutRowLock 只給對照組使用，拿掉寫入事件時對訂閱的鎖。
type withoutRowLock struct{ pgx.Tx }

func (tx withoutRowLock) Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error) {
	return tx.Tx.Query(ctx, strings.ReplaceAll(sql, "FOR KEY SHARE", ""), args...)
}

// 刪除訂閱時若有交易正在寫入事件，要等它提交再一起刪，不能留下沒有訂閱的事件。
func TestDeletingWaitsForEvents(t *testing.T) {
	for _, locked := range []bool{false, true} {
		t.Run(fmt.Sprintf("上鎖=%v", locked), func(t *testing.T) {
			db := testdb.NewSize(t, testdb.Workers)
			testdb.User(t, db, "u1")
			f := setup(t, db, nil)
			var subscriptions []string
			for range 10 {
				subscriptions = append(subscriptions, f.subscribe("u1", "transaction.created"))
			}
			testdb.Warm(t, db, testdb.Workers)
			testdb.Together(testdb.Workers, func(i int) {
				if i%2 == 0 {
					time.Sleep(20 * time.Millisecond)
					if _, err := f.remove(t.Context(), "u1", subscriptions[i/2]); err != nil {
						t.Error(err)
					}
					return
				}
				err := db.InTx(t.Context(), func(tx pgx.Tx) error {
					if !locked {
						tx = withoutRowLock{tx}
					}
					if _, err := EmitTransactionEvent(t.Context(), tx, "u1", TransactionCreated, TransactionEventRow{ID: "tx"}, 1); err != nil {
						return err
					}
					time.Sleep(60 * time.Millisecond)
					return nil
				})
				if err != nil {
					t.Error(err)
				}
			})
			orphans := testdb.One[int](t, db, "SELECT count(*) FROM webhook_deliveries WHERE subscription_id NOT IN (SELECT id FROM webhook_subscriptions)")
			if locked && orphans != 0 || !locked && orphans == 0 {
				t.Errorf("上鎖 %v：留下 %d 筆沒有訂閱的事件", locked, orphans)
			}
		})
	}
}

// 同時修改不同欄位，兩邊的內容都要留下。
func TestConcurrentUpdatesKeepBothFields(t *testing.T) {
	db := testdb.NewSize(t, testdb.Workers)
	testdb.User(t, db, "u1")
	f := setup(t, db, nil)
	id := f.subscribe("u1", "transaction.created")
	testdb.SlowWrites(t, db, "webhook_subscriptions")
	testdb.Warm(t, db, testdb.Workers)
	patches := []jsin.Body{{"url": "https://example.com/new"}, {"events": "transaction.deleted"}, {"active": false}}
	testdb.Together(testdb.Workers, func(i int) {
		if _, ok, err := f.update(t.Context(), always, "u1", id, patches[i%3]); err != nil || !ok {
			t.Error(ok, err)
		}
	})
	list, err := f.list(t.Context(), "u1")
	if err != nil || len(list) != 1 || list[0].URL != "https://example.com/new" || list[0].Active || strings.Join(list[0].Events, " ") != "transaction.deleted" {
		t.Errorf("%+v %v", list, err)
	}
}
