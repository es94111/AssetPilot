package stockapi

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 測試裡的今天是 2026-12-23，星期三。
const (
	today   = "2026-12-23"
	process = "/api/stock-recurring/process"
)

// fixture 的股票目前價格是 999，定期定額不能用。
func fixture(t *testing.T, s *store.Store) {
	t.Helper()
	testdb.User(t, s, "u")
	addAccount(t, s, "u", "sec")
	addStock(t, s, "u", "2330", "TW", 999)
	addPlan(t, s, "u", "p", "2330", "daily", "2026-12-21", 3000, "sec")
}

// 查不到股價要停在那一期等下次，不足一股則略過並往下一期。兩者不能混為一談。
func TestStopsWithoutPriceSkipsWithoutShares(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	fixture(t, s)
	market := offline
	// 12 月 23 日以前買不起一股，之後買得起。
	prices := roundTrip(func(r *http.Request) (*http.Response, error) {
		m := twseQuery.FindStringSubmatch(r.URL.String())
		if m == nil {
			return flat("1000")(r)
		}
		return reply(200, `{"stat":"OK","data":`+monthRows(m[1], func(day string) string {
			if day <= today {
				return "3000.5"
			}
			return "1000"
		})+`}`), nil
	})
	h := newSite(t, s, roundTrip(func(r *http.Request) (*http.Response, error) { return market(r) }))
	for range 2 {
		h.want("POST", process, "", 200, `{"generated":0,"skipped":1,"postponed":0}`)
		if got := progress(t, s, "p"); got != "無" {
			t.Fatalf("查不到股價時不能前進，得到 %s", got)
		}
	}
	market = prices
	h.want("POST", process, "", 200, `{"generated":0,"skipped":3,"postponed":0}`)
	if got := progress(t, s, "p"); got != today || bought(t, s, "u") != "" {
		t.Fatalf("不足一股應略過三期，得到 %s\n%s", got, bought(t, s, "u"))
	}
	// 略過的期數也算執行過，改了起始日不會再補。
	edit := func(start string) {
		t.Helper()
		h.want("PUT", "/api/stock-recurring/p", `{"stockId":"2330","amount":3000,"frequency":"daily","startDate":"`+start+`","accountId":"sec","note":"存股"}`, 200, `{"ok":true}`)
	}
	edit("2026-12-19")
	h.want("POST", process, "", 200, `{"generated":0,"skipped":0,"postponed":0}`)
	h.d.Now = func() time.Time { return testapi.Start.Add(4 * 24 * time.Hour) } // 12 月 27 日，星期日
	h.want("POST", process, "", 200, `{"generated":2,"skipped":0,"postponed":0}`)
	want := "p 2026-12-24 2026-12-24 3 1000 4 sec 存股 | 定期定額自動\np 2026-12-25 2026-12-25 3 1000 4 sec 存股 | 定期定額自動"
	if got := bought(t, s, "u"); got != want {
		t.Errorf("得到\n%s\n應為\n%s", got, want)
	}
	// 往後改就從新的起始日開始，中間不買。
	edit("2026-12-29")
	h.d.Now = func() time.Time { return testapi.Start.Add(7 * 24 * time.Hour) }
	h.want("POST", process, "", 200, `{"generated":2,"skipped":0,"postponed":0}`)
	if got := bought(t, s, "u"); !strings.HasPrefix(got, want+"\np 2026-12-29 2026-12-29 ") || progress(t, s, "p") != "2026-12-30" {
		t.Errorf("得到\n%s", got)
	}
}

// 舊版的計畫沒有金額與起始日，改用股數乘單價和 next_date。帳戶已刪除的期數全部略過。
func TestLegacyPlans(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	fixture(t, s)
	testdb.Exec(t, s, `ALTER TABLE stock_recurring DROP CONSTRAINT stock_recurring_frequency_check`)
	testdb.Exec(t, s, `UPDATE stock_recurring SET amount = NULL, shares = 5, price = 90, frequency = '', freq = 'weekly', start_date = NULL, next_date = '2026-12-16', account_id = NULL, note = NULL`)
	addPlan(t, s, "u", "q", "2330", "yearly", "2024-02-29", 3000, "deleted")
	h := newSite(t, s, flat("100"))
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
	fixture(t, s)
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
		fixture(t, s)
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
			fixture(t, s)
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

// 主機時間往回校、使用者換時區、停機幾天後再執行，都不能重複買或漏買。
func TestClockChanges(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	fixture(t, s)
	h := newSite(t, s, flat("100"))
	for _, c := range []struct{ now, zone, last string }{
		{"2026-12-22T15:59:59Z", "Asia/Taipei", "2026-12-22"},
		{"2026-12-22T16:00:00Z", "America/Los_Angeles", "2026-12-22"}, // 台北已經是 23 日
		{"2026-12-22T16:00:00Z", "Asia/Taipei", "2026-12-23"},
		{"2026-12-20T00:00:00Z", "Asia/Taipei", "2026-12-23"}, // 往回校
		{"2027-01-04T01:00:00Z", "Asia/Taipei", "2027-01-04"}, // 停機跨年
		{"2028-03-01T00:00:00Z", "Asia/Taipei", "2028-03-01"}, // 閏年
	} {
		at, err := time.Parse(time.RFC3339, c.now)
		if err != nil {
			t.Fatal(err)
		}
		h.d.Now = func() time.Time { return at }
		if _, err := h.jobs.Process(t.Context(), "u", c.zone); err != nil {
			t.Fatal(err)
		}
		if got := progress(t, s, "p"); got != c.last {
			t.Errorf("%s %s 處理到 %s，應為 %s", c.now, c.zone, got, c.last)
		}
	}
	days := 0 // 每個平日買一次，週末的期數順延到星期一，和星期一合併
	for d := time.Date(2026, 12, 21, 0, 0, 0, 0, time.UTC); d.Before(time.Date(2028, 3, 2, 0, 0, 0, 0, time.UTC)); d = d.AddDate(0, 0, 1) {
		if d.Weekday() != time.Saturday && d.Weekday() != time.Sunday {
			days++
		}
	}
	if got := testdb.One[string](t, s, "SELECT count(*) || ' ' || count(DISTINCT date) FROM stock_transactions"); got != fmt.Sprintf("%d %d", days, days) {
		t.Errorf("應有 %d 個交易日各一筆，得到 %s", days, got)
	}
}
