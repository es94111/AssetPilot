package ledger

import (
	"cmp"
	"context"
	"encoding/json/v2"
	"errors"
	"fmt"
	"strings"
	"sync"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// StockResult 是一次定期定額的結果，也是手動執行端點的回應內容。
type StockResult struct {
	Generated int `json:"generated"`
	Skipped   int `json:"skipped"`
	Postponed int `json:"postponed"`
}

// StockRecurringFunc 對應 processStockRecurringForUser，由股票套件提供。
// 中途要查股價，所以不在交易裡執行，寫入時自己開交易與上鎖。
type StockRecurringFunc func(ctx context.Context, ownerID, timezone string) (StockResult, error)

// DueStockPlansFunc 對應 getDueStockRecurringPlanIds，由股票套件提供。
type DueStockPlansFunc func(ctx context.Context, ownerID, timezone string) ([]string, error)

// StockRecurring 是定期定額的外層。查股價很慢，自動觸發時放在背景，不讓請求等待。
//
//	jobs := ledgers.StockRecurring(stocks.ProcessRecurring, stocks.DueRecurringPlans)
//	guard.Hooks.PersonalStockRecurring = jobs.Personal
//	guard.Hooks.LedgerStockRecurring = jobs.Ledger
type StockRecurring struct {
	s       *Service
	process StockRecurringFunc
	due     DueStockPlansFunc

	mu       sync.Mutex
	personal checks          // 依使用者
	busy     map[string]bool // 個人帳本進行中的使用者
	shared   checks          // 依帳本
	runs     map[string]*stockRun
}

// stockRun 是共用帳本進行中的一次處理。done 關閉後才能讀其他欄位。
type stockRun struct {
	done   chan struct{}
	due    map[string]bool // 開始時已到期的計畫
	result StockResult
	err    error
}

func (s *Service) StockRecurring(process StockRecurringFunc, due DueStockPlansFunc) *StockRecurring {
	return &StockRecurring{
		s: s, process: process, due: due,
		personal: checks{}, busy: map[string]bool{}, shared: checks{}, runs: map[string]*stockRun{},
	}
}

// state 是上次檢查時的狀態，相同就不再檢查。收盤價要等到下午才公布，所以每小時再看一次。
// 查不到股價時也一樣，免得每個請求都留下一筆失敗的稽核。
func (j *StockRecurring) state(ctx context.Context, ownerID, timezone string) (string, error) {
	now := j.s.now()
	today, err := usertime.Today(now, timezone)
	if err != nil {
		return "", err
	}
	v, err := j.s.queries().LedgerStockRecurringVersion(ctx, ownerID)
	return fmt.Sprintf("%s:%s:%d:%d:%d:%s", timezone, today, now.UTC().Hour(), v.Plans, v.UpdatedAt, v.LastGenerated), err
}

func (j *StockRecurring) forget(c checks, key string) {
	j.mu.Lock()
	defer j.mu.Unlock()
	delete(c, key)
}

// Personal 對應 processDueStockRecurringHourly。
func (j *StockRecurring) Personal(ctx context.Context, userID, timezone string) {
	if !config.GoRuns(j.s.env, config.JobStockRecurring) {
		return
	}
	timezone = cmp.Or(timezone, usertime.Taipei)
	state, err := j.state(ctx, userID, timezone)
	if err != nil {
		if ctx.Err() == nil {
			j.s.log.Error("個人帳本的定期定額檢查失敗", "userId", userID, "err", err)
		}
		return
	}
	j.mu.Lock()
	skip := j.personal[userID] == state || j.busy[userID]
	if !skip {
		j.personal.set(userID, state)
		j.busy[userID] = true
	}
	j.mu.Unlock()
	if skip {
		return
	}
	finish := func(retry bool) {
		j.mu.Lock()
		defer j.mu.Unlock()
		if retry { // 處理失敗，下次請求再試
			delete(j.personal, userID)
		}
		delete(j.busy, userID)
	}
	started := j.s.tasks.Go("stock-recurring", func(ctx context.Context) error {
		err := guarded(func() error { _, err := j.process(ctx, userID, timezone); return err })
		finish(err != nil)
		if err != nil {
			j.s.log.Error("個人帳本的定期定額處理失敗", "userId", userID, "err", err)
		}
		return nil
	})
	if !started {
		finish(true)
	}
}

// Ledger 對應 processDueStockRecurringForLedger。
func (j *StockRecurring) Ledger(ctx context.Context, ownerID, timezone string, by access.LedgerActor) {
	if !config.GoRuns(j.s.env, config.JobStockRecurring) {
		return
	}
	timezone = cmp.Or(timezone, usertime.Taipei)
	state, err := j.state(ctx, ownerID, timezone)
	if err != nil {
		if ctx.Err() == nil {
			j.s.log.Error("共用帳本的定期定額檢查失敗", "ledgerId", by.LedgerID, "err", err)
		}
		return
	}
	j.mu.Lock()
	skip := j.shared[by.LedgerID] == state
	if !skip {
		j.shared.set(by.LedgerID, state)
	}
	j.mu.Unlock()
	if skip {
		return
	}
	started := j.s.tasks.Go("ledger-stock-recurring", func(ctx context.Context) error {
		if _, err := j.ProcessLedger(ctx, ownerID, timezone, by); err != nil {
			j.forget(j.shared, by.LedgerID)
			j.s.log.Error("共用帳本的定期定額處理失敗", "ledgerId", by.LedgerID, "err", err)
		}
		return nil
	})
	if !started {
		j.forget(j.shared, by.LedgerID)
	}
}

// ProcessLedger 對應 processStockRecurringForLedger，手動執行的端點直接呼叫。
//
// 同一本帳本已經在處理時，等那一次做完並共用結果；處理期間又有新計畫到期就再跑一次。
// 呼叫端離開不會中斷進行中的處理。這裡不看 ASSETPILOT_GO_JOBS，手動操作由收到請求的一邊執行。
func (j *StockRecurring) ProcessLedger(ctx context.Context, ownerID, timezone string, by access.LedgerActor) (StockResult, error) {
	timezone = cmp.Or(timezone, usertime.Taipei)
	var total StockResult
	for {
		run := j.join(ownerID, timezone, by)
		select {
		case <-run.done:
		case <-ctx.Done():
			return total, ctx.Err()
		}
		if run.err != nil {
			return total, run.err
		}
		total.Generated += run.result.Generated
		total.Skipped += run.result.Skipped
		total.Postponed += run.result.Postponed
		due, err := j.due(ctx, ownerID, timezone)
		if err != nil {
			return total, err
		}
		again := false
		for _, id := range due {
			again = again || !run.due[id]
		}
		if !again {
			return total, nil
		}
	}
}

// join 加入進行中的處理，沒有就開始一次。
func (j *StockRecurring) join(ownerID, timezone string, by access.LedgerActor) *stockRun {
	j.mu.Lock()
	run, ok := j.runs[by.LedgerID]
	if !ok {
		run = &stockRun{done: make(chan struct{}), due: map[string]bool{}}
		j.runs[by.LedgerID] = run
	}
	j.mu.Unlock()
	if ok {
		return run
	}
	finish := func() {
		j.mu.Lock()
		delete(j.runs, by.LedgerID)
		j.mu.Unlock()
		close(run.done)
	}
	started := j.s.tasks.Go("ledger-stock-recurring-run", func(ctx context.Context) error {
		defer finish()
		j.execute(ctx, run, ownerID, timezone, by)
		return nil
	})
	if !started {
		run.err = errors.New("伺服器正在關閉")
		finish()
	}
	return run
}

type stockRunDetails struct {
	StockResult
	Timezone string `json:"timezone"`
	AsOfDate string `json:"asOfDate"`
}

type stockRunFailure struct {
	Timezone string `json:"timezone"`
	AsOfDate string `json:"asOfDate"`
	Error    string `json:"error"`
}

// repeated 對應 isRepeatedStockRecurringFailure。計畫停住時每小時都會再試，和上一筆失敗相同
// 而且計畫沒有變動時不重複記錄。
func (j *StockRecurring) repeated(ctx context.Context, ownerID, ledgerID string, result StockResult, reason string) (bool, error) {
	last, err := j.s.queries().LedgerStockRecurringLastAudit(ctx, dbq.LedgerStockRecurringLastAuditParams{OwnerID: ownerID, LedgerID: ledgerID})
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	if err != nil || last.Result != "failed" || !last.Unchanged {
		return false, err
	}
	var before struct {
		StockResult
		Error string `json:"error"`
	}
	if json.Unmarshal([]byte(last.Metadata), &before) != nil {
		return false, nil
	}
	return before.StockResult == result && before.Error == reason, nil
}

// execute 對應 startStockRecurringRun。
func (j *StockRecurring) execute(ctx context.Context, run *stockRun, ownerID, timezone string, by access.LedgerActor) {
	today, err := usertime.Today(j.s.now(), timezone)
	if err != nil {
		run.err = err
		return
	}
	audit := func(result string, metadata any) error {
		return WriteAudit(ctx, j.s.store.Pool, j.s.now().UnixMilli(), AuditEntry{
			LedgerID: by.LedgerID, ActorID: by.ActorID, ActorEmail: by.Email, ActorRole: by.Role,
			Action: "stock_recurring.generated", ResourceType: "stock_transactions",
			Result: result, Metadata: metadata,
		})
	}
	run.err = guarded(func() error {
		due, err := j.due(ctx, ownerID, timezone)
		if err != nil {
			return err
		}
		for _, id := range due {
			run.due[id] = true
		}
		if run.result, err = j.process(ctx, ownerID, timezone); err != nil {
			return err
		}
		if run.result == (StockResult{}) {
			return nil
		}
		if run.result.Generated > 0 {
			return audit("success", stockRunDetails{run.result, timezone, today})
		}
		if repeated, err := j.repeated(ctx, ownerID, by.LedgerID, run.result, ""); err != nil || repeated {
			return err
		}
		return audit("failed", stockRunDetails{run.result, timezone, today})
	})
	if run.err == nil {
		return
	}
	j.forget(j.shared, by.LedgerID)
	reason, _, _ := strings.Cut(run.err.Error(), "\n") // 帳本擁有者看得到，不放進 panic 的呼叫堆疊
	reason = textx.Slice(reason, 200)
	if repeated, err := j.repeated(ctx, ownerID, by.LedgerID, StockResult{}, reason); err == nil && repeated {
		return
	}
	if err := audit("failed", stockRunFailure{timezone, today, reason}); err != nil {
		j.s.log.Error("共用帳本的定期定額失敗紀錄寫不進去", "ledgerId", by.LedgerID, "err", err)
	}
}
