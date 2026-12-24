package dashboard

import (
	"fmt"
	"math/rand/v2"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

var symbols = []string{"2330", "0050", "2884", "1234", "5009", "2317", "9999"}

// 名稱有同名、大小寫、全半形與中英混排，用來核對排序與合併。
var names = []string{"餐飲", "早餐", "午餐", "交通", "投資理財", "ETF", "etf 定額", "股票", "Coffee", "coffee", "A", "a", "ａ", "臺灣", "台灣", "分類10", "分類2", "其他", "居住", "醫療", "2026"}

var notes = []string{"", "房租", "薪水", "Rent", "rent", "Netflix", "電信費", "電 信費", "保險-1", "保險 1"}

// seed 用固定的亂數種子建立資料。每個使用者的資料集中在各自的時間點附近。
func seed(t *testing.T, s *store.Store, r *rand.Rand) {
	for i, c := range scenes {
		testdb.User(t, s, c.user)
		testdb.Exec(t, s, `UPDATE users SET timezone = $2 WHERE id = $1`, c.user, c.zone)
		if i%2 == 0 {
			testdb.Exec(t, s, `INSERT INTO user_settings (user_id, dashboard_layout, dashboard_layout_updated_at) VALUES ($1, $2, 1234)`,
				c.user, `{"moduleOrder":["spending","incomeRecent"],"hiddenModules":["attention"]}`)
		}
		testdb.Exec(t, s, `INSERT INTO exchange_rates (user_id, currency, rate_to_twd) VALUES ($1, 'USD', '31.234'), ($1, 'JPY', '0.2153')`, c.user)
	}
	// 舊版升級上來的資料庫沒有這些限制。
	testdb.Exec(t, s, `ALTER TABLE recurring DROP CONSTRAINT IF EXISTS recurring_frequency_check, DROP CONSTRAINT IF EXISTS recurring_type_check, DROP CONSTRAINT IF EXISTS recurring_amount_check`)
	tx, err := s.Pool.Begin(t.Context()) // 幾千筆資料一次提交，比逐筆快很多
	if err != nil {
		t.Fatal(err)
	}
	for i, c := range scenes {
		p := planter{t, tx, r, c, fmt.Sprintf("%d-", i)}
		p.categories()
		p.accounts()
		p.transactions()
		p.invoices()
		p.recurring()
		p.stocks()
		p.goals()
	}
	if err := tx.Commit(t.Context()); err != nil {
		t.Fatal(err)
	}
	for _, symbol := range []string{"2330", "9999"} { // 收盤價是 0 的舊快取也要照用
		testdb.Exec(t, s, `INSERT INTO stock_month_close_prices (symbol, year_month, close_price, close_date, updated_at)
			VALUES ($1, '2026-02', 0, '', 1), ($1, '2026-03', 555.5, '2026/03/31', 1), ($1, '2028-01', 12.34, '2028/01/31', 1)`, symbol)
	}
}

type planter struct {
	t  *testing.T
	tx pgx.Tx
	r  *rand.Rand
	scene
	prefix string // 識別碼的開頭，每個使用者不同
}

func (p planter) exec(sql string, args ...any) {
	p.t.Helper()
	if _, err := p.tx.Exec(p.t.Context(), sql, args...); err != nil {
		p.t.Fatal(err)
	}
}

func (p planter) id(kind string, n int) string { return fmt.Sprintf("%s%s%02d", p.prefix, kind, n) }

// day 大多落在 at 前兩個月內，其餘散在前後一年。
func (p planter) day() string {
	offset := p.r.IntN(75) - 65
	if p.r.IntN(4) == 0 {
		offset = p.r.IntN(480) - 430
	}
	return p.at.AddDate(0, 0, offset).Format(time.DateOnly)
}

const categoryCount = 26

func (p planter) categories() {
	for n := range categoryCount {
		parent := pick[any](p.r, nil, "")
		kind := "expense"
		if n%5 == 4 {
			kind = "income"
		}
		if n >= 10 {
			parent = p.id("c", p.r.IntN(10))
		}
		p.exec(`INSERT INTO categories (id, user_id, name, type, color, sort_order, parent_id) VALUES ($1, $2, $3, $4, $5, $6, $7)`,
			p.id("c", n), p.user, pick(p.r, names...), kind, pick[any](p.r, nil, "", "#111111", "#222222", "#333333"), pick[any](p.r, nil, 0, 1, 1, 2), parent)
	}
}

// category 偶爾是已經刪除的分類。不產生別人的分類：Node 會顯示別人的分類名稱，
// Go 刻意不顯示，見 routes 的 TestForeignReferencesStayHidden。
func (p planter) category() any {
	switch p.r.IntN(12) {
	case 0:
		return nil
	case 1:
		return ""
	case 2:
		return pick(p.r, "gone", "gone-c03", "gone-c12")
	}
	return p.id("c", p.r.IntN(categoryCount))
}

const accountCount = 11

func (p planter) accounts() {
	for n := range accountCount {
		created := pick[any](p.r, nil, "1767225600000", "2020-01-01T00:00:00.000Z", p.at.AddDate(0, -2, 0).Format(time.RFC3339))
		p.exec(`INSERT INTO accounts (id, user_id, name, category, account_type, initial_balance, currency, exclude_from_total, created_at, sort_order)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)`,
			p.id("a", n), p.user, "帳戶"+pick(p.r, names...), pick[any](p.r, "bank", "bank", "bank", "credit_card", "cash", "virtual_wallet", "securities", "", nil),
			pick[any](p.r, "銀行", "信用卡", "", nil), pick[any](p.r, nil, 0, 1000, -250.335, 98765.43), pick[any](p.r, "TWD", "TWD", "USD", "JPY", "EUR", "usd", nil, "?"),
			pick[any](p.r, nil, 0, 0, 0, 0, 1), created, pick[any](p.r, 0, 1, 2))
	}
}

func (p planter) transactions() {
	for n := range 420 {
		amount := pick(p.r, 0, 0.01, 1.47, 4.02, 100, 100, 250, 1234.56, float64(p.r.IntN(5000)), float64(p.r.IntN(500000))/100)
		original := pick[any](p.r, nil, 0, amount, amount/2)
		// 每筆的建立時間都不同，最近交易的先後才有明確的答案。
		p.exec(`INSERT INTO transactions (id, user_id, type, amount, currency, original_amount, fx_rate, date, category_id, account_id, note, exclude_from_stats, created_at, is_fx_fee)
			VALUES ($1, $2, $3, $4, $5, $6, '1', $7, $8, $9, $10, $11, $12, $13)`,
			p.id("t", n), p.user, pick(p.r, "expense", "expense", "expense", "expense", "income", "income", "transfer_in", "transfer_out"), amount,
			pick[any](p.r, "TWD", "TWD", "TWD", "USD", "JPY", "EUR", nil), original, p.day(), p.category(),
			pick[any](p.r, nil, p.id("a", p.r.IntN(accountCount)), p.id("a", p.r.IntN(accountCount)), p.id("a", p.r.IntN(accountCount))),
			pick(p.r, notes...), pick[any](p.r, nil, 0, 0, 0, 0, 0, 0, 0, 0, 1), n, pick(p.r, 0, 0, 0, 0, 0, 1))
	}
}

// invoices 替台幣支出綁上有明細的發票。部分交易不計入統計，或金額和綁定時不同，都不能拆分。
func (p planter) invoices() {
	for n := range 60 {
		id, tx, total := p.id("i", n), p.id("x", n), int64(10+p.r.IntN(900))
		p.exec(`INSERT INTO transactions (id, user_id, type, amount, currency, original_amount, date, category_id, account_id, exclude_from_stats, created_at, is_fx_fee)
			VALUES ($1, $2, 'expense', $3, $4, $3, $5, $6, $7, $8, $9, $10)`,
			tx, p.user, total, pick(p.r, "TWD", "TWD", "TWD", "TWD", "USD"), p.day(), p.category(), p.id("a", p.r.IntN(accountCount)),
			pick(p.r, 0, 0, 0, 0, 0, 1), 1000+n, pick(p.r, 0, 0, 0, 0, 0, 1))
		count := 1 + p.r.IntN(4)
		parts, sum := make([]int64, count), int64(0)
		for i := range parts {
			parts[i] = int64(1 + p.r.IntN(400))
			sum += parts[i]
		}
		bound := total
		if p.r.IntN(8) == 0 {
			bound++
		}
		if p.r.IntN(8) == 0 {
			sum++ // 明細合計和發票金額不同
		}
		p.exec(`INSERT INTO expense_invoices (id, user_id, invoice_number, issue_date, issued_at, period, seller_name, seller_id, invoice_total, transaction_id, bound_amount, allocation_method)
			VALUES ($1, $2, $1, '2026-11-01', '2026-11-01T00:00:00Z', '11512', '店家', '1', $3, $4, $5, 'proportional')`, id, p.user, sum, tx, bound)
		for i, part := range parts {
			var category any
			if p.r.IntN(5) > 0 {
				category = p.id("c", p.r.IntN(categoryCount)) // 收入分類視為沒有分類
			}
			p.exec(`INSERT INTO expense_invoice_items (id, user_id, invoice_id, position, name, subtotal, adjusted_subtotal, category_id)
				VALUES ($1, $2, $3, $4, '品項', $5, $5, $6)`, fmt.Sprintf("%s-%d", id, i), p.user, id, i, fmt.Sprint(part), category)
		}
	}
}

func (p planter) recurring() {
	for n := range 24 {
		p.exec(`INSERT INTO recurring (id, user_id, type, amount, currency, fx_rate, fx_fee, category_id, account_id, frequency, start_date, last_generated, note, is_active, needs_attention)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15)`,
			fmt.Sprintf("%s%s%02d", pick(p.r, "R", "r", "é"), p.prefix, n), p.user, pick(p.r, "expense", "expense", "income", "income", "其他"), pick(p.r, 0, 100, 333.33, 5000, 25000),
			pick[any](p.r, "TWD", "TWD", "USD", "JPY", "EUR", nil), pick[any](p.r, "1", "30.5", "0", "", "abc", "0.21", nil), pick[any](p.r, nil, 0, 15, 7.5),
			pick[any](p.r, p.category(), p.id("c", 3)), pick[any](p.r, nil, "gone", p.id("a", p.r.IntN(accountCount)), p.id("a", p.r.IntN(accountCount)), p.id("a", p.r.IntN(accountCount)), p.id("a", p.r.IntN(accountCount))),
			pick(p.r, "daily", "weekly", "weekly", "monthly", "monthly", "monthly", "yearly", "never"),
			pick[any](p.r, nil, "", "2026-02-30", p.day(), p.day(), p.day(), p.day(), p.day()), pick[any](p.r, nil, nil, "", p.day(), "bad"),
			pick[any](p.r, nil, pick(p.r, notes...), pick(p.r, notes...), pick(p.r, notes...)), pick(p.r, 0, 1, 1, 1, 1), pick[any](p.r, nil, 0, 0, 0, 0, 0, 1))
	}
}

func (p planter) stocks() {
	currencies := []any{"TWD"}
	if p.user == "u1" || p.user == "u4" {
		currencies = []any{"TWD", "TWD", "USD", nil}
	}
	for n, symbol := range symbols {
		stock := p.id("s", n)
		p.exec(`INSERT INTO stocks (id, user_id, symbol, market, name, current_price, currency, delisted) VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`,
			stock, p.user, symbol, pick(p.r, "TW", "TW", "TW", "tw", "US"), pick(p.r, "公司"+symbol, ""), pick[any](p.r, nil, 0, 12.34, 587, 1234.5678),
			pick(p.r, currencies...), pick[any](p.r, nil, 0, 0, 0, 1))
		if p.user == "u5" && n > 0 {
			continue // 只有一檔股票有交易
		}
		for k := range p.r.IntN(14) {
			kind, price, note := pick(p.r, "buy", "buy", "sell"), pick(p.r, 9.99, 50, 587), pick[any](p.r, nil, "", "備註")
			if p.r.IntN(5) == 0 {
				kind, price, note = "buy", 0, pick[any](p.r, "[SYNTH] 股票股利配發", "舊 股票股利配發", nil)
			}
			p.exec(`INSERT INTO stock_transactions (id, user_id, stock_id, type, shares, price, fee, tax, date, note, created_at) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)`,
				fmt.Sprintf("%s-%02d", stock, k), p.user, stock, kind, pick(p.r, 1, 3, 10, 0.1, 0.7, 1000), price, pick[any](p.r, nil, 0, 20, 1.5), pick[any](p.r, nil, 0, 3), p.day(), note, k)
		}
		for k := range p.r.IntN(4) {
			p.exec(`INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares) VALUES ($1, $2, $3, $4, $5, $6)`,
				fmt.Sprintf("%s-d%d", stock, k), p.user, stock, p.day(), pick[any](p.r, nil, 0, 12.5, 1000), pick[any](p.r, nil, 0, 1, 0.3))
		}
	}
}

func (p planter) goals() {
	for n := range 5 {
		p.exec(`INSERT INTO savings_goals (id, user_id, name, target_amount, target_date, start_date, account_id, category_id, created_at, updated_at)
			VALUES ($1, $2, $3, $4, $5, $6, $7, '', $8, $8)`, p.id("g", n), p.user, fmt.Sprintf("目標%d", n), 100000+n*77777,
			p.at.AddDate(0, n-1, 0).Format(time.DateOnly), p.at.AddDate(-1, 0, 0).Format(time.DateOnly), p.id("a", n), n)
	}
}
