package webhooks

import (
	"fmt"
	"net/http"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// disableAll 對應復原流程裡的呼叫。
func (f *fixture) disableAll(user string) (n int64) {
	f.t.Helper()
	err := f.db.InTx(f.t.Context(), func(tx pgx.Tx) (err error) {
		n, err = DisableAll(f.t.Context(), tx, user, f.d.NowMS())
		return err
	})
	if err != nil {
		f.t.Error(err)
	}
	return n
}

// 停用之後，還沒送出和等待重試的投遞都不再送出，重新啟用也不會補送。
func TestDisabledSubscriptionStopsDeliveries(t *testing.T) {
	for _, recovery := range []bool{false, true} {
		t.Run(fmt.Sprintf("復原=%v", recovery), func(t *testing.T) {
			db, sent := newDB(t), 0
			f := setup(t, db, func(w http.ResponseWriter, _ *http.Request) { sent++; w.WriteHeader(http.StatusServiceUnavailable) })
			id := f.subscribe("u1", "transaction.created")
			f.emit("u1", "retry")
			f.deliver()
			f.emit("u1", "waiting")
			if got := testdb.One[int](t, db, "SELECT count(*) FROM webhook_deliveries WHERE status = 'pending'"); got != 2 || sent != 1 {
				t.Fatalf("停用前有 %d 筆待送，已送 %d 次", got, sent)
			}
			reason := errDisabled
			if recovery {
				reason = errRecovered
				if n := f.disableAll("u1"); n != 1 {
					t.Errorf("停用 %d 組", n)
				}
			} else if _, ok, err := f.update(t.Context(), always, "u1", id, jsin.Body{"active": false}); !ok || err != nil {
				t.Fatal(ok, err)
			}
			f.ms.Add(time.Hour.Milliseconds())
			f.deliver()
			if _, ok, err := f.update(t.Context(), always, "u1", id, jsin.Body{"active": true}); !ok || err != nil {
				t.Fatal(ok, err)
			}
			f.ms.Add(time.Hour.Milliseconds())
			f.deliver()
			if n := testdb.One[int](t, db, "SELECT count(*) FROM webhook_deliveries WHERE status = 'failed' AND last_error = $1", reason); n != 2 || sent != 1 {
				t.Errorf("取消 %d 筆，共送出 %d 次", n, sent)
			}
		})
	}
}

// 送到一半時剛好復原：這一次已經送出，但不能再排定重試。別人的投遞不受影響。
func TestRecoveryDuringDeliveryStopsRetry(t *testing.T) {
	db := newDB(t)
	var f *fixture
	sent := 0
	f = setup(t, db, func(w http.ResponseWriter, _ *http.Request) {
		if sent++; sent == 1 {
			f.disableAll("u1")
		}
		w.WriteHeader(http.StatusServiceUnavailable)
	})
	f.subscribe("u1", "transaction.created")
	f.emit("u1", "tx1")
	f.deliver()
	if got := f.stored("user_id = 'u1'"); got.Status != "failed" || got.Retry != 0 || got.Error != errRecovered {
		t.Errorf("%+v", got)
	}
	f.subscribe("u2", "transaction.created")
	f.emit("u2", "tx2")
	f.disableAll("u1")
	f.deliver()
	if got := f.stored("user_id = 'u2'"); got.Status != "pending" || got.Attempts != 1 || sent != 2 {
		t.Errorf("別人的投遞 %+v，共送出 %d 次", got, sent)
	}
}

// 復原時若有交易正在寫入事件，要等它提交再一起取消。對照組不鎖訂閱，會留下待送的事件。
func TestDisablingWaitsForEvents(t *testing.T) {
	for _, locked := range []bool{false, true} {
		t.Run(fmt.Sprintf("上鎖=%v", locked), func(t *testing.T) {
			db := testdb.NewSize(t, 4)
			testdb.User(t, db, "u1")
			f := setup(t, db, nil)
			f.subscribe("u1", "transaction.created")
			done := make(chan struct{})
			err := db.InTx(t.Context(), func(tx pgx.Tx) error {
				in := tx
				if !locked {
					in = withoutRowLock{tx}
				}
				if _, err := EmitTransactionEvent(t.Context(), in, "u1", TransactionCreated, TransactionEventRow{ID: "tx"}, 1); err != nil {
					return err
				}
				go func() { defer close(done); f.disableAll("u1") }()
				for range 200 { // 等到對方卡在鎖上，或已經做完
					select {
					case <-done:
						return nil
					case <-time.After(10 * time.Millisecond):
					}
					if testdb.Waiting(t, db) > 0 {
						return nil
					}
				}
				t.Error("停用沒有完成也沒有等待")
				return nil
			})
			<-done
			pending := testdb.One[int](t, db, "SELECT count(*) FROM webhook_deliveries WHERE status = 'pending'")
			if err != nil || pending != map[bool]int{false: 1, true: 0}[locked] {
				t.Errorf("留下 %d 筆待送，%v", pending, err)
			}
		})
	}
}
