package quoteapi

import (
	"sync"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

var goRuns = map[string]string{"ASSETPILOT_GO_JOBS": "stock-price"}

const runNow = "/api/admin/stock-price-update/run-now"

func summary(t *testing.T, s *store.Store) string {
	t.Helper()
	return testdb.One[string](t, s, "SELECT stock_auto_update_last_run || ' ' || stock_auto_update_last_summary FROM system_settings WHERE id = 1")
}

func TestRunUpdatesEveryHolder(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	testdb.User(t, s, "other")
	f := setup(s, map[string]string{"tse_2330.tw": live2330, "chart/AAPL": aapl}, nil)
	const at = "2026-12-23T02:00:00.000Z"
	f.check(t, "POST", runNow, "", 200, `{"status":"completed","updatedSymbols":0,"updatedRows":0,"failed":0}`)
	if got := summary(t, s); got != "1797991200000 "+at+" 管理員手動：無持股可更新" {
		t.Errorf("摘要 %s", got)
	}
	addStock(t, s, "a", "u", "TW", "2330", 1, 0)
	addStock(t, s, "b", "other", "TW", "2330", 1, 0)
	addStock(t, s, "c", "other", "TW", "2330", 1, 1) // 已下市
	addStock(t, s, "d", "u", "US", "AAPL", 1, 0)
	addStock(t, s, "e", "u", "TW", "9999", 1, 0)
	addStock(t, s, "f", "u", "US", "2330", 1, 0) // 同代號、不同市場
	f.check(t, "POST", runNow, "", 200, `{"status":"completed","updatedSymbols":2,"updatedRows":3,"failed":2,"totalSymbols":4}`)
	if got := testdb.One[string](t, s, "SELECT string_agg(id || trim_scale(current_price), ' ' ORDER BY id) FROM stocks WHERE updated_at::bigint = 1797991200000"); got != "a1050 b1050 d212.34" {
		t.Errorf("更新了 %s", got)
	}
	if got := summary(t, s); got != "1797991200000 "+at+" 管理員手動：更新 2/4 檔（3 筆持股），失敗 2 檔（完成於 "+at+"）" {
		t.Errorf("摘要 %s", got)
	}
}

func TestRunFailureAndOverlap(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	addStock(t, s, "a", "u", "TW", "2330", 1, 0)
	f := setup(s, map[string]string{"tse_2330.tw": live2330}, nil)
	testdb.Exec(t, s, "ALTER TABLE stocks ADD CONSTRAINT test_reject CHECK (current_price < 100)")
	got := Prices(f.d).Run(t.Context(), "測試")
	if got.Status != "failed" || got.Reason == "" || got.TotalSymbols != 0 {
		t.Errorf("得到 %+v", got)
	}
	if text := summary(t, s); text != "1797991200000 2026-12-23T02:00:00.000Z 測試：更新失敗 — "+got.Reason {
		t.Errorf("摘要 %s", text)
	}
	testdb.Exec(t, s, "ALTER TABLE stocks DROP CONSTRAINT test_reject")
	// 同時觸發 20 次，只有一個在執行。
	f.delay = 50 * time.Millisecond
	f.ms.Add(time.Hour.Milliseconds())
	results := make([]Summary, testdb.Workers)
	testdb.Together(testdb.Workers, func(i int) { results[i] = Prices(f.d).Run(t.Context(), "測試") })
	completed := 0
	for _, r := range results {
		if r.Status == "completed" {
			completed++
		} else if r != (Summary{Status: "already_running"}) {
			t.Errorf("得到 %+v", r)
		}
	}
	if completed != 1 {
		t.Errorf("執行了 %d 次", completed)
	}
}

func TestAutoConditions(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	addStock(t, s, "a", "u", "TW", "2330", 1, 0)
	replies := map[string]string{"tse_2330.tw": live2330}
	started := func(at time.Time, env map[string]string, settings string) bool {
		t.Helper()
		testdb.Exec(t, s, "UPDATE system_settings SET stock_auto_update_enabled = 1, stock_auto_update_interval_min = 10, stock_auto_update_last_run = 0")
		if settings != "" {
			testdb.Exec(t, s, "UPDATE system_settings SET "+settings)
		}
		f := setup(s, replies, env)
		f.ms.Store(at.UnixMilli())
		if err := Prices(f.d).Auto(t.Context()); err != nil {
			t.Error(err)
		}
		return f.calls.Load() > 0
	}
	for name, c := range map[string]struct {
		at       time.Time
		env      map[string]string
		settings string
		want     bool
	}{
		"交易時段":      {tradingDay, goRuns, "", true},
		"由 Node 執行": {tradingDay, nil, "", false},
		"關閉":        {tradingDay, goRuns, "stock_auto_update_enabled = 0", false},
		"沒有設定視為開啟":  {tradingDay, goRuns, "stock_auto_update_enabled = NULL, stock_auto_update_interval_min = NULL, stock_auto_update_last_run = NULL", true},
		"間隔未到":      {tradingDay, goRuns, "stock_auto_update_last_run = 1797990600001", false},
		"剛好到間隔":     {tradingDay, goRuns, "stock_auto_update_last_run = 1797990600000", true},
		"間隔至少一分鐘":   {tradingDay, goRuns, "stock_auto_update_interval_min = 0, stock_auto_update_last_run = 1797991140001", false},
		"台股收盤後":     {tradingDay.Add(4*time.Hour + time.Minute), goRuns, "", false},
		"美股開盤":      {time.Date(2026, 12, 23, 14, 30, 0, 0, time.UTC), goRuns, "", true},
		"週末":        {tradingDay.AddDate(0, 0, 3), goRuns, "", false},
	} {
		if got := started(c.at, c.env, c.settings); got != c.want {
			t.Errorf("%s：執行=%v，應為 %v", name, got, c.want)
		}
	}
	// 同一個程式 30 秒內只檢查一次。
	f := setup(s, replies, goRuns)
	testdb.Exec(t, s, "UPDATE system_settings SET stock_auto_update_enabled = 0")
	auto := func() int64 {
		if err := Prices(f.d).Auto(t.Context()); err != nil {
			t.Error(err)
		}
		return f.calls.Load()
	}
	auto()
	testdb.Exec(t, s, "UPDATE system_settings SET stock_auto_update_enabled = 1, stock_auto_update_last_run = 0")
	if auto() != 0 {
		t.Error("30 秒內不應再檢查")
	}
	f.ms.Add(checkCooldown.Milliseconds())
	if auto() != 1 {
		t.Error("30 秒後應執行")
	}
}

// 20 個執行個體同時檢查，只有一個會更新。
func TestAutoRunsOnce(t *testing.T) {
	testdb.LockCases(t, nil, func(t *testing.T, s *store.Store, locked bool) {
		testdb.User(t, s, "u")
		addStock(t, s, "a", "u", "TW", "2330", 1, 0)
		instances := make([]*fixture, testdb.Workers)
		for i := range instances {
			instances[i] = setup(s, map[string]string{"tse_2330.tw": live2330}, goRuns)
		}
		// 全部停在記下開始時間之前。沒有鎖時，每個執行個體都已經讀到「該更新了」。
		waiting, release := hold(t, s, "SELECT FROM system_settings WHERE id = 1")
		var done sync.WaitGroup
		for _, f := range instances {
			done.Go(func() {
				if err := Prices(f.d).Auto(t.Context()); err != nil {
					t.Error(err)
				}
			})
		}
		waiting(testdb.Workers)
		release()
		done.Wait()
		ran := 0
		for _, f := range instances {
			if f.calls.Load() > 0 {
				ran++
			}
		}
		t.Logf("上鎖=%v：%d 個執行個體更新了股價", locked, ran)
		if locked && ran != 1 {
			t.Errorf("應只有一個執行，得到 %d 個", ran)
		}
		if !locked && ran != testdb.Workers {
			t.Error("對照組沒有重現重複執行，這個測試抓不到問題")
		}
	})
}

func TestConcurrency(t *testing.T) {
	for value, want := range map[string]int{"": 1, "0": 1, "3": 3, "7.9": 7, "99": 20, "abc": 5, "-2": 1, " 4 ": 4} {
		if got := concurrency(config.FromMap(map[string]string{"TWSE_MAX_CONCURRENCY": value})); got != want {
			t.Errorf("%q 得到 %d，應為 %d", value, got, want)
		}
	}
	if got := concurrency(config.FromMap(nil)); got != 5 {
		t.Errorf("沒有設定時得到 %d", got)
	}
}
