package ledger

import (
	"context"
	"errors"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// market 代替 24 號的兩個函式。
type market struct {
	mu      sync.Mutex
	due     []string
	result  StockResult
	err     error
	crash   bool
	calls   int
	entered chan struct{} // 有值時，每次開始處理就通知
	release chan struct{} // 有值時，等到可以繼續
}

func (m *market) plans(context.Context, string, string) ([]string, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	return slices.Clone(m.due), nil
}

func (m *market) process(context.Context, string, string) (StockResult, error) {
	if m.entered != nil {
		m.entered <- struct{}{}
		<-m.release
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	m.calls++
	if m.crash {
		panic("查價異常中止")
	}
	return m.result, m.err
}

func (m *market) set(result StockResult, err error, crash bool) {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.result, m.err, m.crash = result, err, crash
}

func (m *market) count() int {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.calls
}

func TestStockRecurringOncePerHour(t *testing.T) {
	t.Parallel()
	_, svc := household(t)
	m := &market{}
	jobs := svc.StockRecurring(m.process, m.plans)
	for _, c := range []struct {
		name string
		run  func()
	}{
		{"個人", func() { jobs.Personal(t.Context(), "jia", "Pacific/Honolulu") }},
		{"共用", func() { jobs.Ledger(t.Context(), "data-A", "Pacific/Honolulu", jiaInA) }},
	} {
		check := func(what string, want int) {
			t.Helper()
			before := m.count()
			c.run()
			svc.tasks.Wait()
			if got := m.count() - before; got != want {
				t.Errorf("%s帳本%s執行 %d 次，應為 %d 次", c.name, what, got, want)
			}
		}
		m.set(StockResult{}, nil, false)
		check("第一次", 1)
		check("同一個小時", 0)
		svc.clock.set(svc.clock.now().Add(24 * time.Hour))
		m.set(StockResult{Skipped: 1}, nil, false)
		check("換日後", 1)
		check("上次有計畫略過", 0)
		svc.clock.set(svc.clock.now().Add(time.Hour))
		check("略過之後過了一小時", 1)
		svc.clock.set(svc.clock.now().Add(time.Hour))
		m.set(StockResult{}, errors.New("查價失敗"), false)
		check("失敗", 1)
		check("失敗後重試", 1)
		m.set(StockResult{}, nil, true)
		check("異常中止", 1)
		m.set(StockResult{Generated: 1}, nil, false)
		check("恢復後", 1)
		check("成功後", 0)
	}
	if len(jobs.busy) != 0 || len(jobs.runs) != 0 {
		t.Errorf("進行中的清單沒有清空：%v %v", jobs.busy, jobs.runs)
	}
	for message, want := range map[string]int{"err=查價失敗": 4, "查價異常中止": 2} {
		if n := strings.Count(svc.logs.String(), message); n < want {
			t.Errorf("%q 記錄了 %d 次，應至少 %d 次", message, n, want)
		}
	}
}

// 20 個請求都不等查價，而且各本帳本只執行一次。
func TestStockRecurringRunsOnceAtATime(t *testing.T) {
	t.Parallel()
	s, svc := household(t)
	m := &market{entered: make(chan struct{}, 2*testdb.Workers), release: make(chan struct{}), result: StockResult{Generated: 1}}
	jobs := svc.StockRecurring(m.process, m.plans)
	testdb.Together(testdb.Workers, func(int) {
		jobs.Personal(t.Context(), "jia", "UTC")
		jobs.Ledger(t.Context(), "data-A", "UTC", jiaInA)
	})
	if got := m.count(); got != 0 {
		t.Errorf("請求等了 %d 次查價", got)
	}
	// 換日後個人帳本的狀態不同，但前一次還沒做完，不能再開始一次。
	svc.clock.set(svc.clock.now().Add(24 * time.Hour))
	jobs.Personal(t.Context(), "jia", "UTC")
	close(m.release)
	svc.tasks.Wait()
	if got := m.count(); got != 2 {
		t.Errorf("個人和共用帳本應各執行一次，共 %d 次", got)
	}
	if n := len(auditRows(t, s)); n != 1 {
		t.Errorf("留下 %d 筆稽核，應為 1 筆", n)
	}
}

func TestStockRecurringAudit(t *testing.T) {
	t.Parallel()
	s, svc := household(t)
	m := &market{}
	jobs := svc.StockRecurring(m.process, m.plans)
	where := `"timezone":"Pacific/Honolulu","asOfDate":"2026-12-22"`
	for _, c := range []struct {
		name     string
		result   StockResult
		err      error
		crash    bool
		status   string
		metadata string
	}{
		{"產生", StockResult{2, 1, 3}, nil, false, "success", `{"generated":2,"skipped":1,"postponed":3,` + where + `}`},
		{"全部略過", StockResult{0, 1, 0}, nil, false, "failed", `{"generated":0,"skipped":1,"postponed":0,` + where + `}`},
		{"只有順延", StockResult{0, 0, 1}, nil, false, "failed", `{"generated":0,"skipped":0,"postponed":1,` + where + `}`},
		{"沒有到期", StockResult{}, nil, false, "", ""},
		{"錯誤", StockResult{}, errors.New(strings.Repeat("錯", 300)), false, "failed", `{` + where + `,"error":"` + strings.Repeat("錯", 200) + `"}`},
		{"異常中止不寫出程式位置", StockResult{}, nil, true, "failed", `{` + where + `,"error":"自動工作異常中止: 查價異常中止"}`},
	} {
		testdb.Exec(t, s, "DELETE FROM ledger_audit_log")
		m.set(c.result, c.err, c.crash)
		got, err := jobs.ProcessLedger(t.Context(), "data-A", "Pacific/Honolulu", jiaInA)
		if failed := c.err != nil || c.crash; (err != nil) != failed || (!failed && got != c.result) {
			t.Errorf("%s 得到 %+v (%v)", c.name, got, err)
		}
		rows := auditRows(t, s)
		if c.status == "" {
			if len(rows) != 0 {
				t.Errorf("%s 不應留下稽核：%q", c.name, rows)
			}
			continue
		}
		want := "A|jia|jia@example.test|editor|stock_recurring.generated|stock_transactions||" + c.status + "|||" + c.metadata
		if len(rows) != 1 || strings.Join(rows[0], "|") != want {
			t.Errorf("%s 的稽核是 %q，應為 %q", c.name, rows, want)
		}
	}
}

// 計畫停住時每小時都會再試，狀態沒有變就不重複記錄。
func TestStockRecurringAuditOnlyChanges(t *testing.T) {
	t.Parallel()
	s, svc := household(t)
	m := &market{}
	jobs := svc.StockRecurring(m.process, m.plans)
	stuck, broken := StockResult{Skipped: 1}, errors.New("資料庫忙碌")
	testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name) VALUES ('s', 'data-A', '2330', '')`)
	testdb.Exec(t, s, `INSERT INTO stock_recurring (id, user_id, stock_id, amount, frequency, start_date, updated_at) VALUES ('p', 'data-A', 's', 1000, 'monthly', '2026-12-01', 1)`)
	rows := 0
	for _, c := range []struct {
		name   string
		result StockResult
		err    error
		change string
		added  int
	}{
		{"第一次停住", stuck, nil, "", 1},
		{"還是停住", stuck, nil, "", 0},
		{"隔天還是停住", stuck, nil, "", 0},
		{"多一個計畫停住", StockResult{Skipped: 2}, nil, "", 1},
		{"恢復買進", StockResult{Generated: 1}, nil, "", 1},
		{"又買進", StockResult{Generated: 1}, nil, "", 1},
		{"再次停住", stuck, nil, "", 1},
		{"跳過一期，計畫有進度", stuck, nil, "last_generated = '2026-12-01'", 1},
		{"執行失敗", StockResult{}, broken, "", 1},
		{"同樣的失敗", StockResult{}, broken, "", 0},
		{"不同的失敗", StockResult{}, errors.New("連線中斷"), "", 1},
	} {
		svc.clock.set(svc.now().Add(24 * time.Hour))
		if c.change != "" {
			testdb.Exec(t, s, "UPDATE stock_recurring SET "+c.change+", updated_at = $1", svc.now().UnixMilli())
		}
		m.set(c.result, c.err, false)
		_, _ = jobs.ProcessLedger(t.Context(), "data-A", "Asia/Taipei", jiaInA)
		rows += c.added
		if got := len(auditRows(t, s)); got != rows {
			t.Errorf("%s：共 %d 筆稽核，應為 %d 筆", c.name, got, rows)
			rows = got
		}
	}
}

// 手動執行時，加入進行中的那一次；期間有新計畫到期就再跑一次。
func TestProcessLedgerJoinsRunningJob(t *testing.T) {
	t.Parallel()
	s, svc := household(t)
	m := &market{due: []string{"p1"}, result: StockResult{Generated: 1}, entered: make(chan struct{}, 10), release: make(chan struct{})}
	jobs := svc.StockRecurring(m.process, m.plans)
	jobs.Ledger(t.Context(), "data-A", "UTC", jiaInA)
	<-m.entered

	running := jobs.join("data-A", "UTC", jiaInA)
	if again := jobs.join("data-A", "UTC", jiaInA); again != running {
		t.Fatal("進行中時應加入同一次處理")
	}
	ctx, leave := context.WithCancel(t.Context())
	leave()
	if _, err := jobs.ProcessLedger(ctx, "data-A", "UTC", jiaInA); !errors.Is(err, context.Canceled) {
		t.Errorf("離開的請求應直接結束：%v", err)
	}
	m.mu.Lock()
	m.due = []string{"p1", "p2"} // 處理期間新增了一個到期的計畫
	m.mu.Unlock()
	close(m.release)
	<-running.done
	svc.tasks.Wait()
	if n := m.count(); n != 2 {
		t.Errorf("執行 %d 次，應為進行中的一次加上新計畫的一次", n)
	}
	if n := len(auditRows(t, s)); n != 2 {
		t.Errorf("留下 %d 筆稽核，應為 2 筆", n)
	}
	// p1、p2 沒有新增，手動再執行只會跑一次。
	if got, err := jobs.ProcessLedger(t.Context(), "data-A", "UTC", jiaInA); err != nil || got.Generated != 1 {
		t.Errorf("得到 %+v (%v)", got, err)
	}
}

// 關機時不接受新工作，記憶體裡不能留下「今天做過了」。
func TestStockRecurringDuringShutdown(t *testing.T) {
	t.Parallel()
	_, svc := household(t)
	m := &market{}
	jobs := svc.StockRecurring(m.process, m.plans)
	if err := svc.tasks.Close(t.Context()); err != nil {
		t.Fatal(err)
	}
	jobs.Personal(t.Context(), "jia", "UTC")
	jobs.Ledger(t.Context(), "data-A", "UTC", jiaInA)
	if _, err := jobs.ProcessLedger(t.Context(), "data-A", "UTC", jiaInA); err == nil {
		t.Error("關機中應回報錯誤")
	}
	if n := len(jobs.personal) + len(jobs.shared) + len(jobs.busy) + len(jobs.runs); m.count() != 0 || n != 0 {
		t.Errorf("執行了 %d 次，留下 %d 筆狀態", m.count(), n)
	}
}
