package recurring_test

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

	"github.com/es94111/AssetPilot/server/internal/categories"
	"github.com/es94111/AssetPilot/server/internal/recurring"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const conns = testdb.Workers + 3 // 多一個搗亂的工作，再加上 gated 自己用的兩條

// crowd 建立開滿連線的測試庫。locks 為 false 時擁有者鎖失去作用。
func crowd(t *testing.T, locks bool) *store.Store {
	t.Helper()
	s := testdb.NewSize(t, conns)
	if !locks {
		testdb.DisableLocks(t, s)
	}
	testdb.Warm(t, s, conns)
	return s
}

func waiting(t *testing.T, s *store.Store) int {
	t.Helper()
	return testdb.One[int](t, s, "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'")
}

func until(t *testing.T, ok func() bool) {
	t.Helper()
	for range 2000 {
		if ok() {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Error("等不到預期的狀態")
}

// gated 同時執行 n 個工作，等每一個都已完成或卡在鎖上，才放行 table 的寫入。
// 這樣不管電腦多忙，每個工作都已經讀完、還沒寫入，對照組一定會出錯。
func gated(t *testing.T, s *store.Store, table string, n int, work func(i int)) {
	t.Helper()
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
		testdb.Together(n, func(i int) {
			defer done.Add(1)
			work(i)
		})
	}()
	until(t, func() bool { return int(done.Load())+waiting(t, s) >= n })
	if err := gate.Commit(t.Context()); err != nil {
		t.Fatal(err)
	}
	<-finished
}

// noRowLock 拿掉讀取固定收支時的 FOR UPDATE。
type noRowLock struct{ pgx.Tx }

func (tx noRowLock) QueryRow(ctx context.Context, sql string, args ...any) pgx.Row {
	return tx.Tx.QueryRow(ctx, strings.Replace(sql, "FOR UPDATE", "", 1), args...)
}

// CON-01：20 個工作同時補記同一筆，每一期只能有一筆。擁有者鎖和資料列鎖各自都要擋得住。
func TestPostedOnceTogether(t *testing.T) {
	for _, c := range []struct{ owner, row bool }{{false, false}, {true, false}, {false, true}, {true, true}} {
		t.Run(fmt.Sprintf("擁有者鎖=%v/資料列鎖=%v", c.owner, c.row), func(t *testing.T) {
			s := crowd(t, c.owner)
			st := start(t, s, "")
			st.person("u", "Asia/Taipei")
			st.rule("u", "r", "monthly", "2026-11-30", "account_id = 'u-card', fx_fee = 3")
			var generated atomic.Int64
			gated(t, s, "transactions", testdb.Workers, func(int) {
				err := s.InTx(t.Context(), func(tx pgx.Tx) error {
					if err := recurring.Lock(t.Context(), tx, "u"); err != nil {
						return err
					}
					if !c.row {
						tx = noRowLock{tx}
					}
					n, err := recurring.Post(t.Context(), tx, st.d, "u", "r", "Asia/Taipei")
					generated.Add(int64(n))
					return err
				})
				if err != nil {
					t.Error(err)
				}
			})
			// 11 月 30 日，加上還沒到的 12 月 30 日不入帳。每期一筆主交易與一筆手續費。
			rows := testdb.One[int](t, s, "SELECT count(*) FROM transactions")
			if !c.owner && !c.row {
				if rows <= 2 {
					t.Error("對照組沒有重現重複入帳")
				}
				return
			}
			if rows != 2 || generated.Load() != 1 {
				t.Errorf("有 %d 筆交易，回報 %d 期", rows, generated.Load())
			}
		})
	}
}

// 20 個各自有記憶體的程序，同時由登入讀取與立即處理觸發，只能靠資料庫擋住重複。
func TestRequestsPostOnce(t *testing.T) {
	for _, shared := range []bool{false, true} {
		t.Run(fmt.Sprintf("共用帳本=%v", shared), func(t *testing.T) {
			s := crowd(t, true)
			stations := make([]*station, testdb.Workers)
			for i := range stations {
				stations[i] = start(t, s, "recurring")
			}
			st, owner, query := stations[0], "editor", ""
			st.family("L", "data", "Asia/Taipei")
			if shared {
				owner, query = "data", "?ledgerId=L"
			}
			st.rule(owner, "a", "daily", "2026-12-21", "")
			st.rule(owner, "b", "monthly", "2026-12-23", "")
			gated(t, s, "transactions", testdb.Workers, func(i int) {
				method, target := "GET", "/api/recurring"
				if i%2 == 1 {
					method, target = "POST", "/api/recurring/process"
				}
				if w := stations[i].send("editor", method, target+query, ""); w.Code != http.StatusOK {
					t.Errorf("%d %s", w.Code, w.Body)
				}
			})
			st.wantDates("a", "2026-12-21", "2026-12-22", "2026-12-23")
			st.wantDates("b", "2026-12-23")
			if n := testdb.One[int](t, s, "SELECT count(*) FROM transactions"); n != 4 {
				t.Errorf("有 %d 筆交易", n)
			}
			if n := testdb.One[int](t, s, "SELECT count(*) FROM ledger_audit_log WHERE action = 'recurring.generated'"); n > 1 || !shared && n != 0 {
				t.Errorf("有 %d 筆自動補記的稽核", n)
			}
		})
	}
}

// 確認分類還在之後，分類才被刪除。不能留下指向已刪除分類的交易。
func TestCategoryDeletedWhilePosting(t *testing.T) {
	for _, locks := range []bool{false, true} {
		t.Run(fmt.Sprintf("上鎖=%v", locks), func(t *testing.T) {
			s := crowd(t, locks)
			st := start(t, s, "")
			st.person("u", "Asia/Taipei")
			for i := range testdb.Workers {
				st.rule("u", fmt.Sprint("r", i), "monthly", "2026-12-23", "category_id = 'u-food'")
			}
			gated(t, s, "transactions", testdb.Workers+1, func(i int) {
				if i < testdb.Workers {
					err := s.InTx(t.Context(), func(tx pgx.Tx) error {
						if err := recurring.Lock(t.Context(), tx, "u"); err != nil {
							return err
						}
						_, err := recurring.Post(t.Context(), tx, st.d, "u", fmt.Sprint("r", i), "")
						return err
					})
					if err != nil {
						t.Error(err)
					}
					return
				}
				until(t, func() bool { return waiting(t, s) >= testdb.Workers })
				_ = s.InTx(t.Context(), func(tx pgx.Tx) error { // 已經有交易時會拒絕
					_, err := categories.Delete(t.Context(), tx, "u", "u-food")
					return err
				})
			})
			orphans := testdb.One[int](t, s, "SELECT count(*) FROM transactions t WHERE NOT EXISTS (SELECT 1 FROM categories c WHERE c.id = t.category_id)")
			if locks != (orphans == 0) {
				t.Errorf("上鎖=%v 時有 %d 筆交易的分類已被刪除", locks, orphans)
			}
		})
	}
}

// 同一個建議按了 20 次，只能建立一筆，其餘的建議已經過期。
func TestSuggestionUsedOnce(t *testing.T) {
	for _, locks := range []bool{false, true} {
		t.Run(fmt.Sprintf("上鎖=%v", locks), func(t *testing.T) {
			s := crowd(t, locks)
			st := start(t, s, "")
			st.person("u", "Asia/Taipei")
			for _, date := range []string{"2026-09-10", "2026-10-10", "2026-11-10", "2026-12-10"} {
				st.exec(`INSERT INTO transactions (id, user_id, type, amount, twd_amount, date, category_id, account_id, note)
					VALUES ($1::text, 'u', 'expense', 500, 500, $1::text, 'u-food', 'u-cash', '房租')`, date)
			}
			body := `{"type":"expense","amount":500,"frequency":"monthly","startDate":"%s","categoryId":"u-food","accountId":"u-cash","smartSuggestionSignature":" expense|u-food|u-cash|TWD|500 "}`
			const expired = `{"error":"此固定收支建議已過期，請重新整理建議後再儲存","code":"RecurringSuggestionExpired"}`
			st.want("u", "POST", api, fmt.Sprintf(body, "2026-12-22"), 409, expired)
			responses := make([]*httptest.ResponseRecorder, testdb.Workers)
			gated(t, s, "recurring", testdb.Workers, func(i int) {
				responses[i] = st.send("u", "POST", api, fmt.Sprintf(body, "2027-01-10"))
			})
			got, saved := testdb.Statuses(responses), testdb.One[int](t, s, "SELECT count(*) FROM recurring")
			if !locks {
				if saved <= 1 {
					t.Error("對照組沒有重現重複建立")
				}
				return
			}
			if saved != 1 || got[200] != 1 || got[409] != testdb.Workers-1 {
				t.Errorf("建立 %d 筆，回應 %v", saved, got)
			}
			st.exec("DELETE FROM recurring")
			st.exec("INSERT INTO user_settings (user_id, ai_assist_enabled) VALUES ('u', 0)")
			st.want("u", "POST", api, fmt.Sprintf(body, "2027-01-10"), 409, expired)
		})
	}
}

// 每次切換都要以前一次的結果為準。對照組先讀再寫，20 次會變成同一個值。
func TestToggleTogether(t *testing.T) {
	s := crowd(t, true)
	st := start(t, s, "")
	st.person("u", "Asia/Taipei")
	st.rule("u", "r", "monthly", "2030-01-01", "")
	var on atomic.Int64
	gated(t, s, "recurring", testdb.Workers, func(int) {
		switch w := st.send("u", "PATCH", api+"/r/toggle", ""); w.Body.String() {
		case `{"isActive":true}`:
			on.Add(1)
		case `{"isActive":false}`:
		default:
			t.Errorf("%d %s", w.Code, w.Body)
		}
	})
	if on.Load() != testdb.Workers/2 {
		t.Errorf("有 %d 次變成啟用", on.Load())
	}
	on.Store(0)
	gated(t, s, "recurring", testdb.Workers, func(int) {
		next := 1 - testdb.One[int](t, s, "SELECT is_active FROM recurring WHERE id = 'r'")
		testdb.Exec(t, s, "UPDATE recurring SET is_active = $1 WHERE id = 'r'", next)
		on.Add(int64(next))
	})
	if on.Load() != 0 {
		t.Error("對照組沒有出錯，這個測試抓不到問題")
	}
}

// 入帳途中修改同一筆，不能把剛寫入的 last_generated 蓋回舊值，否則下次會重複入帳。
func TestEditWhilePosting(t *testing.T) {
	const body = `{"frequency":"monthly","startDate":"2026-12-23","amount":90}`
	for _, locks := range []bool{false, true} {
		t.Run(fmt.Sprintf("上鎖=%v", locks), func(t *testing.T) {
			s := crowd(t, locks)
			st := start(t, s, "")
			st.person("u", "Asia/Taipei")
			st.rule("u", "r", "monthly", "2026-12-23", "")
			gated(t, s, "transactions", testdb.Workers, func(i int) {
				if i == 0 {
					st.process("u", "1")
					return
				}
				until(t, func() bool { return waiting(t, s) >= 1 })
				if locks {
					st.want("u", "PUT", api+"/r", body, 200, `{"ok":true}`)
					return
				}
				last := testdb.One[*string](t, s, "SELECT last_generated FROM recurring WHERE id = 'r'")
				testdb.Exec(t, s, "UPDATE recurring SET last_generated = $1 WHERE id = 'r'", last)
			})
			n := len(st.dates("r"))
			st.send("u", "POST", api+"/process", "")
			if again := len(st.dates("r")); n != 1 || locks != (again == 1) {
				t.Errorf("上鎖=%v：入帳 %d 筆，再處理後 %d 筆", locks, n, again)
			}
		})
	}
}

// Node 不拿擁有者鎖。個人帳本是先寫交易再更新規則，共用帳本則整段在一個交易裡。
func TestNodePostingAtTheSameTime(t *testing.T) {
	const insert = `INSERT INTO transactions (id, user_id, type, amount, date, source_recurring_id, scheduled_date, created_at)
		VALUES ('node', 'u', 'expense', 70, '2026-12-22', 'r', '2026-12-22', 1000)`
	t.Run("只寫了交易", func(t *testing.T) {
		t.Parallel()
		st := start(t, testdb.New(t), "")
		st.person("u", "Asia/Taipei")
		st.rule("u", "r", "daily", "2026-12-22", "updated_at = 999")
		st.exec(insert)
		st.process("u", "1")
		st.wantDates("r", "2026-12-22", "2026-12-23")
		if got := st.state("r"); got != "2026-12-23/0" {
			t.Error(got)
		}
	})
	t.Run("交易還沒提交", func(t *testing.T) {
		t.Parallel()
		st := start(t, testdb.New(t), "")
		st.person("u", "Asia/Taipei")
		st.rule("u", "r", "daily", "2026-12-22", "")
		node, err := st.s.Pool.Begin(t.Context())
		if err != nil {
			t.Fatal(err)
		}
		for _, sql := range []string{insert, "UPDATE recurring SET last_generated = '2026-12-22', updated_at = 1000 WHERE id = 'r'"} {
			if _, err := node.Exec(t.Context(), sql); err != nil {
				t.Fatal(err)
			}
		}
		done := make(chan struct{})
		go func() { defer close(done); st.process("u", "1") }()
		until(t, func() bool { return waiting(t, st.s) == 1 })
		if err := node.Commit(t.Context()); err != nil {
			t.Fatal(err)
		}
		<-done
		st.wantDates("r", "2026-12-22", "2026-12-23")
	})
}

// 修改起始日之後從新的日期重新入帳，已經有交易的日期會再出現一筆。這是 Node 既有的行為。
func TestChangedStartPostsAgain(t *testing.T) {
	t.Parallel()
	st := start(t, testdb.New(t), "")
	st.person("u", "Asia/Taipei")
	st.rule("u", "r", "daily", "2026-12-22", "")
	st.process("u", "2")
	st.want("u", "PUT", api+"/r", `{"frequency":"daily","startDate":"2026-12-23","amount":70}`, 200, `{"ok":true}`)
	st.process("u", "1")
	st.wantDates("r", "2026-12-22", "2026-12-23", "2026-12-23")
}
