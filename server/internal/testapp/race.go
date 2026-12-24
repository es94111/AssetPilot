package testapp

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// Send 同時送出 testdb.Workers 個請求，依編號回傳回應。
type Send func(h http.Handler, request func(i int) *http.Request) []*httptest.ResponseRecorder

// LockCases 用同一段測試跑兩組：不上鎖的對照組與正常上鎖，用途和 testdb.LockCases 相同。
//
// 這裡不靠停幾毫秒，用 testdb.Held 等每個請求都讀完、還沒寫入 table 才放行。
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
	testdb.Held(t, s, table, func(i int) { h.ServeHTTP(responses[i], requests[i]) })
	return responses
}

// Waiting 是卡在資料庫鎖的連線數。
func Waiting(t testing.TB, s *store.Store) int { return testdb.Waiting(t, s) }
