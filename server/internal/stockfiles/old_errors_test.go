package stockfiles

import (
	"fmt"
	"math/rand/v2"
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// oldData 是一份升級前的帳本，每檔股票放一種舊規則留下的情況。u 是使用者。
func oldData(t testing.TB, s *store.Store) {
	t.Helper()
	testdb.User(t, s, "u")
	testdb.Exec(t, s, `INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at, is_manual) VALUES ('u', 'USD', '31', 1, 1)`)
	testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name, category, account_type, currency, initial_balance) VALUES
		('sec', 'u', '元大', 'securities', '證券帳戶', 'TWD', 0), ('usd', 'u', '美元', 'bank', '銀行', 'USD', 1000), ('cash', 'u', '錢包', 'cash', '現金', 'TWD', 20000)`)
	testdb.Exec(t, s, `INSERT INTO categories (id, user_id, name, type) VALUES ('food', 'u', '餐飲', 'expense')`)
	testdb.Exec(t, s, `INSERT INTO budgets (id, user_id, category_id, year_month, amount, created_at, updated_at) VALUES ('b', 'u', NULL, '2026-12', 10000, 1, 1)`)
	for _, v := range [][5]string{
		{"exbuy", "2330", "TW", "stock", "600"}, {"right", "2881", "TW", "stock", "90"}, {"exsell", "0056", "TW", "etf", "38"}, {"bond", "00679B", "TW", "etf", "28"},
		{"sameday", "2603", "TW", "stock", "200"}, {"us", "AAPL", "US", "stock", "200"}, {"plan31", "0050", "TW", "etf", "65"}, {"day", "2317", "TW", "stock", "150"},
		{"nobuy", "2412", "TW", "stock", "120"}, {"minus", "1101", "TW", "stock", "30"},
	} {
		testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, market, stock_type, currency, current_price) VALUES ($1, 'u', $2, '', $3, $4, CASE WHEN $3 = 'US' THEN 'USD' ELSE 'TWD' END, $5::text::numeric)`,
			v[0], v[1], v[2], v[3], v[4])
	}
	n := 0
	put := func(stock, date, kind string, shares, price, fee, tax float64) string {
		n++
		id := fmt.Sprintf("t%02d", n)
		testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, fee, tax, account_id, note, created_at, tax_auto_calculated) VALUES ($1, 'u', $2, $3, $4, $5, $6, $7, $8, 'sec', '', $9, 1)`,
			id, stock, date, kind, shares, price, fee, tax, n)
		return id
	}
	paid := func(id, stock, date string, cash, shares float64, note string) {
		testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares, account_id, note, created_at) VALUES ($1, 'u', $2, $3, $4, $5, 'sec', $6, 1)`, id, stock, date, cash, shares, note)
	}
	put("exbuy", "2025-01-02", "buy", 1000, 500, 712, 0) // 除息日加碼，舊版連加碼的也算
	put("exbuy", "2025-07-15", "buy", 1000, 520, 741, 0)
	paid("d1", "exbuy", "2025-07-15", 10000, 0, "TWSE自動同步（每股$5）")
	put("right", "2025-01-02", "buy", 1000, 80, 114, 0) // 權息的明細查不到，舊版把權值加息值 9.9 當成現金
	paid("d2", "right", "2025-08-15", 9900, 0, "TWSE自動同步（每股$9.9）")
	put("exsell", "2025-01-02", "buy", 2000, 36, 102, 0) // 除息日賣光，舊版沒有這筆股利
	put("exsell", "2026-07-16", "sell", 2000, 39, 111, 78)
	put("bond", "2025-01-02", "buy", 10000, 30, 427, 0)
	put("bond", "2026-05-05", "sell", 5000, 31, 220, 155)
	put("sameday", "2026-03-03", "sell", 1000, 200, 285, 600) // 先賣後買，舊版找不到成本
	put("sameday", "2026-03-03", "buy", 1000, 190, 270, 0)
	put("us", "2026-01-05", "buy", 10, 150, 0, 0)
	put("us", "2026-06-05", "sell", 3.3, 180, 0, 0)
	put("day", "2026-04-01", "buy", 1000, 150, 213, 0)
	put("day", "2026-04-01", "sell", 1000, 152, 216, 228)
	testdb.Exec(t, s, `UPDATE stock_transactions SET day_trade = 1 WHERE stock_id = 'day' AND type = 'sell'`)
	put("nobuy", "2025-01-02", "buy", 1000, 110, 156, 0)
	paid("d3", "nobuy", "2025-08-01", 0, 50, "舊") // 只有股利紀錄，沒有配股的買進
	put("minus", "2024-03-01", "sell", 5, 40, 1, 1)
	put("minus", "2026-05-04", "buy", 1000, 33, 47, 0)
	testdb.Exec(t, s, `INSERT INTO stock_recurring (id, user_id, stock_id, amount, frequency, start_date, account_id, note, is_active, last_generated, created_at, updated_at) VALUES
		('p31', 'u', 'plan31', 3000, 'monthly', '2026-01-31', 'sec', '', 1, '2026-10-28', 1, 1), ('pmoved', 'u', 'plan31', 3000, 'monthly', '2026-09-06', 'sec', '', 1, NULL, 1, 1)`)
	for i, day := range []string{"2026-09-05", "2026-10-05", "2026-11-05", "2026-12-05"} {
		testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, fee, account_id, note, created_at, recurring_plan_id, period_start_date)
			VALUES ($1, 'u', 'plan31', $2, 'buy', 50, 60, 4, 'sec', '定期定額自動', 1, 'pmoved', $2)`, fmt.Sprint("r", i), day)
	}
	testdb.Exec(t, s, `INSERT INTO recurring (id, user_id, type, amount, category_id, account_id, frequency, start_date, last_generated, created_at, updated_at) VALUES ('rent', 'u', 'expense', 700, 'food', 'cash', 'monthly', '2026-10-06', NULL, 1, 1)`)
	for i, v := range []struct {
		date, currency, account, plan string
		amount, original, twd         float64
	}{
		{"2026-12-01", "USD", "usd", "", 100, 100, 0}, {"2026-12-02", "TWD", "cash", "", 1500, 1500, 0}, {"2026-12-03", "TWD", "cash", "", 800, 800, 800}, {"2026-12-04", "USD", "usd", "", 3100, 100, 3100},
		{"2026-10-05", "TWD", "cash", "rent", 700, 700, 700}, {"2026-11-05", "TWD", "cash", "rent", 700, 700, 700}, {"2026-12-05", "TWD", "cash", "rent", 700, 700, 700},
	} {
		testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, currency, original_amount, fx_rate, twd_amount, date, category_id, account_id, note, created_at, updated_at, source_recurring_id, scheduled_date)
			VALUES ($1, 'u', 'expense', $2, $3, $4, CASE WHEN $3 = 'USD' THEN '31' ELSE '1' END, $5, $6, 'food', $7, '', 1, 1, $8, CASE WHEN $8 = '' THEN '' ELSE $6 END)`,
			fmt.Sprint("m", i), v.amount, v.currency, v.original, v.twd, v.date, v.account, v.plan)
	}
}

// 升級前的帳本裡，每一種舊錯誤都要找得到，正確的紀錄不能列出來。
func TestFindOldErrors(t *testing.T) {
	s := testdb.New(t)
	oldData(t, s)
	for _, v := range [][3]string{{"foreignbond", "00687C", "etf"}, {"active", "00980D", "etf"}, {"wrongkind", "00937B", "stock"}, {"part", "1301", "stock"}, {"rest", "1303", "stock"}} {
		testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, market, stock_type, current_price) VALUES ($1, 'u', $2, '', 'TW', $3, 40)`, v[0], v[1], v[2])
	}
	testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, fee, tax, note, linked_dividend_id, created_at) VALUES
		('gift', 'u', 'us', '2023-05-02', 'buy', 1, 0, 0, 0, '抽中', '', 1), ('orphan', 'u', 'us', '2023-05-03', 'buy', 2, 0, 0, 0, '[SYNTH] 股票股利配發', 'gone', 1),
		('c1', 'u', 'foreignbond', '2025-02-03', 'buy', 100, 30, 4, 0, '', '', 1), ('c2', 'u', 'foreignbond', '2026-02-03', 'sell', 100, 30, 4, 3, '', '', 2),
		('e1', 'u', 'active', '2025-10-01', 'buy', 300, 10, 4, 0, '', '', 1), ('e2', 'u', 'active', '2026-12-31', 'sell', 100, 10, 1, 1, '', '', 2), ('e3', 'u', 'active', '2027-01-04', 'sell', 100, 10, 1, 1, '', '', 3),
		('k1', 'u', 'wrongkind', '2025-01-02', 'buy', 100, 15, 2, 0, '', '', 1), ('k2', 'u', 'wrongkind', '2026-01-05', 'sell', 100, 15, 2, 4, '', '', 2),
		('p1', 'u', 'part', '2025-01-02', 'buy', 1234, 50, 87, 0, '', '', 1), ('p2', 'u', 'part', '2025-07-15', 'buy', 61.7, 0, 0, 0, '[SYNTH] 股票股利配發', 'dp', 2),
		('n1', 'u', 'nobuy', '2026-02-03', 'sell', 1050, 110, 164, 346, '', '', 9), -- 連同沒有買進的 50 股配股一起賣光，不是負持股
		('q1', 'u', 'rest', '2025-01-02', 'buy', 1234, 50, 87, 0, '', '', 1), ('q2', 'u', 'rest', '2025-07-15', 'buy', 61, 0, 0, 0, '[SYNTH] 股票股利配發', 'dq', 2)`)
	// 1,234 股、每千股配 50 股是 61.7 股。舊版記成 61.7 股；現在記 61 股，折付的 7 元由使用者加進現金，不算錯。
	testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares, note) VALUES
		('dp', 'u', 'part', '2025-07-15', 1234, 61.7, 'TWSE自動同步（每股$1, 每千股配50股）'), ('dq', 'u', 'rest', '2025-07-15', 1241, 61, 'TWSE自動同步（每股$1, 每千股配50股）；不滿一股的 0.7 股由公司折付現金，請依實際入帳金額調整')`)
	testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, fee, account_id, note, created_at, recurring_plan_id, period_start_date) VALUES
		('again', 'u', 'plan31', '2026-10-06', 'buy', 50, 61, 4, 'sec', '定期定額自動', 9, 'pmoved', '2026-10-06')`)
	testdb.Exec(t, s, `INSERT INTO stock_month_close_prices (symbol, year_month, close_price, close_date) VALUES ('0050', '2026-10', 61, '2026-10-30')`)
	testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, note) VALUES ('mine', 'u', 'exbuy', '2025-08-20', 10000, '自己補的')`)
	testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, currency, original_amount, fx_rate, twd_amount, date, source_recurring_id, scheduled_date, created_at) VALUES ('rent2', 'u', 'expense', 700, 'TWD', 700, '1', 700, '2026-10-06', 'rent', '2026-10-06', 2)`)
	found := testdb.OldErrors(t, s)
	t.Log("\n" + strings.Join(found, "\n"))
	for _, want := range []string{
		"收盤持股為負 確定 u 1101 2024-03-01", "配股沒有對應的買進 待確認 u 2412 2025-08-01 d3 50 股", "股利和前一天的持股不符 確定 u 2330 2025-07-15 d1 現金 10000、配股 0 現金 5000、配股 0",
		"可能把權值當成現金股利 待確認 u 2881 2025-08-15 d2", "可能重複的股利 待確認 u 2330 2025-08-20 mine", "定期定額同一期買兩次 待確認 u 0050 2026-10-06 r1 again",
		"定期定額每期價格都相同 待確認 u 0050 2026-09-05 r0 r1 r2 r3", "定期定額用了月底的價格 待確認 u 0050 2026-10-06 again", "債券 ETF 多算證交稅 確定 u 00679B 2026-05-05",
		"外幣金額沒有換算成台幣 待確認 u USD 2026-12-01 m0 金額 100、台幣金額 0 3100", "台幣金額是 0 確定 u TWD 2026-12-02 m1", "固定收支同一期入帳兩次 待確認 u  2026-10-06 m4 rent2",
		"單價 0 但對不到股利紀錄 待確認 u AAPL 2023-05-02 gift", "單價 0 但對不到股利紀錄 待確認 u AAPL 2023-05-03 orphan",
		"債券 ETF 多算證交稅 確定 u 00687C 2026-02-03 c2", "債券 ETF 多算證交稅 確定 u 00980D 2027-01-04 e3", "債券 ETF 多算證交稅 待確認 u 00937B 2026-01-05 k2",
		"股利和前一天的持股不符 確定 u 1301 2025-07-15 dp 現金 1234、配股 61.7 現金 1234、配股 61",
	} {
		n := 0
		for _, line := range found {
			if strings.HasPrefix(line, want) {
				n++
			}
		}
		if n != 1 {
			t.Errorf("「%s」找到 %d 列，應為 1 列", want, n)
		}
	}
	if len(found) != 18 {
		t.Errorf("共 %d 列，應為 18 列，多的就是誤報", len(found))
	}
}

// 自動同步與手動各記一次的股利要找得出來，手動那筆可能扣過費用、照入帳日記。條件和同步時的「可能已經手動記過」相同。
// 金額與日期各測界線的兩邊：台股 50,000 元最多扣匯費 30 元與補充保費 1,055 元，美股最多扣三成。
func TestFindDoubledDividends(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	n := 0
	var want []string
	for _, c := range []struct {
		market     string
		cash, mine float64
		date       string // 自動同步的是 2026-03-17
		found      bool
	}{
		{"TW", 50000, 50000, "2026-04-10", true}, {"TW", 50000, 49990, "2026-04-10", true}, {"TW", 50000, 48935, "2026-04-10", true},
		{"TW", 50000, 48915, "2026-04-10", true}, {"TW", 50000, 48914, "2026-04-10", false}, {"TW", 50000, 50001, "2026-04-10", true}, {"TW", 50000, 50002, "2026-04-10", false},
		{"TW", 40, 20, "2026-04-10", true}, {"TW", 40, 19, "2026-04-10", false}, // 金額很小時，至少要有一半
		{"TW", 50000, 50000, "2026-03-17", true}, {"TW", 50000, 50000, "2026-03-16", false},
		{"TW", 50000, 50000, "2026-07-15", true}, {"TW", 50000, 50000, "2026-07-16", false}, // 120 天與 121 天
		{"US", 100, 70, "2026-04-02", true}, {"US", 100, 69.98, "2026-04-02", false}, {"US", 100, 85, "2026-04-02", true},
		{"US", 100, 100.01, "2026-04-02", true}, {"US", 100, 100.02, "2026-04-02", false}, {"US", 100, 100, "2026-07-15", true},
	} {
		n++
		stock := fmt.Sprintf("D%02d", n)
		testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, market, stock_type) VALUES ($1, 'u', $1, '', $2, 'stock')`, stock, c.market)
		testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, fee, note) VALUES ($1, 'u', $1, '2025-01-02', 'buy', $2, 5, 20, '')`, stock, c.cash)
		testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, note) VALUES ($1 || '-a', 'u', $1, '2026-03-17', $2, '自動同步（每股$1）'), ($1 || '-m', 'u', $1, $3, $4, NULL)`,
			stock, c.cash, c.date, c.mine)
		if c.found {
			want = append(want, stock)
		}
	}
	// 每季配一樣多：第一、二季自動同步，各有一筆手動的重複紀錄。每筆手動的只列一次，對到前面最近的那一次。
	testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, market, stock_type) VALUES ('Q', 'u', 'Q', '', 'TW', 'stock'), ('G', 'u', 'G', '', 'TW', 'stock')`)
	testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, fee, note) VALUES ('q', 'u', 'Q', '2025-01-02', 'buy', 1000, 5, 20, ''), ('g', 'u', 'G', '2025-01-02', 'buy', 1000, 5, 20, '')`)
	testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares, note) VALUES
		('Q-1', 'u', 'Q', '2026-03-17', 5000, 0, 'TWSE自動同步（每股$5）'), ('Q-1m', 'u', 'Q', '2026-04-10', 4990, 0, ''),
		('Q-2', 'u', 'Q', '2026-06-11', 5000, 0, 'TWSE自動同步（每股$5）'), ('Q-2m', 'u', 'Q', '2026-07-09', 4990, 0, ''),
		('G-a', 'u', 'G', '2026-08-01', 0, 50, 'TWSE自動同步（每股$0, 每千股配50股）'), ('G-m', 'u', 'G', '2026-09-20', 0, 50.4, '除權')`)
	testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, note, linked_dividend_id) VALUES
		('ga', 'u', 'G', '2026-08-01', 'buy', 50, 0, '[SYNTH] 股票股利配發', 'G-a'), ('gm', 'u', 'G', '2026-09-20', 'buy', 50.4, 0, '[SYNTH] 股票股利配發', 'G-m')`)
	want = append(want, "G G-m G-a", "Q Q-1m Q-1", "Q Q-2m Q-2")
	var got []string
	for _, line := range testdb.OldErrors(t, s) {
		if rest, ok := strings.CutPrefix(line, "可能重複的股利 待確認 u "); ok {
			f := strings.Fields(rest) // 代號 日期 識別碼 金額… 和 日期 的 識別碼 只留一筆
			if f[0] == "Q" || f[0] == "G" {
				f[0] += " " + f[2] + " " + f[len(f)-2]
			}
			got = append(got, f[0])
		} else {
			t.Errorf("多列了 %s", line)
		}
	}
	slices.Sort(got)
	slices.Sort(want)
	if !slices.Equal(got, want) {
		t.Errorf("找到 %v\n應為 %v", got, want)
	}
}

// 查詢算出的「沒有買進的配股」要和程式相同。
func TestOldErrorsFindUnbookedDividends(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	r := rand.New(rand.NewPCG(54, 9))
	var want []string
	for i := range 150 {
		stock := fmt.Sprintf("S%03d", i)
		testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, market) VALUES ($1, 'u', $1, '', 'TW')`, stock)
		var trades []stocks.TradeShares
		var dividends []stocks.DividendShares
		day := func() string { return fmt.Sprintf("2025-0%d-01", 1+r.IntN(4)) }
		for n := range 1 + r.IntN(4) {
			d := stocks.DividendShares{ID: fmt.Sprintf("%s-d%d", stock, n), Date: day(), Shares: pick(r, 10.0, 10, 20, 61.7)}
			dividends = append(dividends, d)
			testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares) VALUES ($1, 'u', $2, $3, 0, $4)`, d.ID, stock, d.Date, d.Shares)
		}
		for n := range r.IntN(6) {
			v := stocks.TradeShares{Date: day(), Type: "buy", Shares: pick(r, 10.0, 10, 20, 61.7, 5), Price: pick(r, 0.0, 0, 0, 9),
				Note: pick(r, "[SYNTH] 股票股利配發", "股票股利配發 | 舊", "抽中", ""), DividendID: pick(r, "", "", "gone", dividends[0].ID)}
			trades = append(trades, v)
			testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, fee, note, linked_dividend_id, created_at) VALUES ($1, 'u', $2, $3, $4, $5, $6, 1, $7, $8, 1)`,
				fmt.Sprintf("%s-t%d", stock, n), stock, v.Date, v.Type, v.Shares, v.Price, v.Note, v.DividendID)
		}
		missing, err := stocks.UnbookedDividends(trades, dividends)
		if err != nil {
			t.Fatal(err)
		}
		for _, d := range missing {
			want = append(want, fmt.Sprintf("配股沒有對應的買進 待確認 u %s %s %s %v 股 股數和對帳單相同就不用處理", stock, d.Date, d.ID, d.Shares))
		}
	}
	got := slices.DeleteFunc(testdb.OldErrors(t, s), func(line string) bool { return !strings.HasPrefix(line, "配股沒有對應的買進") })
	slices.Sort(got)
	slices.Sort(want)
	if len(want) < 80 || !slices.Equal(got, want) {
		t.Errorf("查詢找到 %d 筆\n%s\n程式找到 %d 筆\n%s", len(got), strings.Join(got, "\n"), len(want), strings.Join(want, "\n"))
	}
}

// 用現在的規則記的帳一列都不能列出來。每檔股票在除權息日前後都有買賣，金額用整數另外算，不經過程式。
func TestFindOldErrorsHasNoFalseAlarm(t *testing.T) {
	s := testdb.New(t)
	seed(t, s, "u")
	h := newAPI(t, s)
	r := rand.New(rand.NewPCG(54, 3))
	var rows []any
	for i := range 80 {
		symbol, first := fmt.Sprint(3000+i), 1+r.IntN(3000)
		if i%8 == 0 {
			symbol = fmt.Sprintf("00%d%s", 700+i, pick(r, "B", "C", "D"))
		}
		add := func(date, kind string, shares int) {
			rows = append(rows, object{"日期": date, "類型": kind, "股票代號": symbol, "股數": shares, "成交價": "20.5", "帳戶": "元大"})
		}
		cents, per1000 := 1+r.IntN(500), pick(r, 0, 0, 50, 125)
		add("2026-01-05", "買進", first)
		add("2026-07-15", "買進", 500) // 除權息日當天的買賣不影響這次的股利
		add("2026-07-15", "賣出", 1+r.IntN(first))
		id, given := fmt.Sprint("d", i), first*per1000/1000
		note, cash := fmt.Sprintf("TWSE自動同步（每股$%d.%02d", cents/100, cents%100), first*cents/100
		if per1000 > 0 {
			note += fmt.Sprintf(", 每千股配%d股", per1000)
		}
		if note += "）"; first*per1000%1000 > 0 {
			cash += r.IntN(10) // 不滿一股折付的現金
		}
		testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, market, stock_type, current_price) VALUES ($1, 'u', $1, '', 'TW', $2, 80)`, symbol, map[bool]string{true: "etf", false: "stock"}[i%8 == 0])
		testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares, note) VALUES ($1, 'u', $2, '2026-07-15', $3, $4, $5)`, id, symbol, cash, given, note)
		if given > 0 {
			testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, note, linked_dividend_id, created_at) VALUES ($1, 'u', $2, '2026-07-15', 'buy', $3, 0, '[SYNTH] 股票股利配發', $4, 1)`, "b"+id, symbol, given, id)
		}
	}
	if got := testapi.Read[importBody](t, h.Do("u", "POST", tradesPath+"/import", rowsBody(t, rows...)), 200); got.Imported != len(rows) {
		t.Fatalf("匯入得到 %+v", got)
	}
	if found := testdb.OldErrors(t, s); len(found) != 0 {
		t.Errorf("誤報 %d 列\n%s", len(found), strings.Join(found, "\n"))
	}
}
