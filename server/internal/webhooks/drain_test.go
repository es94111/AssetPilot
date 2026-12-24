package webhooks

import (
	"fmt"
	"io"
	"net/http"
	"slices"
	"strings"
	"sync"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// emitMany 一次寫入很多事件，和批次修改相同。
func (f *fixture) emitMany(user string, count int) {
	f.t.Helper()
	rows := make([]TransactionEventRow, count)
	for i := range rows {
		rows[i] = TransactionEventRow{ID: fmt.Sprint(user, "-", i), Type: "expense", Amount: 1, Date: "2026-01-01"}
	}
	err := f.db.InTx(f.t.Context(), func(tx pgx.Tx) error {
		_, err := EmitTransactionEvents(f.t.Context(), tx, user, TransactionUpdated, rows, f.d.NowMS())
		return err
	})
	if err != nil {
		f.t.Fatal(err)
	}
}

func (f *fixture) pending() int {
	f.t.Helper()
	return testdb.One[int](f.t, f.db, "SELECT count(*) FROM webhook_deliveries WHERE status = 'pending'")
}

// recorder 記下每個事件屬於誰，依送達的先後。
type recorder struct {
	mu   sync.Mutex
	seen []string
}

func (r *recorder) add(req *http.Request) string {
	body, _ := io.ReadAll(req.Body)
	who := "u1"
	if strings.Contains(string(body), `"id":"u2-`) {
		who = "u2"
	}
	r.mu.Lock()
	defer r.mu.Unlock()
	r.seen = append(r.seen, who)
	return who
}

// 批次修改 60 筆會寫入 60 個事件，觸發一次就要全部送完。其他人的事件輪流送，不必排在 60 筆後面。
func TestTriggerDeliversEverything(t *testing.T) {
	db, r := newDB(t), &recorder{}
	f := setup(t, db, func(_ http.ResponseWriter, req *http.Request) { r.add(req) })
	f.subscribe("u1", "transaction.updated")
	f.subscribe("u2", "transaction.updated")
	f.emitMany("u1", 60)
	f.ms.Add(1)
	f.emitMany("u2", 1)
	f.TriggerDelivery()
	f.d.Tasks.Wait()
	if n := f.pending(); n != 0 || len(r.seen) != 61 {
		t.Errorf("送出 %d 個，還有 %d 個沒有送", len(r.seen), n)
	}
	if at := slices.Index(r.seen, "u2"); at < 0 || at > 5 {
		t.Errorf("另一個人的事件排在第 %d 個", at+1)
	}
}

// 進行中又有新的事件時，由進行中的那一輪接著送，不必等下一次觸發。
func TestEventsDuringDelivery(t *testing.T) {
	db := newDB(t)
	var f *fixture
	var once sync.Once
	f = setup(t, db, func(http.ResponseWriter, *http.Request) {
		once.Do(func() {
			f.emitMany("u1", 3)
			f.TriggerDelivery()
		})
	})
	f.subscribe("u1", "transaction.updated")
	f.emitMany("u1", 1)
	f.TriggerDelivery()
	f.d.Tasks.Wait()
	if n := f.pending(); n != 0 {
		t.Errorf("還有 %d 個沒有送", n)
	}
}

// 一個人的接收端壞掉時只試一次就先跳過，不能讓其他人一直等，也不會把每個事件的重試次數都用掉。
func TestBrokenEndpointDoesNotBlockOthers(t *testing.T) {
	db, r := newDB(t), &recorder{}
	broken := true
	f := setup(t, db, func(w http.ResponseWriter, req *http.Request) {
		if r.add(req) == "u1" && broken {
			w.WriteHeader(503)
		}
	})
	f.subscribe("u1", "transaction.updated")
	f.subscribe("u2", "transaction.updated")
	f.emitMany("u1", 40)
	f.ms.Add(1)
	f.emitMany("u2", 12)
	f.TriggerDelivery()
	f.d.Tasks.Wait()
	if hits := len(r.seen) - 12; f.pending() != 40 || hits != 1 {
		t.Errorf("壞掉的網址連線 %d 次，還有 %d 個沒有送，應為 1 次與 40 個", hits, f.pending())
	}
	broken = false
	f.ms.Add(60_000)
	f.TriggerDelivery()
	f.d.Tasks.Wait()
	if n := f.pending(); n != 0 {
		t.Errorf("恢復後還有 %d 個沒有送", n)
	}
}
