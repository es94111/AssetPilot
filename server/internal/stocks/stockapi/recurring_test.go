package stockapi

import (
	"context"
	"errors"
	"net/http"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 測試裡的今天是 2026-12-23，星期三。
const (
	today   = "2026-12-23"
	process = "/api/stock-recurring/process"
)

func fixture(t *testing.T, s *store.Store, price float64) {
	t.Helper()
	testdb.User(t, s, "u")
	addAccount(t, s, "u", "sec")
	addStock(t, s, "u", "2330", "TW", price)
	addPlan(t, s, "u", "p", "2330", "daily", "2026-12-21", 3000, "sec")
}

// 查不到股價要停在那一期等下次，不足一股則略過並往下一期。兩者不能混為一談。
func TestStopsWithoutPriceSkipsWithoutShares(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	fixture(t, s, 0)
	h := newSite(t, s, offline)
	for range 2 {
		h.want("POST", process, "", 200, `{"generated":0,"skipped":1,"postponed":0}`)
		if got := progress(t, s, "p"); got != "無" {
			t.Fatalf("查不到股價時不能前進，得到 %s", got)
		}
	}
	h.want("PUT", "/api/stocks/2330", `{"currentPrice":3000.5}`, 200, `{"ok":true,"recalculated":0}`)
	h.want("POST", process, "", 200, `{"generated":0,"skipped":3,"postponed":0}`)
	if got := progress(t, s, "p"); got != today || bought(t, s, "u") != "" {
		t.Fatalf("不足一股應略過三期，得到 %s\n%s", got, bought(t, s, "u"))
	}
	// 改了起始日就重新排。這次買得起，之前略過的期數會補上。
	h.want("PUT", "/api/stocks/2330", `{"currentPrice":1000}`, 200, `{"ok":true,"recalculated":0}`)
	h.want("PUT", "/api/stock-recurring/p", `{"stockId":"2330","amount":3000,"frequency":"daily","startDate":"2026-12-19","accountId":"sec","note":"存股"}`, 200, `{"ok":true}`)
	h.want("POST", process, "", 200, `{"generated":5,"skipped":0,"postponed":2}`)
	want := strings.Join([]string{
		"p 2026-12-19 2026-12-21 3 1000 4 sec 存股 | 定期定額自動 | 原排程 2026-12-19 順延",
		"p 2026-12-20 2026-12-21 3 1000 4 sec 存股 | 定期定額自動 | 原排程 2026-12-20 順延",
		"p 2026-12-21 2026-12-21 3 1000 4 sec 存股 | 定期定額自動",
		"p 2026-12-22 2026-12-22 3 1000 4 sec 存股 | 定期定額自動",
		"p 2026-12-23 2026-12-23 3 1000 4 sec 存股 | 定期定額自動",
	}, "\n")
	if got := bought(t, s, "u"); got != want {
		t.Errorf("得到\n%s\n應為\n%s", got, want)
	}
	// 再改一次起始日，已經入帳的期數由唯一索引擋下，只補沒有入帳的那一天。
	h.want("PUT", "/api/stock-recurring/p", `{"stockId":"2330","amount":3000,"frequency":"daily","startDate":"2026-12-18"}`, 200, `{"ok":true}`)
	h.want("POST", process, "", 200, `{"generated":1,"skipped":5,"postponed":2}`)
	h.want("POST", process, "", 200, `{"generated":0,"skipped":0,"postponed":0}`)
}

// 舊版的計畫沒有金額與起始日，改用股數乘單價和 next_date。帳戶已刪除的期數全部略過。
func TestLegacyPlans(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	fixture(t, s, 100)
	testdb.Exec(t, s, `ALTER TABLE stock_recurring DROP CONSTRAINT stock_recurring_frequency_check`)
	testdb.Exec(t, s, `UPDATE stock_recurring SET amount = NULL, shares = 5, price = 90, frequency = '', freq = 'weekly', start_date = NULL, next_date = '2026-12-16', account_id = NULL, note = NULL`)
	addPlan(t, s, "u", "q", "2330", "yearly", "2024-02-29", 3000, "deleted")
	h := newSite(t, s, offline)
	if due, err := h.jobs.DuePlans(t.Context(), "u", ""); err != nil || strings.Join(due, " ") != "p q" {
		t.Fatalf("到期的計畫是 %v %v", due, err)
	}
	h.want("POST", process, "", 200, `{"generated":2,"skipped":3,"postponed":0}`)
	if got, want := bought(t, s, "u"), "p 2026-12-16 2026-12-16 4 100 1  定期定額自動\np 2026-12-23 2026-12-23 4 100 1  定期定額自動"; got != want {
		t.Errorf("得到\n%s\n應為\n%s", got, want)
	}
	if got := progress(t, s, "q"); got != "2026-02-28" {
		t.Errorf("帳戶已刪除的計畫停在 %s", got)
	}
	if due, err := h.jobs.DuePlans(t.Context(), "u", "Asia/Taipei"); err != nil || due == nil || len(due) != 0 {
		t.Errorf("處理完應沒有到期的計畫，得到 %v %v", due, err)
	}
	if _, err := h.jobs.Process(t.Context(), "u", "不是時區"); err == nil {
		t.Error("時區無效應回傳錯誤")
	}
}

// 中斷不等於查不到股價：不計入略過，也不能前進。
func TestCancelled(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	fixture(t, s, 100)
	ctx, cancel := context.WithCancel(t.Context())
	h := newSite(t, s, roundTrip(func(r *http.Request) (*http.Response, error) {
		if r.URL.String() != holidayURL {
			cancel()
		}
		return nil, errors.New("斷線")
	}))
	if got, err := h.jobs.Process(ctx, "u", ""); !errors.Is(err, context.Canceled) || got != (ledger.StockResult{}) {
		t.Errorf("得到 %v %v", got, err)
	}
	if progress(t, s, "p") != "無" || bought(t, s, "u") != "" {
		t.Error("中斷後不應寫入")
	}
}

// unchecked 是對照組：查完價直接寫入，不上鎖也不重新確認。between 在查價之後、寫入之前執行。
func (h *site) unchecked(t *testing.T, plan string, between func()) {
	r := run{Jobs: h.jobs, ownerID: "u", today: today, now: 1}
	e, err := r.prepare(t.Context(), plan)
	if err != nil || e == nil {
		t.Errorf("對照組沒有找到要處理的一期：%v", err)
	}
	between()
	if err != nil || e == nil {
		return
	}
	if err := h.s.InTx(t.Context(), func(tx pgx.Tx) error {
		_, err := r.write(t.Context(), tx, *e, "trade"+plan+time.Now().String())
		return err
	}); err != nil {
		t.Error(err)
	}
}

// 20 個同時送出的處理，每一期只入帳一次。兩組都拿掉唯一索引，證明只靠鎖與重新確認就足夠。
func TestProcessOnce(t *testing.T) {
	const workers, conns = testdb.Workers, testdb.Workers + 2
	setup := func(t *testing.T) *site {
		s := testdb.NewSize(t, conns)
		fixture(t, s, 100)
		testdb.Exec(t, s, `DROP INDEX idx_stock_tx_recurring_period`)
		h := newSite(t, s, flat("100"))
		h.want("GET", "/api/stock-settings", "", 200, `{"feeRate":0.001425,"feeDiscount":1,"feeMinLot":20,"feeMinOdd":1,"sellTaxRateStock":0.003,"sellTaxRateEtf":0.001,"sellTaxRateWarrant":0.001,"sellTaxMin":1}`)
		testdb.Warm(t, s, conns)
		return h
	}
	count := func(t *testing.T, s *store.Store) int {
		return testdb.One[int](t, s, "SELECT count(*) FROM stock_transactions")
	}
	t.Run("不上鎖的對照組", func(t *testing.T) {
		h := setup(t)
		var ready sync.WaitGroup
		ready.Add(workers)
		testdb.Together(workers, func(int) { h.unchecked(t, "p", func() { ready.Done(); ready.Wait() }) })
		if n := count(t, h.s); n != workers {
			t.Errorf("對照組應重複入帳 %d 次，得到 %d", workers, n)
		}
	})
	t.Run("上鎖", func(t *testing.T) {
		h := setup(t)
		var generated, skipped atomic.Int64
		gated(t, h.s, "stock_transactions", workers, func(int) {
			got, err := h.jobs.Process(t.Context(), "u", "")
			if err != nil {
				t.Error(err)
			}
			generated.Add(int64(got.Generated))
			skipped.Add(int64(got.Skipped))
		})
		if n := count(t, h.s); n != 3 || generated.Load() != 3 || skipped.Load() != 0 {
			t.Errorf("三期應各入帳一次，資料庫有 %d 筆，回報新增 %d、略過 %d", n, generated.Load(), skipped.Load())
		}
	})
}

// 查價的時候計畫、股票或帳戶改變了，要依新的內容處理。對照組會留下錯誤的交易。
func TestChangesDuringLookup(t *testing.T) {
	const plan = "/api/stock-recurring/p"
	edit := func(stock, amount, start string) func(*testing.T, *site) {
		return func(_ *testing.T, h *site) {
			h.want("PUT", plan, `{"stockId":"`+stock+`","amount":`+amount+`,"frequency":"yearly","startDate":"`+start+`","accountId":"sec"}`, 200, `{"ok":true}`)
		}
	}
	for _, c := range []struct {
		name   string
		change func(*testing.T, *site)
		want   string
		result string
	}{
		{"沒有改變", func(*testing.T, *site) {}, "p 2026-12-23 2026-12-23 30 100 4 sec 定期定額自動", `{"generated":1,"skipped":0,"postponed":0}`},
		{"停用", func(_ *testing.T, h *site) { h.want("PATCH", plan+"/toggle", "", 200, `{"isActive":false}`) }, "", `{"generated":0,"skipped":0,"postponed":0}`},
		{"刪除計畫", func(_ *testing.T, h *site) { h.want("DELETE", plan, "", 200, `{"ok":true}`) }, "", `{"generated":0,"skipped":0,"postponed":0}`},
		{"刪除股票", func(_ *testing.T, h *site) { h.want("DELETE", "/api/stocks/2330", "", 200, `{"ok":true}`) }, "", `{"generated":0,"skipped":1,"postponed":0}`},
		{"刪除帳戶", func(t *testing.T, h *site) { testdb.Exec(t, h.s, "DELETE FROM accounts WHERE id = 'sec'") }, "", `{"generated":0,"skipped":1,"postponed":0}`},
		{"改金額", edit("2330", "5000", today), "p 2026-12-23 2026-12-23 50 100 7 sec 定期定額自動", `{"generated":1,"skipped":0,"postponed":0}`},
		{"改股票", edit("0050", "3000", today), "p 2026-12-23 2026-12-23 15 200 4 sec 定期定額自動", `{"generated":1,"skipped":0,"postponed":0}`},
		{"起始日延後", edit("2330", "3000", "2026-12-24"), "", `{"generated":0,"skipped":0,"postponed":0}`},
		{"另一次處理已經做完", func(t *testing.T, h *site) {
			testdb.Exec(t, h.s, "UPDATE stock_recurring SET last_generated = $1", today)
		}, "", `{"generated":0,"skipped":0,"postponed":0}`},
	} {
		setup := func(t *testing.T, transport http.RoundTripper) *site {
			t.Parallel()
			s := testdb.New(t)
			fixture(t, s, 1)
			addStock(t, s, "u", "0050", "TW", 1)
			testdb.Exec(t, s, `UPDATE stock_recurring SET frequency = 'yearly', start_date = $1`, today)
			// 外鍵也會擋下已刪除的股票。拿掉之後才看得出程式自己有沒有檢查。
			testdb.Exec(t, s, `ALTER TABLE stock_transactions DROP CONSTRAINT stock_transactions_stock_fk`)
			testdb.Exec(t, s, `ALTER TABLE stock_recurring DROP CONSTRAINT stock_recurring_stock_fk`)
			return newSite(t, s, transport)
		}
		market := roundTrip(func(r *http.Request) (*http.Response, error) {
			if strings.Contains(r.URL.String(), "stockNo=0050") {
				return flat("200")(r)
			}
			return flat("100")(r)
		})
		t.Run(c.name+"/對照組", func(t *testing.T) {
			h := setup(t, market)
			h.unchecked(t, "p", func() { c.change(t, h) })
			if got := bought(t, h.s, "u"); (got == c.want) != (c.name == "沒有改變") {
				t.Errorf("對照組沒有出錯，這個測試抓不到問題：%s", got)
			}
		})
		t.Run(c.name, func(t *testing.T) {
			asked, release := make(chan struct{}), make(chan struct{})
			var once sync.Once
			h := setup(t, roundTrip(func(r *http.Request) (*http.Response, error) {
				if r.URL.Host == "www.twse.com.tw" {
					once.Do(func() { close(asked); <-release })
				}
				return market(r)
			}))
			finished := make(chan struct{})
			go func() { defer close(finished); h.want("POST", process, "", 200, c.result) }()
			<-asked
			// 等待對方回應時不能佔著交易或鎖，否則這段時間其他人都不能記帳。
			if n := testdb.One[int](t, h.s, `SELECT (SELECT count(*) FROM pg_locks WHERE locktype = 'advisory' AND database = (SELECT oid FROM pg_database WHERE datname = current_database()))
				+ (SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND state LIKE 'idle in transaction%')`); n != 0 {
				t.Errorf("查價時還有 %d 個交易或鎖", n)
			}
			c.change(t, h)
			close(release)
			<-finished
			if got := bought(t, h.s, "u"); got != c.want {
				t.Errorf("得到 %q，應為 %q", got, c.want)
			}
		})
	}
}
