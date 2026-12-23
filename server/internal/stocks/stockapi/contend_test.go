package stockapi

import (
	"fmt"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// lockCases 各跑一次不上鎖的對照組與正常上鎖。run 用 gated 確保每個請求都讀完才開始寫入。
func lockCases(t *testing.T, run func(t *testing.T, h *site, locked bool)) {
	t.Helper()
	for _, locked := range []bool{false, true} {
		t.Run(fmt.Sprintf("上鎖=%v", locked), func(t *testing.T) {
			s := testdb.NewSize(t, testdb.Workers+2)
			fixture(t, s, 100)
			h := newSite(t, s, flat("100"))
			h.Do("u", "GET", "/api/stocks", "") // 先建立個人帳本，免得請求在那裡互相等待
			if !locked {
				testdb.DisableLocks(t, s)
			}
			testdb.Warm(t, s, testdb.Workers+2)
			run(t, h, locked)
		})
	}
}

// together 同時送出 20 個請求。
func (h *site) together(t *testing.T, table, method, target string, body func(i int) string) []*httptest.ResponseRecorder {
	t.Helper()
	out := make([]*httptest.ResponseRecorder, testdb.Workers)
	gated(t, h.s, table, testdb.Workers, func(i int) { out[i] = h.Do("u", method, target, body(i)) })
	return out
}

func TestCreateSameSymbol(t *testing.T) {
	lockCases(t, func(t *testing.T, h *site, locked bool) {
		got := testdb.Statuses(h.together(t, "stocks", "POST", "/api/stocks", func(i int) string {
			return fmt.Sprintf(`{"symbol":%q,"name":"%d"}`, []string{"2317", " 2317 "}[i%2], i)
		}))
		saved := testdb.One[int](t, h.s, "SELECT count(*) FROM stocks WHERE symbol = '2317'")
		if got[201] != saved || got[201]+got[400] != testdb.Workers {
			t.Fatalf("回應 %v 和資料庫的 %d 筆不符", got, saved)
		}
		if (saved == 1) != locked {
			t.Errorf("新增了 %d 筆", saved)
		}
	})
}

func TestToggleTogether(t *testing.T) {
	lockCases(t, func(t *testing.T, h *site, locked bool) {
		on := 0
		for _, w := range h.together(t, "stock_recurring", "PATCH", "/api/stock-recurring/p/toggle", func(int) string { return "" }) {
			if testapi.Read[struct{ IsActive bool }](t, w, 200).IsActive {
				on++
			}
		}
		if (on == testdb.Workers/2) != locked {
			t.Errorf("20 次切換有 %d 次變成啟用", on)
		}
	})
}

// 每個請求只改一個欄位，不能把別人剛改的欄位蓋回舊值。
func TestSettingsTogether(t *testing.T) {
	fields := []string{"feeDiscount", "feeRate", "sellTaxRateStock", "sellTaxRateEtf"}
	lockCases(t, func(t *testing.T, h *site, locked bool) {
		for _, w := range h.together(t, "stock_settings", "PUT", "/api/stock-settings", func(i int) string {
			return `{"` + fields[i%len(fields)] + `":0.0055}`
		}) {
			if w.Code != 200 {
				t.Errorf("得到 %d %s", w.Code, w.Body)
			}
		}
		kept := strings.Count(h.Do("u", "GET", "/api/stock-settings", "").Body.String(), ":0.0055")
		if (kept == len(fields)) != locked {
			t.Errorf("四個欄位留下 %d 個", kept)
		}
	})
}

// 修改計畫時剛好入帳：修改會沿用讀到的進度，讀到舊的就會把剛完成的進度蓋掉。
func TestEditKeepsProgress(t *testing.T) {
	lockCases(t, func(t *testing.T, h *site, locked bool) {
		tx, err := h.s.Pool.Begin(t.Context()) // 代替已經寫入、還沒提交的入帳
		if err != nil {
			t.Fatal(err)
		}
		if err := store.LockOwner(t.Context(), tx, "stocks", "u"); err != nil {
			t.Fatal(err)
		}
		if _, err := tx.Exec(t.Context(), "UPDATE stock_recurring SET last_generated = $1", today); err != nil {
			t.Fatal(err)
		}
		finished := make(chan struct{})
		go func() {
			defer close(finished)
			h.want("PUT", "/api/stock-recurring/p", `{"stockId":"2330","amount":5000,"frequency":"daily","startDate":"2026-12-21"}`, 200, `{"ok":true}`)
		}()
		waitForLock(t, h.s)
		if err := tx.Commit(t.Context()); err != nil {
			t.Fatal(err)
		}
		<-finished
		if got := progress(t, h.s, "p"); (got == today) != locked {
			t.Errorf("進度是 %s", got)
		}
	})
}

// 改名稱時剛好更新股價（自動更新不拿 stocks 鎖），不能把新的股價蓋回舊的。
func TestRenameKeepsPrice(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	fixture(t, s, 100)
	h := newSite(t, s, offline)
	tx, err := s.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	if _, err := tx.Exec(t.Context(), "UPDATE stocks SET current_price = 123.5 WHERE id = '2330'"); err != nil {
		t.Fatal(err)
	}
	finished := make(chan struct{})
	go func() {
		defer close(finished)
		h.want("PUT", "/api/stocks/2330", `{"name":"改名"}`, 200, `{"ok":true,"recalculated":0}`)
	}()
	waitForLock(t, s)
	if err := tx.Commit(t.Context()); err != nil {
		t.Fatal(err)
	}
	<-finished
	if got := testdb.One[string](t, s, "SELECT name || ' ' || current_price FROM stocks WHERE id = '2330'"); got != "改名 123.5" {
		t.Errorf("得到 %s", got)
	}
}

func waitForLock(t *testing.T, s *store.Store) {
	t.Helper()
	for range 3000 {
		if testdb.One[int](t, s, "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'") > 0 {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Error("沒有等到鎖")
}
