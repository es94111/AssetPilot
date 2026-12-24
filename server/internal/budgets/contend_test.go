package budgets_test

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// crowd 建立開滿連線的測試庫。locks 為 false 時擁有者鎖失去作用，用來做對照組。
func crowd(t *testing.T, locks bool) (*store.Store, *testapi.API) {
	t.Helper()
	const conns = testdb.Workers + 2 // send 自己用兩條
	s := testdb.NewSize(t, conns)
	a := seed(t, s)
	if !locks {
		testdb.DisableLocks(t, s)
	}
	testdb.Warm(t, s, conns)
	return s, a
}

// send 依編號逐一送出請求，前一個停在鎖上才送下一個，全部到齊後才放行 table 的寫入。
// 沒有擁有者鎖時每個請求都已經讀完、還沒寫入，和電腦快慢無關。
func send(t *testing.T, s *store.Store, a *testapi.API, table string, request func(i int) *http.Request) []*httptest.ResponseRecorder {
	t.Helper()
	gate, err := s.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = gate.Rollback(context.WithoutCancel(t.Context())) }()
	if _, err := gate.Exec(t.Context(), "LOCK TABLE "+table+" IN SHARE MODE"); err != nil {
		t.Fatal(err)
	}
	var running sync.WaitGroup
	responses := make([]*httptest.ResponseRecorder, testdb.Workers)
	ready := true
	for i := range responses {
		r := request(i)
		responses[i] = httptest.NewRecorder()
		running.Go(func() { a.ServeHTTP(responses[i], r) })
		ready = ready && waitFor(t, s, i+1)
	}
	if err := gate.Commit(t.Context()); err != nil {
		t.Fatal(err)
	}
	running.Wait()
	if !ready {
		t.Error("不是每個請求都走到鎖上")
	}
	return responses
}

// waitFor 等到有 n 條連線在等鎖。
func waitFor(t *testing.T, s *store.Store, n int) bool {
	t.Helper()
	for range 2000 {
		if testdb.One[int](t, s, "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'") == n {
			return true
		}
		time.Sleep(5 * time.Millisecond)
	}
	return false
}

func lockCases(t *testing.T, run func(t *testing.T, s *store.Store, a *testapi.API, locked bool)) {
	for _, locked := range []bool{false, true} {
		t.Run(fmt.Sprintf("上鎖=%v", locked), func(t *testing.T) {
			s, a := crowd(t, locked)
			run(t, s, a, locked)
		})
	}
}

func TestCreateSameBudgetTogether(t *testing.T) {
	for _, category := range []string{`"food"`, `null`} {
		t.Run(category, func(t *testing.T) {
			lockCases(t, func(t *testing.T, s *store.Store, a *testapi.API, locked bool) {
				got := testdb.Statuses(send(t, s, a, "budgets", func(int) *http.Request {
					return a.Request("u", "POST", "/api/budgets", `{"amount":5,"yearMonth":"2026-11","categoryId":`+category+`}`)
				}))
				saved := testdb.One[int](t, s, "SELECT count(*) FROM budgets")
				want := testdb.Workers // 對照組：每個都沒看到別人的預算
				if locked {
					want = 1
				}
				if saved != want || got[200] != want || got[409] != testdb.Workers-want {
					t.Errorf("上鎖=%v 時存了 %d 筆，回應 %v", locked, saved, got)
				}
			})
		})
	}
}

// 20 筆不同月份的預算同時改到同一個月份，只能成功一筆。
func TestMoveBudgetsTogether(t *testing.T) {
	lockCases(t, func(t *testing.T, s *store.Store, a *testapi.API, locked bool) {
		testdb.Exec(t, s, `INSERT INTO budgets (id, user_id, category_id, year_month, amount) SELECT 'b' || i, 'u', 'food', (2000 + i) || '-01', 5 FROM generate_series(0, 19) i`)
		got := testdb.Statuses(send(t, s, a, "budgets", func(i int) *http.Request {
			return a.Request("u", "PUT", fmt.Sprint("/api/budgets/b", i), `{"amount":5,"yearMonth":"2026-11","categoryId":"food"}`)
		}))
		moved := testdb.One[int](t, s, "SELECT count(*) FROM budgets WHERE year_month = '2026-11'")
		if locked != (moved == 1) || got[200] != moved || got[409] != testdb.Workers-moved {
			t.Errorf("上鎖=%v 時改了 %d 筆，回應 %v", locked, moved, got)
		}
	})
}

// 先送出一個刪除，再送出 19 個修改。沒有上鎖時，修改會先看到還沒刪除的資料，寫入時才發現不見了。
func TestEditWhileDeleting(t *testing.T) {
	for _, c := range []struct{ table, path, body string }{
		{"budgets", "/api/budgets/x", `{"amount":6,"yearMonth":"2026-11"}`},
		{"savings_goals", "/api/goals/x", `{"name":"b","targetAmount":6,"targetDate":"2027-01-01"}`},
	} {
		t.Run(c.table, func(t *testing.T) {
			lockCases(t, func(t *testing.T, s *store.Store, a *testapi.API, locked bool) {
				testdb.Exec(t, s, `INSERT INTO budgets (id, user_id, year_month, amount) VALUES ('x', 'u', '2026-11', 5)`)
				testdb.Exec(t, s, `INSERT INTO savings_goals (id, user_id, name, target_amount, target_date, start_date, created_at, updated_at)
					VALUES ('x', 'u', 'a', 5, '2027-01-01', '2026-01-01', 1, 1)`)
				got := testdb.Statuses(send(t, s, a, c.table, func(i int) *http.Request {
					if i == 0 {
						return a.Request("u", "DELETE", c.path, "")
					}
					return a.Request("u", "PUT", c.path, c.body)
				}))
				if correct := got[200] == 1 && got[404] == testdb.Workers-1; correct != locked {
					t.Errorf("上鎖=%v 時得到 %v", locked, got)
				}
			})
		})
	}
}

func TestDeleteTogether(t *testing.T) {
	s, a := crowd(t, true)
	testdb.Exec(t, s, `INSERT INTO savings_goals (id, user_id, name, target_amount, target_date, start_date, created_at, updated_at)
		VALUES ('x', 'u', 'a', 5, '2027-01-01', '2026-01-01', 1, 1)`)
	testdb.Exec(t, s, `INSERT INTO budgets (id, user_id, year_month, amount) VALUES ('x', 'u', '2026-11', 5)`)
	for table, path := range map[string]string{"budgets": "/api/budgets/x", "savings_goals": "/api/goals/x"} {
		got := testdb.Statuses(send(t, s, a, table, func(int) *http.Request { return a.Request("u", "DELETE", path, "") }))
		if got[200] != 1 || got[404] != testdb.Workers-1 {
			t.Errorf("%s 得到 %v", path, got)
		}
	}
}
