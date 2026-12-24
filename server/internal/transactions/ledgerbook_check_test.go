package transactions_test

import (
	"fmt"
	"math"
	"math/rand/v2"
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/budgets"
	"github.com/es94111/AssetPilot/server/internal/calendar"
	"github.com/es94111/AssetPilot/server/internal/reports"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/transactions"
)

func (b *book) bad(format string, args ...any) {
	b.e.t.Helper()
	b.e.t.Fatalf(format+"\n最後幾步：\n%s", append(args, strings.Join(b.log[max(0, len(b.log)-6):], "\n"))...)
}

// checkRows 逐列比對資料庫，並確認發票只綁在仍然存在的台幣支出上。
func (b *book) checkRows() {
	b.e.t.Helper()
	var want []string
	for id, v := range b.items {
		to := ""
		if v.transfer() {
			to = b.items[v.linked].account
		}
		want = append(want, fmt.Sprint(id, "|", v.kind, "|", v.currency, "|", v.date, "|", v.category, "|", v.account, "|", v.twd, "|", v.original, "|", v.excluded, "|", v.fee, "|", v.linked, "|", to))
	}
	slices.Sort(want)
	got := testdb.One[string](b.e.t, b.e.s, `SELECT COALESCE(string_agg(concat_ws('|', id, type, currency, date, COALESCE(category_id, ''), account_id, trim_scale(amount),
		trim_scale(original_amount * 100), (exclude_from_stats = 1)::text, (is_fx_fee = 1)::text, COALESCE(linked_id, ''), COALESCE(transfer_to_account_id, '')), E'\n' ORDER BY id COLLATE "C"), '') FROM transactions`)
	if got != strings.Join(want, "\n") {
		b.bad("資料庫\n%s\n應為\n%s", got, strings.Join(want, "\n"))
	}
	if n := testdb.One[int](b.e.t, b.e.s, `SELECT count(*) FROM expense_invoices i WHERE transaction_id IS NOT NULL AND NOT EXISTS (
		SELECT 1 FROM transactions t WHERE t.id = i.transaction_id AND t.type = 'expense' AND t.currency = 'TWD' AND t.is_fx_fee = 0)`); n != 0 {
		b.bad("%d 張發票綁在不該綁的交易", n)
	}
}

type dayTotal struct{ Income, Expense float64 }

// checkPages 用同一份帳本算出餘額、報表、行事曆與預算，和每個頁面的 API 比對。
func (b *book) checkPages() {
	e := b.e
	e.t.Helper()
	balance, daily, total, used := map[string]int64{}, map[string]dayTotal{}, map[string]int64{}, map[string]int64{}
	for _, v := range b.items {
		amount := v.original // 帳戶幣別的分
		if usd := v.account == "usd"; usd != (v.currency == "USD") {
			if amount = v.twd * 100; usd {
				amount = half(v.twd*10000, usdRate)
			}
		}
		if v.kind == "expense" || v.kind == "transfer_out" {
			amount = -amount
		}
		balance[v.account] += amount
		if v.excluded || v.transfer() {
			continue
		}
		total[v.kind] += v.twd
		d := daily[v.date]
		if v.kind == "income" {
			d.Income += float64(v.twd)
		} else {
			d.Expense += float64(v.twd)
			used[v.date[:7]] += v.twd
			used[v.date[:7]+v.category] += v.twd
		}
		daily[v.date] = d
	}
	for _, a := range testapi.Read[[]struct {
		ID      string
		Balance float64
	}](e.t, e.Do("u", "GET", "/api/accounts", ""), 200) {
		if math.Abs(a.Balance*100-float64(balance[a.ID])) > 0.01 {
			b.bad("%s 的餘額是 %v，應為 %v", a.ID, a.Balance, float64(balance[a.ID])/100)
		}
	}
	for _, kind := range []string{"income", "expense"} {
		report := testapi.Read[struct{ Total float64 }](e.t, e.Do("u", "GET", "/api/reports?type="+kind+"&from=2026-01-01&to=2026-03-31", ""), 200)
		if report.Total != float64(total[kind]) {
			b.bad("%s 報表是 %v，應為 %d", kind, report.Total, total[kind])
		}
	}
	for _, month := range []string{"2026-01", "2026-02", "2026-03"} {
		page := testapi.Read[struct {
			DailyTotals map[string]dayTotal `json:"dailyTotals"`
		}](e.t, e.Do("u", "GET", "/api/calendar?date="+month+"-15", ""), 200)
		for date, d := range daily {
			if date[:7] == month && page.DailyTotals[date] != d {
				b.bad("行事曆 %s 是 %v，應為 %v", date, page.DailyTotals[date], d)
			}
		}
		rows := testapi.Read[[]struct {
			ID   string
			Used float64
		}](e.t, e.Do("u", "GET", "/api/budgets?yearMonth="+month, ""), 200)
		if len(rows) != 2 {
			b.bad("預算有 %d 筆", len(rows))
		}
		for _, row := range rows {
			if row.Used != float64(used[row.ID]) { // 預算的編號就是月份加分類
				b.bad("預算 %s 用了 %v，應為 %d", row.ID, row.Used, used[row.ID])
			}
		}
	}
}

// 隨機新增、轉帳、修改、批次、刪除，每一步都用獨立算法核對每一列、餘額、報表、行事曆、預算與發票。
func TestRandomOperations(t *testing.T) {
	const seeds, steps = 3, 50 // 修改交易的規則時，請先加大組數跑過
	for seed := range uint64(seeds) {
		t.Run(fmt.Sprint(seed), func(t *testing.T) {
			e := setup(t)
			e.API = testapi.New(t, e.s, transactions.Register, transactions.RegisterBatch, accounts.Register, reports.Register, calendar.Register, budgets.Register)
			testdb.Exec(t, e.s, "INSERT INTO exchange_rates (user_id, currency, rate_to_twd, is_manual, updated_at) VALUES ('u', 'USD', '32.5', 1, 1)")
			for _, month := range []string{"2026-01", "2026-02", "2026-03"} {
				testdb.Exec(t, e.s, `INSERT INTO budgets (id, user_id, category_id, year_month, amount, created_at, updated_at) VALUES
					($1, 'u', NULL, $1, 1000, 1, 1), ($1 || 'lunch', 'u', 'lunch', $1, 1000, 1, 1)`, month)
			}
			testdb.Exec(t, e.s, `INSERT INTO expense_invoices (id, user_id, invoice_number, issue_date, issued_at, period, seller_name, seller_id, invoice_total, allocation_method)
				SELECT day || n, 'u', day || n, day, day, '', '', '', n * 10, 'proportional' FROM generate_series(1, 40) n, unnest(ARRAY['2026-01-31', '2026-02-01', '2026-02-28']) day`)
			b := &book{e: e, r: rand.New(rand.NewPCG(58, seed)), items: map[string]*item{}}
			for range steps {
				b.step()
				b.checkRows()
				b.checkPages()
			}
			t.Logf("%d 筆交易，%d 張發票配對", len(b.items), testdb.One[int](t, e.s, "SELECT count(*) FROM expense_invoices WHERE transaction_id IS NOT NULL"))
		})
	}
}
