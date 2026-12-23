package testapp

import (
	"context"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// Send 同時送出 testdb.Workers 個請求，依編號回傳回應。
type Send func(h http.Handler, request func(i int) *http.Request) []*httptest.ResponseRecorder

// LockCases 用同一段測試跑兩組：不上鎖的對照組與正常上鎖，用途和 testdb.LockCases 相同。
//
// 這裡不靠停幾毫秒。先擋住 table 的寫入，等每個請求都已完成或卡在鎖上才放行，
// 所以對照組的請求一定都已經讀完、還沒寫入，不管電腦多忙都會重現錯誤。
func LockCases(t *testing.T, table string, run func(t *testing.T, s *store.Store, locked bool, send Send)) {
	t.Helper()
	for _, locked := range []bool{false, true} {
		name := "不上鎖的對照組"
		if locked {
			name = "上鎖"
		}
		t.Run(name, func(t *testing.T) {
			const conns = testdb.Workers + 2 // 另外兩條用來擋住寫入和查看等待中的連線
			s := testdb.NewSize(t, conns)
			if !locked {
				testdb.DisableLocks(t, s)
			}
			testdb.Warm(t, s, conns)
			run(t, s, locked, func(h http.Handler, request func(int) *http.Request) []*httptest.ResponseRecorder {
				return race(t, s, table, h, request)
			})
		})
	}
}

func race(t *testing.T, s *store.Store, table string, h http.Handler, request func(i int) *http.Request) []*httptest.ResponseRecorder {
	t.Helper()
	requests := make([]*http.Request, testdb.Workers)
	responses := make([]*httptest.ResponseRecorder, testdb.Workers)
	for i := range requests {
		requests[i], responses[i] = request(i), httptest.NewRecorder()
	}
	gate, err := s.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = gate.Rollback(context.WithoutCancel(t.Context())) }()
	if _, err := gate.Exec(t.Context(), "LOCK TABLE "+table+" IN SHARE MODE"); err != nil {
		t.Fatal(err)
	}
	var done atomic.Int64
	finished := make(chan struct{})
	go func() {
		defer close(finished)
		testdb.Together(testdb.Workers, func(i int) {
			defer done.Add(1)
			h.ServeHTTP(responses[i], requests[i])
		})
	}()
	ready := false
	for range 2000 {
		if ready = int(done.Load())+Waiting(t, s) >= testdb.Workers; ready {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	if err := gate.Commit(t.Context()); err != nil {
		t.Error(err)
	}
	<-finished
	if !ready {
		t.Error("不是每個請求都走到寫入前")
	}
	return responses
}

// Waiting 是卡在資料庫鎖的連線數。
func Waiting(t testing.TB, s *store.Store) int {
	t.Helper()
	return testdb.One[int](t, s, "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'")
}
