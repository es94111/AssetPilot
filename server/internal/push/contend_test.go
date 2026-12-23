package push

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// crowd 建立連線已開滿的測試庫，多出來的兩條給 gated 自己用。
func crowd(t *testing.T, prepare func(*store.Store)) *store.Store {
	t.Helper()
	const conns = testdb.Workers + 2
	s := testdb.NewSize(t, conns)
	testdb.User(t, s, "u1")
	if prepare != nil {
		prepare(s)
	}
	testdb.Warm(t, s, conns)
	return s
}

// gated 同時執行 Workers 個工作，等每一個都卡在鎖上，才放行 table 的寫入。
// 每個工作這時都已經讀完、還沒寫入，不管電腦多忙，對照組一定會出錯。
func gated(t *testing.T, s *store.Store, table string, work func(i int)) {
	t.Helper()
	gate, err := s.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = gate.Rollback(context.WithoutCancel(t.Context())) }()
	if _, err := gate.Exec(t.Context(), "LOCK TABLE "+pgx.Identifier{table}.Sanitize()+" IN SHARE MODE"); err != nil {
		t.Fatal(err)
	}
	finished := make(chan struct{})
	go func() { defer close(finished); testdb.Together(testdb.Workers, work) }()
	waiting := 0
	for range 2000 {
		waiting = testdb.One[int](t, s, "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'")
		if waiting == testdb.Workers {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	if err := gate.Commit(t.Context()); err != nil {
		t.Fatal(err)
	}
	<-finished
	if waiting != testdb.Workers {
		t.Fatalf("只有 %d 個工作走到寫入前", waiting)
	}
}

// contend 用 gated 同時送出 Workers 個請求。
func contend(t *testing.T, s *store.Store, table string, build func(i int) *http.Request) []*httptest.ResponseRecorder {
	t.Helper()
	h := site(deps(s, nil), &service{})
	requests, responses := make([]*http.Request, testdb.Workers), make([]*httptest.ResponseRecorder, testdb.Workers)
	for i := range requests {
		requests[i], responses[i] = build(i), httptest.NewRecorder()
	}
	gated(t, s, table, func(i int) { h.ServeHTTP(responses[i], requests[i]) })
	return responses
}

// 20 個執行個體同時送同一則通知，只有一個會送出。沒有唯一條件的對照組會全部送出。
func TestDispatchTogether(t *testing.T) {
	for _, unique := range []bool{false, true} {
		t.Run(fmt.Sprintf("唯一條件=%v", unique), func(t *testing.T) {
			s := crowd(t, func(s *store.Store) {
				if !unique {
					testdb.Exec(t, s, "ALTER TABLE web_push_send_log DROP CONSTRAINT web_push_send_log_user_id_category_event_key_key")
				}
				subscribe(t, New(deps(s, nil)), "u1", device1("a"))
			})
			to := &service{}
			var completed, duplicate atomic.Int64
			gated(t, s, "web_push_send_log", func(int) {
				out, err := replica(s, to, nil).dispatch(t.Context(), testKeys, "u1", dividendEvent("d1"))
				if err != nil {
					t.Error(err)
				}
				switch out.status {
				case statusCompleted:
					completed.Add(1)
				case statusDuplicate:
					duplicate.Add(1)
				}
			})
			want := 1
			if !unique {
				want = testdb.Workers
			}
			if to.count() != want || completed.Load() != int64(want) || duplicate.Load() != int64(testdb.Workers-want) {
				t.Errorf("送出 %d 則，完成 %d，重複 %d", to.count(), completed.Load(), duplicate.Load())
			}
		})
	}
}

// 20 個執行個體同時開始掃描，只有一個拿到租約。
func TestSweepTogether(t *testing.T) {
	s := crowd(t, func(s *store.Store) { payday(t, New(deps(s, nil)), s) })
	to, others := &service{}, make(chan struct{})
	to.answer = func(message) (int, error) { // 其他人都放棄之後才送完，租約不會提早釋放
		select {
		case <-others:
		case <-time.After(30 * time.Second):
			t.Error("其他執行個體沒有放棄")
		}
		return 201, nil
	}
	var skipped, scanned atomic.Int64
	gated(t, s, "web_push_scheduler_locks", func(int) {
		n := runAll(t, replica(s, to, nil))
		if scanned.Add(int64(n)); n == 0 && skipped.Add(1) == testdb.Workers-1 {
			close(others)
		}
	})
	if scanned.Load() != 1 || to.count() != 1 {
		t.Errorf("共掃描 %d 人，送出 %d 則", scanned.Load(), to.count())
	}
}

// 20 個執行個體各有不同的金鑰同時啟動，只有登記成功的那一把可以使用。
func TestRegisterKeyTogether(t *testing.T) {
	s := crowd(t, nil)
	replicas := make([]*Service, testdb.Workers)
	for i := range replicas {
		public, private, err := config.NewVAPIDKeys()
		if err != nil {
			t.Fatal(err)
		}
		replicas[i] = New(deps(s, map[string]string{publicKeyEnv: public, privateKeyEnv: private}))
	}
	var winners atomic.Int64
	gated(t, s, "web_push_vapid_config", func(i int) {
		if _, ok := replicas[i].configured(t.Context()); ok {
			winners.Add(1)
		}
	})
	if winners.Load() != 1 {
		t.Errorf("有 %d 把金鑰成立", winners.Load())
	}
}

// 同時改不同的種類，沒有設定列時也不會互相蓋掉。
func TestPreferencesTogether(t *testing.T) {
	s := crowd(t, nil)
	responses := contend(t, s, "user_settings", func(i int) *http.Request {
		return request("PUT", "preferences", "u1", `{"`+categories[i%3]+`":false}`)
	})
	if got := testdb.Statuses(responses); got[200] != testdb.Workers {
		t.Errorf("狀態碼 %v", got)
	}
	if got := testdb.One[int](t, s, "SELECT push_bill_due + push_budget_exceeded + push_dividend FROM user_settings"); got != 0 {
		t.Errorf("還有 %d 種沒有關閉", got)
	}
}

// 已有 19 個裝置時同時新增 20 個，只有一個成功。
func TestSubscribeTogether(t *testing.T) {
	for _, locked := range []bool{false, true} {
		t.Run(fmt.Sprintf("上鎖=%v", locked), func(t *testing.T) {
			s := crowd(t, func(s *store.Store) {
				if !locked {
					testdb.DisableLocks(t, s)
				}
				fill(t, s, "u1", maxSubscriptions-1)
			})
			responses := contend(t, s, "web_push_subscriptions", func(i int) *http.Request {
				return request("POST", "subscriptions", "u1", body(device1(fmt.Sprint(i))))
			})
			statuses, total := testdb.Statuses(responses), active(t, s, "u1")
			if !locked {
				if total != maxSubscriptions-1+testdb.Workers {
					t.Errorf("對照組應全部寫入，得到 %d", total)
				}
				return
			}
			if total != maxSubscriptions || statuses[200] != 1 || statuses[400] != testdb.Workers-1 {
				t.Errorf("共 %d 個裝置，狀態碼 %v", total, statuses)
			}
		})
	}
}

// 20 個人同時登記同一個端點。每人的鎖不同，擋不住這種情況，要靠唯一條件讓後到的改用更新。
// Node 在這裡會把資料庫的錯誤文字當成 400 回給使用者。
func TestShareEndpointTogether(t *testing.T) {
	s := crowd(t, func(s *store.Store) {
		for i := range testdb.Workers {
			testdb.User(t, s, fmt.Sprintf("p%d", i))
		}
	})
	responses := contend(t, s, "web_push_subscriptions", func(i int) *http.Request {
		return request("POST", "subscriptions", fmt.Sprintf("p%d", i), body(device1("shared")))
	})
	created := 0
	for _, r := range responses {
		if strings.Contains(r.Body.String(), `"created":true`) {
			created++
		}
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM web_push_subscriptions"); n != 1 || created != 1 || testdb.Statuses(responses)[200] != testdb.Workers {
		t.Errorf("共 %d 列，新增 %d 次，狀態碼 %v", n, created, testdb.Statuses(responses))
	}
}
