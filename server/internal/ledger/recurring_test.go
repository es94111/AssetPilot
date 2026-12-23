package ledger

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

var jiaInA = access.LedgerActor{LedgerID: "A", ActorID: "jia", Email: "jia@example.test", Role: auth.RoleEditor}

func addRecurring(t *testing.T, s *store.Store, owner string) {
	t.Helper()
	testdb.Exec(t, s, `INSERT INTO recurring (id, user_id, type, amount, frequency, start_date, updated_at)
		VALUES ('r-' || $1::text, $1::text, 'expense', 100, 'monthly', '2026-12-23', 1)`, owner)
}

// generateOnce 代替 16 號的產生函式：還沒產生過就新增一筆交易。
// 自己不上鎖，檢查和寫入之間停 20 毫秒，外層沒有鎖住時一定會重複。
func generateOnce(ctx context.Context, tx pgx.Tx, owner, _ string) (int, error) {
	var last *string
	if err := tx.QueryRow(ctx, "SELECT last_generated FROM recurring WHERE user_id = $1", owner).Scan(&last); err != nil {
		return 0, err
	}
	time.Sleep(20 * time.Millisecond)
	if last != nil {
		return 0, nil
	}
	if _, err := tx.Exec(ctx, `INSERT INTO transactions (id, user_id, type, amount, date, source_recurring_id)
		VALUES (gen_random_uuid()::text, $1::text, 'expense', 100, '2026-12-23', 'r-' || $1::text)`, owner); err != nil {
		return 0, err
	}
	_, err := tx.Exec(ctx, "UPDATE recurring SET last_generated = '2026-12-23', updated_at = updated_at + 1 WHERE user_id = $1", owner)
	return 1, err
}

func transactions(t *testing.T, s *store.Store, owner string) int {
	t.Helper()
	return testdb.One[int](t, s, "SELECT count(*) FROM transactions WHERE user_id = $1", owner)
}

func TestGoRuns(t *testing.T) {
	for value, want := range map[string]bool{
		"": false, " , ": false, "all": false, "stock": false, "RECURRING": false, "stock-recurring": false,
		"recurring": true, "  recurring,,recurring": true, "push, recurring": true,
	} {
		if got := goRuns(config.FromMap(map[string]string{"ASSETPILOT_GO_JOBS": value}), "recurring"); got != want {
			t.Errorf("ASSETPILOT_GO_JOBS=%q 得到 %v", value, got)
		}
	}
}

// 工作還是 Node 負責時，連資料庫都不查。這裡沒有資料庫，一碰就會當掉。
func TestJobsStayWithNodeByDefault(t *testing.T) {
	svc := New(Options{Env: config.FromMap(nil)})
	r := svc.Recurring(nil, nil)
	r.Personal(t.Context(), "jia", "UTC")
	r.Ledger(t.Context(), "data-A", "UTC", jiaInA)
	st := svc.StockRecurring(nil, nil)
	st.Personal(t.Context(), "jia", "UTC")
	st.Ledger(t.Context(), "data-A", "UTC", jiaInA)
}

func TestRecurringOncePerDay(t *testing.T) {
	t.Parallel()
	s, svc := household(t)
	addRecurring(t, s, "jia")
	addRecurring(t, s, "data-A")
	var runs int
	var fail error
	var zone string
	jobs := svc.Recurring(
		func(_ context.Context, _, timezone string) error { runs++; zone = timezone; return fail },
		func(_ context.Context, _ pgx.Tx, _, timezone string) (int, error) {
			runs++
			zone = timezone
			return 0, fail
		})
	for _, c := range []struct {
		name, owner string
		run         func()
	}{
		{"個人", "jia", func() { jobs.Personal(t.Context(), "jia", "Pacific/Honolulu") }},
		{"共用", "data-A", func() { jobs.Ledger(t.Context(), "data-A", "Pacific/Honolulu", jiaInA) }},
	} {
		check := func(what string, want int) {
			t.Helper()
			runs = 0
			c.run()
			if runs != want {
				t.Errorf("%s帳本%s執行 %d 次，應為 %d 次", c.name, what, runs, want)
			}
		}
		// 檀香山比世界標準時間慢 10 小時，停在換日前 1 毫秒。
		svc.clock.set(time.Date(2026, 12, 23, 9, 59, 59, 999e6, time.UTC))
		zone = ""
		check("第一次", 1)
		check("同一天", 0)
		if zone != "Pacific/Honolulu" {
			t.Errorf("時區是 %q", zone)
		}
		svc.clock.set(time.Date(2026, 12, 23, 10, 0, 0, 0, time.UTC))
		check("換日後", 1)
		testdb.Exec(t, s, "UPDATE recurring SET updated_at = updated_at + 1 WHERE user_id = $1", c.owner)
		fail = errors.New("寫入失敗")
		check("修改後", 1)
		check("失敗後重試", 1)
		fail = nil
		check("恢復後", 1)
		check("成功後", 0)
	}
	if n := strings.Count(svc.logs.String(), "寫入失敗"); n != 4 {
		t.Errorf("應記錄 4 次失敗，得到 %d 次", n)
	}
	jobs.Personal(t.Context(), "jia", "No/Such")
	if !strings.Contains(svc.logs.String(), "No/Such") {
		t.Error("時區錯誤要留下紀錄")
	}
}

// 同一個程序：後到的請求等第一個做完，回來時已經看得到新交易。
func TestRecurringRequestsWaitForRunningJob(t *testing.T) {
	t.Parallel()
	s := testdb.NewSize(t, testdb.Workers)
	svc := newService(t, s, nil)
	testdb.User(t, s, "jia")
	addRecurring(t, s, "jia")
	testdb.Warm(t, s, testdb.Workers)
	var active, runs atomic.Int32
	jobs := svc.Recurring(func(ctx context.Context, user, timezone string) error {
		runs.Add(1)
		if active.Add(1) > 1 {
			t.Error("同一個人的固定收支同時執行")
		}
		defer active.Add(-1)
		return s.InTx(ctx, func(tx pgx.Tx) error { _, err := generateOnce(ctx, tx, user, timezone); return err })
	}, nil)
	testdb.Together(testdb.Workers, func(int) {
		jobs.Personal(t.Context(), "jia", "UTC")
		if n := testdb.One[int](t, s, "SELECT count(*) FROM transactions"); n != 1 {
			t.Errorf("請求繼續時應有 1 筆交易，得到 %d 筆", n)
		}
	})
	// 第一次產生後 updated_at 改變，所以會再確認一次，之後就不再執行。
	if n := runs.Load(); n != 2 {
		t.Errorf("執行 %d 次，應為 2 次", n)
	}
	if n := len(jobs.personal.busy); n != 0 {
		t.Errorf("進行中的清單還留著 %d 筆", n)
	}
}

// 20 個程序各自有記憶體，只能靠資料庫的帳本鎖擋住重複。
func TestLedgerRecurringAcrossProcesses(t *testing.T) {
	t.Parallel()
	for _, lock := range []bool{false, true} {
		t.Run(fmt.Sprintf("上鎖=%v", lock), func(t *testing.T) {
			s := testdb.NewSize(t, testdb.Workers)
			testdb.User(t, s, "yi")
			testdb.User(t, s, "jia")
			addLedger(t, s, "A", "data-A", "UTC", "yi")
			addMember(t, s, "A", "jia", "editor")
			addRecurring(t, s, "data-A")
			jobs := make([]*Recurring, testdb.Workers)
			for i := range jobs {
				jobs[i] = newService(t, s, nil).Recurring(nil, generateOnce)
			}
			testdb.Warm(t, s, testdb.Workers)
			testdb.Together(testdb.Workers, func(i int) {
				if lock {
					jobs[i].Ledger(t.Context(), "data-A", "UTC", jiaInA)
				} else if err := s.InTx(t.Context(), func(tx pgx.Tx) error {
					_, err := generateOnce(t.Context(), tx, "data-A", "UTC")
					return err
				}); err != nil {
					t.Error(err)
				}
			})
			n := transactions(t, s, "data-A")
			if !lock {
				if n <= 1 {
					t.Error("對照組沒有重現重複產生")
				}
				return
			}
			if n != 1 {
				t.Errorf("產生 %d 筆，應為 1 筆", n)
			}
			want := `A|jia|jia@example.test|editor|recurring.generated|transactions||success|||{"generated":1}`
			if got := auditRows(t, s); len(got) != 1 || strings.Join(got[0], "|") != want {
				t.Errorf("稽核是 %q，應為 %q", got, want)
			}
		})
	}
}

// 通過帳本檢查之後、拿到鎖之前，成員資格可能改變，要以上鎖後的為準。
func TestLedgerRecurringRechecksMembership(t *testing.T) {
	t.Parallel()
	for _, c := range []struct {
		name    string
		changes []string
		role    string // 空字串代表不可產生交易
	}{
		{"被移除", []string{"DELETE FROM ledger_members WHERE ledger_id = 'A' AND user_id = 'jia'"}, ""},
		{"降為檢視者", []string{"UPDATE ledger_members SET role = 'viewer' WHERE ledger_id = 'A' AND user_id = 'jia'"}, ""},
		{"帳本被刪除", []string{"DELETE FROM financial_ledgers WHERE id = 'A'"}, ""},
		{"成為擁有者", []string{ // 一本帳本只能有一位擁有者，要先讓出來
			"UPDATE ledger_members SET role = 'editor' WHERE ledger_id = 'A' AND user_id = 'yi'",
			"UPDATE ledger_members SET role = 'owner' WHERE ledger_id = 'A' AND user_id = 'jia'",
		}, "owner"},
	} {
		t.Run(c.name, func(t *testing.T) {
			t.Parallel()
			s, svc := household(t)
			addRecurring(t, s, "data-A")
			jobs := svc.Recurring(nil, generateOnce)
			done := make(chan struct{})
			err := s.InTx(t.Context(), func(tx pgx.Tx) error {
				if _, err := tx.Exec(t.Context(), "SELECT 1 FROM financial_ledgers WHERE id = 'A' FOR UPDATE"); err != nil {
					return err
				}
				go func() { defer close(done); jobs.Ledger(t.Context(), "data-A", "UTC", jiaInA) }()
				waitForLock(t, s)
				for _, sql := range c.changes {
					if _, err := tx.Exec(t.Context(), sql); err != nil {
						return err
					}
				}
				return nil
			})
			if err != nil {
				t.Fatal(err)
			}
			<-done
			got := auditRows(t, s)
			if c.role == "" {
				if n := transactions(t, s, "data-A"); n != 0 || len(got) != 0 {
					t.Errorf("不應產生交易或稽核：%d 筆、%q", n, got)
				}
			} else if len(got) != 1 || got[0][3] != c.role {
				t.Errorf("稽核要記錄上鎖後的角色 %s：%q", c.role, got)
			}
			if svc.logs.String() != "" {
				t.Errorf("不應有錯誤：%s", svc.logs)
			}
		})
	}
}

// 交易與稽核一起成功或一起還原，而且不影響使用者的請求。
func TestLedgerRecurringRollsBack(t *testing.T) {
	t.Parallel()
	s, svc := household(t)
	addRecurring(t, s, "data-A")
	after := func() error { return errors.New("中途失敗") }
	jobs := svc.Recurring(nil, func(ctx context.Context, tx pgx.Tx, owner, timezone string) (int, error) {
		n, err := generateOnce(ctx, tx, owner, timezone)
		if err == nil {
			err = after()
		}
		return n, err
	})
	check := func(want int, message string) {
		t.Helper()
		jobs.Ledger(t.Context(), "data-A", "UTC", jiaInA)
		if n, audits := transactions(t, s, "data-A"), len(auditRows(t, s)); n != want || audits != want {
			t.Errorf("有 %d 筆交易、%d 筆稽核，應各為 %d 筆", n, audits, want)
		}
		if !strings.Contains(svc.logs.String(), message) {
			t.Errorf("紀錄缺少 %q", message)
		}
	}
	check(0, "中途失敗")
	after = func() error { panic("意外中止") }
	check(0, "意外中止")
	after = func() error { return nil }
	testdb.Exec(t, s, "ALTER TABLE ledger_audit_log ADD CONSTRAINT no_audit CHECK (action <> 'recurring.generated')")
	check(0, "no_audit")
	testdb.Exec(t, s, "ALTER TABLE ledger_audit_log DROP CONSTRAINT no_audit")
	check(1, "")
}

func TestWaitingRequestCanLeave(t *testing.T) {
	t.Parallel()
	o := newOnce()
	state := func(context.Context) (string, error) { return "x", nil }
	started, release := make(chan struct{}), make(chan struct{})
	finished := make(chan error, 1)
	first, leaveFirst := context.WithCancel(t.Context())
	defer leaveFirst()
	go func() {
		finished <- o.run(first, "jia", state, func(ctx context.Context) error {
			close(started)
			<-release
			return ctx.Err()
		})
	}()
	<-started
	leaveFirst() // 觸發的人離開，已經開始的工作仍要做完
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	if err := o.run(ctx, "jia", state, nil); !errors.Is(err, context.Canceled) {
		t.Errorf("離開的請求不應繼續等：%v", err)
	}
	if err := o.run(t.Context(), "yi", state, func(context.Context) error { return nil }); err != nil {
		t.Errorf("不同人不應互相等待：%v", err)
	}
	close(release)
	if err := <-finished; err != nil {
		t.Errorf("工作被中斷：%v", err)
	}
}

func TestChecksStayBounded(t *testing.T) {
	c := checks{}
	for i := range maxChecks + 5 {
		c.set(fmt.Sprint(i), "x")
	}
	if len(c) != 5 {
		t.Errorf("超過上限後應清空重來，剩 %d 筆", len(c))
	}
	c.set("0", "y")
	c.set(fmt.Sprint(maxChecks+4), "y")
	if len(c) != 6 {
		t.Errorf("得到 %d 筆", len(c))
	}
}
