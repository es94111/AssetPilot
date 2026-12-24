package stockapi

import (
	"net/http"
	"strings"
	"sync"
	"sync/atomic"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 對應 tests/lib/sharedLedger.test.ts 的定期定額部分。帳本在火奴魯魯，今天是 12 月 22 日。
func TestSharedLedger(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	for _, id := range []string{"owner", "editor", "viewer"} {
		testdb.User(t, s, id)
	}
	testdb.Exec(t, s, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at) VALUES ('home', '家用', 'owner', 'data', 'Pacific/Honolulu', 1, 1)`)
	testdb.Exec(t, s, `INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ('home', 'owner', 'owner'), ('home', 'editor', 'editor'), ('home', 'viewer', 'viewer')`)
	addAccount(t, s, "data", "shared")
	addAccount(t, s, "editor", "private")
	addStock(t, s, "editor", "secret", "TW", 1)

	var asked atomic.Int64
	var gate atomic.Pointer[func()]
	h := newSite(t, s, roundTrip(func(r *http.Request) (*http.Response, error) {
		if r.URL.Host == "www.twse.com.tw" {
			asked.Add(1)
			if wait := gate.Swap(nil); wait != nil {
				(*wait)()
			}
		}
		return flat("10")(r)
	}))
	h.d.Access.Hooks.PersonalStockRecurring, h.d.Access.Hooks.LedgerStockRecurring = h.jobs.Personal, h.jobs.Ledger
	send := func(user, method, target, body string) string {
		t.Helper()
		w := h.Do(user, method, target, body, "X-Ledger-Id", "home")
		if w.Code >= 300 {
			t.Fatalf("%s %s %s 得到 %d %s", user, method, target, w.Code, w.Body)
		}
		return w.Body.String()
	}
	newID := func(target, body string) string {
		t.Helper()
		w := h.Do("editor", "POST", target, body, "X-Ledger-Id", "home")
		return testapi.Read[struct{ ID string }](t, w, w.Code).ID
	}
	plan := func(stock, start string) string {
		return `{"stockId":"` + stock + `","amount":100,"frequency":"yearly","startDate":"` + start + `","accountId":"shared"}`
	}
	check := func(what string, trades, audits int) {
		t.Helper()
		h.d.Tasks.Wait()
		got := testdb.One[int](t, s, "SELECT count(*) FROM stock_transactions WHERE user_id = 'data'")
		logged := testdb.One[int](t, s, "SELECT count(*) FROM ledger_audit_log WHERE ledger_id = 'home' AND action = 'stock_recurring.generated' AND result = 'success' AND actor_user_id = 'editor'")
		if got != trades || logged != audits {
			t.Errorf("%s：有 %d 筆交易、%d 筆稽核，應為 %d、%d", what, got, logged, trades, audits)
		}
	}

	first := newID("/api/stocks", `{"symbol":"0050"}`)
	// 個人帳本的股票與帳戶不能用在共用帳本。
	for body, want := range map[string]string{
		plan("secret", "2026-12-22"):                                       "股票不存在",
		strings.Replace(plan(first, "2026-12-22"), "shared", "private", 1): "帳戶不存在或無權限",
	} {
		if w := h.Do("editor", "POST", "/api/stock-recurring", body, "X-Ledger-Id", "home"); w.Code != 400 || !strings.Contains(w.Body.String(), want) {
			t.Errorf("得到 %d %s", w.Code, w.Body)
		}
	}
	// 新增的人自己也會觸發處理，所以先放到明天，等那次做完才改成今天。
	newID("/api/stock-recurring", plan(first, "2026-12-23"))
	check("帳本的今天還沒到", 0, 0)
	testdb.Exec(t, s, "UPDATE stock_recurring SET start_date = '2026-12-22'")
	send("viewer", "GET", "/api/stocks", "")
	check("檢視者不能觸發", 0, 0)
	testdb.Together(2, func(int) { h.Do("editor", "GET", "/api/stocks", "", "X-Ledger-Id", "home") })
	check("同時讀取只入帳一次", 1, 1)
	if got := testdb.One[string](t, s, "SELECT date || ' ' || account_id FROM stock_transactions WHERE user_id = 'data'"); got != "2026-12-22 shared" {
		t.Errorf("得到 %s", got)
	}

	// 自動處理進行中又新增計畫，手動執行要等它做完，並接著處理新的計畫。
	second, third := newID("/api/stocks", `{"symbol":"0051"}`), newID("/api/stocks", `{"symbol":"0052"}`)
	h.d.Tasks.Wait()
	entered, release := make(chan struct{}), make(chan struct{})
	hold := func() { close(entered); <-release }
	before := asked.Load()
	gate.Store(&hold)
	newID("/api/stock-recurring", plan(second, "2026-12-22"))
	send("editor", "GET", "/api/stocks", "")
	<-entered
	newID("/api/stock-recurring", plan(third, "2026-12-22"))
	var manual sync.WaitGroup
	manual.Go(func() {
		w := h.Do("editor", "POST", process, "", "X-Ledger-Id", "home")
		if got := testapi.Read[ledger.StockResult](t, w, 200); got != (ledger.StockResult{Generated: 2}) {
			t.Errorf("手動執行得到 %+v", got)
		}
	})
	close(release)
	manual.Wait()
	check("手動與自動共用同一次處理", 3, 3)
	if n := asked.Load() - before; n != 2 {
		t.Errorf("查了 %d 次股價，每檔應只查一次", n)
	}
	if w := h.Do("viewer", "POST", process, "", "X-Ledger-Id", "home"); w.Code != 403 {
		t.Errorf("檢視者手動執行得到 %d", w.Code)
	}
}
