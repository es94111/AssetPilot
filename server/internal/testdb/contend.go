package testdb

import (
	"context"
	"net/http"
	"net/http/httptest"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/store"
)

// LockCases 用同一段測試跑兩組：不上鎖的對照組與正常上鎖。
//
// 每組都有自己的資料庫和開滿的 Workers 條連線。Contend 與 Race 會擋住第一個 tables 的寫入，
// 等每一個請求都讀完、卡在寫入前才一起放行，所以電腦再忙也會重現錯誤（見 Held）。
// 寫入 tables 前另外停 20 毫秒，給不經過 Contend 與 Race 的測試使用。
// locked 為 false 時，run 要確認真的出錯，才能證明這個測試抓得到問題：
//
//	testdb.LockCases(t, []string{"stock_transactions"}, func(t *testing.T, s *store.Store, locked bool) {
//		responses := testdb.Contend(t, s, handler(s), newRequest)
//		...
//	})
func LockCases(t *testing.T, tables []string, run func(t *testing.T, s *store.Store, locked bool)) {
	t.Helper()
	for _, locked := range []bool{false, true} {
		name := "不上鎖的對照組"
		if locked {
			name = "上鎖"
		}
		t.Run(name, func(t *testing.T) {
			s := NewSize(t, Workers+2) // 另外兩條給 Held 用
			if !locked {
				DisableLocks(t, s)
			}
			SlowWrites(t, s, tables...)
			if len(tables) > 0 {
				gates.Store(s, tables[0])
				defer gates.Delete(s)
			}
			Warm(t, s, Workers)
			run(t, s, locked)
		})
	}
}

// gates 記住 LockCases 的測試庫要擋住哪一張資料表。
var gates sync.Map

// Race 同時執行 Workers 個 fn。在 LockCases 裡會等每一個都走到寫入前才放行。
func Race(t testing.TB, s *store.Store, fn func(i int)) {
	t.Helper()
	if table, ok := gates.Load(s); ok {
		Held(t, s, table.(string), fn)
		return
	}
	Together(Workers, fn)
}

// Contend 同時送出 Workers 個請求，依編號回傳回應。先用 Warm 開滿連線，LockCases 已經做好。
func Contend(t testing.TB, s *store.Store, h http.Handler, request func(i int) *http.Request) []*httptest.ResponseRecorder {
	t.Helper()
	if n := s.Pool.Stat().TotalConns(); n < Workers {
		t.Fatalf("只有 %d 條連線，請求會排隊而測不出問題。請用 NewSize(t, Workers) 並先呼叫 Warm", n)
	}
	// 請求在起跑前就建好，不讓建立請求的時間錯開它們。
	requests := make([]*http.Request, Workers)
	for i := range requests {
		requests[i] = request(i)
	}
	responses := make([]*httptest.ResponseRecorder, Workers)
	Race(t, s, func(i int) {
		responses[i] = httptest.NewRecorder()
		h.ServeHTTP(responses[i], requests[i])
	})
	return responses
}

// Held 同時執行 Workers 個 fn。先擋住 table 的寫入，等每一個都做完或卡在鎖上才放行，
// 所以對照組的每一個都已經讀完、還沒寫入，不管電腦多忙都會重現錯誤。
//
// 測試的錯誤來自「讀完之後才寫入」時優先用這個。SlowWrites 只停 20 毫秒，電腦很忙時可能不夠。
// 連線池要有 Workers+2 條，另外兩條用來擋住寫入和查看等待中的連線。LockCases 已經準備好。
func Held(t testing.TB, s *store.Store, table string, fn func(i int)) {
	t.Helper()
	HeldBy(t, s, "LOCK TABLE "+pgx.Identifier{table}.Sanitize()+" IN SHARE MODE", fn)
}

// HeldBy 和 Held 相同，但自己指定要用哪個鎖擋住，例如測試用觸發器裡的諮詢鎖。
func HeldBy(t testing.TB, s *store.Store, lock string, fn func(i int)) {
	t.Helper()
	if n := s.Pool.Config().MaxConns; n < Workers+2 {
		t.Fatalf("連線池只有 %d 條，請用 NewSize(t, Workers+2)", n)
	}
	gate, err := s.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = gate.Rollback(context.WithoutCancel(t.Context())) }()
	if _, err := gate.Exec(t.Context(), lock); err != nil {
		t.Fatal(err)
	}
	var done atomic.Int64
	finished := make(chan struct{})
	go func() {
		defer close(finished)
		Together(Workers, func(i int) {
			defer done.Add(1)
			fn(i)
		})
	}()
	ready := false
	for range 6000 { // 條件成立就結束，上限只在電腦非常忙的時候有差
		if ready = int(done.Load())+Waiting(t, s) >= Workers; ready {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	if err := gate.Commit(t.Context()); err != nil {
		t.Error(err)
	}
	<-finished
	if !ready {
		t.Error("不是每一個都走到寫入前")
	}
}

// Waiting 是卡在資料庫鎖的連線數。
func Waiting(t testing.TB, s *store.Store) int {
	t.Helper()
	return One[int](t, s, "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'")
}

// Statuses 統計各狀態碼的次數。
func Statuses(responses []*httptest.ResponseRecorder) map[int]int {
	out := map[int]int{}
	for _, r := range responses {
		out[r.Code]++
	}
	return out
}

// DisableLocks 讓這個測試庫的 store.LockOwner 失去作用，正式程式不必為了對照組另開參數。
//
// 做法是在 public 放一個同名的空函式，並讓它排在 pg_catalog 前面。
// 只影響諮詢鎖。用 SELECT ... FOR UPDATE 上鎖的程式要自己準備對照組。
func DisableLocks(t testing.TB, s *store.Store) {
	t.Helper()
	Exec(t, s, `CREATE FUNCTION public.pg_advisory_xact_lock(bigint) RETURNS void LANGUAGE plpgsql AS 'BEGIN END'`)
	Exec(t, s, `ALTER DATABASE `+quote(One[string](t, s, "SELECT current_database()"))+` SET search_path = public, pg_catalog`)
	s.Pool.Reset() // 新的連線才會套用
}

// SlowWrites 讓每次寫入這些資料表前先停 20 毫秒。
func SlowWrites(t testing.TB, s *store.Store, tables ...string) {
	t.Helper()
	Exec(t, s, `CREATE FUNCTION public.test_slow_write() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN PERFORM pg_sleep(0.02); RETURN NULL; END'`)
	for _, table := range tables {
		Exec(t, s, `CREATE TRIGGER test_slow_write BEFORE INSERT OR UPDATE OR DELETE ON `+pgx.Identifier{table}.Sanitize()+
			` FOR EACH STATEMENT EXECUTE FUNCTION public.test_slow_write()`)
	}
}
