package dashboard

import (
	"encoding/json"
	"fmt"
	"net/http/httptest"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/transactions"
	"github.com/es94111/AssetPilot/server/internal/usersettings"
)

// homeCase 是使用者 u 的測試庫。時間都是世界標準時間，u 的時區是台北。
type homeCase struct {
	t *testing.T
	s *store.Store
}

func newHome(t *testing.T) homeCase {
	t.Helper()
	t.Parallel()
	s := testdb.New(t)
	testdb.User(t, s, "u")
	testdb.Exec(t, s, `INSERT INTO categories (id, user_id, name, type, color, parent_id) VALUES
		('food', 'u', '餐飲', 'expense', '#111111', ''), ('lunch', 'u', '午餐', 'expense', '#222222', 'food'), ('home', 'u', '居住', 'expense', '#333333', NULL), ('pay', 'u', '薪資', 'income', '#444444', NULL)`)
	testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name, category, account_type, initial_balance, currency, is_active) VALUES
		('bank', 'u', '薪轉戶', 'bank', '銀行', 1000, 'TWD', 1), ('card', 'u', '信用卡', 'credit_card', '信用卡', 0, 'TWD', 1), ('dead', 'u', '停用卡', 'credit_card', '信用卡', 0, 'TWD', 0)`)
	return homeCase{t, s}
}

// add 新增交易，每一筆是「日期 類型 金額 分類 帳戶」，沒有的寫 -。
func (h homeCase) add(lines ...string) {
	h.t.Helper()
	for i, line := range lines {
		f := strings.Fields(line)
		for n := range f {
			f[n] = strings.TrimPrefix(f[n], "-") // 日期不會以 - 開頭
		}
		testdb.Exec(h.t, h.s, `INSERT INTO transactions (id, user_id, date, type, amount, currency, original_amount, category_id, account_id, created_at)
			VALUES ($1, 'u', $2, $3, $4::text::numeric, 'TWD', $4::text::numeric, NULLIF($5, ''), $6, $7)`, fmt.Sprintf("%s-%d", line, i), f[0], f[1], f[2], f[3], f[4], i)
	}
}

func (h homeCase) budget(month string, amount float64) {
	h.t.Helper()
	testdb.Exec(h.t, h.s, `INSERT INTO budgets (id, user_id, category_id, amount, year_month, created_at, updated_at) VALUES ($1, 'u', NULL, $2, $1, 1, 1)`, month, amount)
}

func (h homeCase) raw(at, query string) *httptest.ResponseRecorder {
	h.t.Helper()
	now, err := time.Parse("2006-01-02 15:04:05", at)
	if err != nil {
		h.t.Fatal(err)
	}
	return testapi.NewAt(h.t, h.s, now, Register, usersettings.Register, transactions.Register).Do("u", "GET", "/api/home"+query, "")
}

func (h homeCase) get(at, query string) homePayload {
	h.t.Helper()
	var out homePayload
	decode(h.t, h.raw(at, query), &out)
	return out
}

func text(v any) string {
	b, err := json.Marshal(v)
	if err != nil {
		panic(err)
	}
	return string(b)
}

func same(t *testing.T, what string, got any, want string) {
	t.Helper()
	if text(got) != want {
		t.Errorf("%s\n得到 %s\n應為 %s", what, text(got), want)
	}
}

// 沒有任何資料：清單是空的而不是 null，沒有預算，版面是預設值。
func TestHomeEmpty(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testdb.User(t, s, "u")
	w := homeCase{t, s}.raw("2026-12-24 06:32:00", "")
	want := `{"today":"2026-12-24","hour":14.53,"yearMonth":"2026-12","current":true,"started":false,"daysInMonth":31,"daysLeft":8,"income":0,"expense":0,"net":0,"expenseAfterToday":0,"budget":null,` +
		`"previous":{"through":"2026-11-24","income":0,"expense":0},"daily":[` + strings.Repeat("0,", 23) + `0],"previousDaily":[` + strings.Repeat("0,", 29) + `0],"categories":[],"incomeCategories":[],"recent":[],` +
		`"upcoming":{"days":7,"expense":0,"income":0,"items":[]},"netWorth":{"total":0,"cash":0,"stocks":0,"debt":0,"unpricedStocks":0,"missingRates":[]},` +
		`"todo":{"invoices":0,"uncategorized":0,"recurring":0,"shortfall":null},"start":{"card":"start"},"layout":{"order":["recent","spending","netWorth","upcoming","heatmap","invest","goals"],"hidden":["invest","goals"]}}`
	if w.Code != 200 || w.Body.String() != want {
		t.Errorf("得到 %d %s\n應為 %s", w.Code, w.Body, want)
	}
	testapi.New(t, s, Register).Want("", "GET", "/api/home", "", 401, `{"error":"未登入"}`)
}

// 隔很久才回來的人：很久以前記過就算，不必有指定帳戶；只買賣過股票也算。別人記的不算。
func TestHomeStarted(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	for _, u := range []string{"u", "other"} {
		testdb.User(t, s, u)
	}
	h := homeCase{t, s}
	started := func() bool { return h.get("2026-12-24 04:00:00", "").Started }
	testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, date, type, amount) VALUES ('x', 'other', '2026-12-24', 'expense', 1)`)
	if started() {
		t.Error("只有別人記過，不應該算")
	}
	testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, date, type, amount) VALUES ('old', 'u', '2019-08-05', 'expense', 1)`)
	if !started() {
		t.Error("很久以前記過，應該算")
	}
	testdb.Exec(t, s, `DELETE FROM transactions WHERE user_id = 'u'`)
	testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, current_price) VALUES ('s', 'u', '2330', '台積電', 10)`)
	if started() {
		t.Error("只加了股票，還沒有買賣，不應該算")
	}
	testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, type, shares, price, date) VALUES ('b', 'u', 's', 'buy', 1, 5, '2019-01-02')`)
	if !started() {
		t.Error("買賣過股票，應該算")
	}
}

// 待確認的發票不含不處理的與全額折抵的，和發票頁的 counts.pending 相同。
func TestHomePendingInvoices(t *testing.T) {
	h := newHome(t)
	for i, v := range []string{"FALSE, NULL, FALSE", "TRUE, NULL, FALSE", "TRUE, 0, FALSE", "FALSE, NULL, TRUE", "TRUE, 120, FALSE"} { // 新的、解除過、不處理、全額折抵、支出刪掉了
		testdb.Exec(t, h.s, `INSERT INTO expense_invoices (id, user_id, invoice_number, issue_date, issued_at, period, seller_name, seller_id, invoice_total, allocation_method, auto_match_blocked, bound_amount, fully_voucher_covered)
			VALUES ($1, 'u', $1, '2026-12-01', '', '', '店', '1', 120, 'manual', `+v+")", fmt.Sprint("AB", i))
	}
	if got := h.get("2026-12-24 04:00:00", "").Todo.Invoices; got != 3 {
		t.Errorf("待確認 %d 張，應為 3", got)
	}
}

// 日期的邊界。欄位依序是今天、時間、月份、剩餘天數、每天的筆數、上個月的筆數、上期到哪一天。
func TestHomeDates(t *testing.T) {
	h := newHome(t)
	for _, c := range [][3]string{
		{"2026-11-30 16:00:00", "", `["2026-12-01",0,"2026-12",true,31,31,1,30,"2026-11-01"]`},                     // 台北剛換月，世界標準時間還在上個月
		{"2026-12-31 15:59:59", "", `["2026-12-31",23.99,"2026-12",true,31,1,31,30,"2026-11-30"]`},                 // 月底最後一秒
		{"2026-12-31 16:00:00", "", `["2027-01-01",0,"2027-01",true,31,31,1,31,"2026-12-01"]`},                     // 跨年
		{"2027-03-31 04:00:00", "", `["2027-03-31",12,"2027-03",true,31,1,31,28,"2027-02-28"]`},                    // 上個月只有 28 天
		{"2028-03-30 04:00:00", "", `["2028-03-30",12,"2028-03",true,31,2,30,29,"2028-02-29"]`},                    // 閏年
		{"2027-02-28 04:00:00", "", `["2027-02-28",12,"2027-02",true,28,1,28,31,"2027-01-28"]`},                    // 本月比較短，上期不會多算
		{"2027-03-31 04:00:00", "?yearMonth=2027-02", `["2027-03-31",12,"2027-02",false,28,0,28,31,"2027-01-31"]`}, // 過去的月份比整月
		{"2027-03-31 04:00:00", "?yearMonth=2027-04", `["2027-03-31",12,"2027-04",false,30,30,0,0,null]`},          // 未來的月份沒有上期
		{"2027-03-31 04:00:00", "?yearMonth=2027-13", `["2027-03-31",12,"2027-03",true,31,1,31,28,"2027-02-28"]`},
	} {
		p := h.get(c[0], c[1])
		var through *string
		if p.Previous != nil {
			through = &p.Previous.Through
		}
		same(t, c[0]+c[1], []any{p.Today, p.Hour, p.YearMonth, p.Current, p.DaysInMonth, p.DaysLeft, len(p.Daily), len(p.PreviousDaily), through}, c[2])
	}
}

func TestHomeAmounts(t *testing.T) {
	h := newHome(t)
	h.add("2026-12-01 expense 100 lunch bank", "2026-12-24 expense 50.5 food card", "2026-12-24 expense 7 - card", "2026-12-28 expense 1000 home bank",
		"2026-12-05 income 5000 pay bank", "2026-12-06 transfer_out 999 - bank", "2026-11-24 expense 30 food card", "2026-11-25 expense 40 lunch card", "2026-11-02 expense 4 - card", "2026-11-05 income 4000 pay bank")
	testdb.Exec(t, h.s, `INSERT INTO transactions (id, user_id, type, amount, date, exclude_from_stats) VALUES ('x', 'u', 'expense', 88888, '2026-12-02', 1)`)
	p := h.get("2026-12-24 04:00:00", "")
	same(t, "收支", []any{p.Income, p.Expense, p.Net, p.ExpenseAfterToday, p.Previous}, `[5000,1157.5,3842.5,1000,{"through":"2026-11-24","income":4000,"expense":34}]`)
	same(t, "每天", []any{p.Daily[0], p.Daily[23], len(p.Daily), p.PreviousDaily[1], p.PreviousDaily[23], p.PreviousDaily[24]}, `[100,57.5,24,4,30,40]`)
	same(t, "分類", p.Categories, `[{"categoryId":"home","name":"居住","color":"#333333","amount":1000,"previous":0},{"categoryId":"food","name":"餐飲","color":"#111111","amount":150.5,"previous":30},`+
		`{"categoryId":null,"name":"未分類","color":"#94a3b8","amount":7,"previous":4}]`)
	same(t, "收入分類", p.IncomeCategories, `[{"categoryId":"pay","name":"薪資","color":"#444444","amount":5000,"previous":4000}]`)
	same(t, "總資產", p.NetWorth, `{"total":7769.5,"cash":7901,"stocks":0,"debt":-131.5,"unpricedStocks":0,"missingRates":[]}`)
	same(t, "待辦", p.Todo, `{"invoices":0,"uncategorized":1,"recurring":0,"shortfall":null}`)

	// 只有收入的月份。
	h.add("2026-09-05 income 10 pay bank")
	p = h.get("2026-12-24 04:00:00", "?yearMonth=2026-09")
	same(t, "只有收入", []any{p.Income, p.Expense, p.Net, p.Categories, len(p.IncomeCategories), len(p.Daily), p.DaysLeft}, `[10,0,10,[],1,30,0]`)
	// 總資產不看月份，一律是現在的。
	same(t, "總資產", p.NetWorth.Total, `7779.5`)
}

// 最近交易的每一列和交易清單完全相同，只多了四個名稱。
func TestHomeRecent(t *testing.T) {
	h := newHome(t)
	h.add("2026-12-01 expense 1 lunch bank", "2026-12-02 expense 2 - -", "2026-12-03 income 3 pay bank", "2026-12-04 expense 4 food card", "2026-12-04 expense 5 food card", "2026-12-05 expense 6 lunch card", "2026-12-06 transfer_out 7 - bank")
	testdb.Exec(t, h.s, `INSERT INTO transaction_tags (id, user_id, name, name_key, created_at, updated_at) VALUES ('trip', 'u', '旅行', '旅行', 1, 1)`)
	testdb.Exec(t, h.s, `INSERT INTO transaction_tag_links (transaction_id, tag_id, user_id, created_at) SELECT id, 'trip', 'u', 1 FROM transactions WHERE amount = 6`)
	a := testapi.New(t, h.s, Register, transactions.Register)
	var home struct{ Recent []map[string]any }
	var list struct{ Data []map[string]any }
	decode(t, a.Do("u", "GET", "/api/home", ""), &home)
	decode(t, a.Do("u", "GET", "/api/transactions?includedInStats=1&limit=5", ""), &list)
	var names []any
	for _, row := range home.Recent {
		names = append(names, []any{row["amount"], row["categoryName"], row["parentCategoryName"], row["categoryColor"], row["accountName"]})
		for _, extra := range []string{"categoryName", "parentCategoryName", "categoryColor", "accountName"} {
			delete(row, extra)
		}
	}
	same(t, "名稱", names, `[[6,"午餐","餐飲","#222222","信用卡"],[5,"餐飲",null,"#111111","信用卡"],[4,"餐飲",null,"#111111","信用卡"],[3,"薪資",null,"#444444","薪轉戶"],[2,null,null,null,null]]`)
	if !reflect.DeepEqual(home.Recent, list.Data) {
		t.Errorf("得到 %s\n交易清單是 %s", text(home.Recent), text(list.Data))
	}
}

// recur 新增固定收支。
func (h homeCase) recur(id, kind string, amount float64, frequency, start, last string, more ...any) {
	h.t.Helper()
	v := map[string]any{"category_id": "home", "account_id": "bank", "note": id, "fx_fee": 0, "is_active": 1, "needs_attention": 0, "exclude_from_stats": 0}
	for i := 0; i < len(more); i += 2 {
		v[more[i].(string)] = more[i+1]
	}
	testdb.Exec(h.t, h.s, `INSERT INTO recurring (id, user_id, type, amount, currency, fx_rate, frequency, start_date, last_generated, category_id, account_id, note, fx_fee, is_active, needs_attention, exclude_from_stats, updated_at)
		VALUES ($1, 'u', $2, $3, 'TWD', '1', $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, 1)`,
		id, kind, amount, frequency, start, last, v["category_id"], v["account_id"], v["note"], v["fx_fee"], v["is_active"], v["needs_attention"], v["exclude_from_stats"])
}

func TestHomeBudgetAndUpcoming(t *testing.T) {
	h := newHome(t)
	const now = "2026-12-24 04:00:00"
	h.add("2026-12-01 expense 10000 home bank", "2026-12-02 income 20000 pay bank")
	testdb.Exec(t, h.s, `INSERT INTO budgets (id, user_id, category_id, amount, year_month, created_at, updated_at) VALUES ('f', 'u', 'food', 1, '2026-12', 1, 1)`)
	if p := h.get(now, ""); p.Budget != nil {
		t.Errorf("只有分類的預算時不應該有總預算：%+v", p.Budget)
	}
	for _, month := range []string{"2026-11", "2026-12", "2027-01"} {
		h.budget(month, 20000)
	}
	same(t, "沒有固定支出", h.get(now, "").Budget, `{"total":20000,"fixedLeft":0,"left":10000,"perDay":1250}`)

	h.recur("月付", "expense", 100, "monthly", "2025-01-27", "2026-11-27", "account_id", "card", "fx_fee", 1.5) // 手續費取整數，另外記一筆
	h.recur("已入帳", "expense", 200, "monthly", "2025-01-05", "2026-12-05")
	h.recur("每週", "expense", 10, "weekly", "2026-12-04", "2026-12-18") // 25 日，下一次是 1 月 1 日
	h.recur("今天", "expense", 1, "monthly", "2026-12-24", "", "note", "")
	h.recur("還沒補記", "expense", 2, "monthly", "2026-12-20", "", "note", "", "category_id", "", "account_id", "")
	h.recur("不列入統計", "expense", 5000, "monthly", "2026-12-30", "", "exclude_from_stats", 1)
	h.recur("獎金", "income", 300, "yearly", "2024-12-31", "2025-12-31", "category_id", "pay")
	h.recur("停用的卡", "expense", 7000, "monthly", "2026-12-25", "", "account_id", "dead")
	h.recur("停用的卡收入", "income", 5, "monthly", "2026-12-25", "", "account_id", "dead")
	h.recur("要處理", "expense", 7000, "monthly", "2026-12-25", "", "needs_attention", 1)
	h.recur("停用", "expense", 7000, "monthly", "2026-12-25", "", "is_active", 0)
	h.recur("帳戶刪除", "expense", 7000, "monthly", "2026-12-25", "", "account_id", "gone")
	h.recur("分類刪除", "expense", 7000, "monthly", "2026-12-25", "", "category_id", "gone")
	h.recur("還很久", "expense", 9, "yearly", "2027-01-31", "")
	p := h.get(now, "")
	// 102（含手續費）+ 10 + 1 + 2。
	same(t, "預算", p.Budget, `{"total":20000,"fixedLeft":115,"left":9885,"perDay":1240}`)
	var items []string
	for _, i := range p.Upcoming.Items {
		account := "沒有帳戶"
		if i.AccountName != nil {
			account = *i.AccountName
		}
		items = append(items, fmt.Sprint(i.Date[5:], " ", i.DaysAway, " ", i.Title, " ", i.Type, " ", i.Amount, " ", account))
	}
	if got := strings.Join(items, "\n"); got != `12-24 0 居住 expense 1 薪轉戶
12-25 1 停用的卡收入 income 5 停用卡
12-25 1 每週 expense 10 薪轉戶
12-27 3 月付 expense 102 信用卡
12-30 6 不列入統計 expense 5000 薪轉戶
12-31 7 獎金 income 300 薪轉戶` {
		t.Errorf("接下來 7 天\n%s", got)
	}
	same(t, "合計", []any{p.Upcoming.Days, p.Upcoming.Expense, p.Upcoming.Income, p.Todo.Recurring}, `[7,5113,305,4]`) // 停住的是要處理、停用的卡、帳戶刪除與分類刪除

	// 過去的月份沒有還沒入帳的，也不算每天。未來的月份從 1 日算起。
	same(t, "過去", h.get(now, "?yearMonth=2026-11").Budget, `{"total":20000,"fixedLeft":0,"left":20000,"perDay":null}`)
	// 1 月：102 + 200 + 每週五 5 次 50 + 1 + 2 + 9。
	same(t, "未來", h.get(now, "?yearMonth=2027-01").Budget, `{"total":20000,"fixedLeft":364,"left":19636,"perDay":630}`)

	testdb.Exec(t, h.s, `UPDATE budgets SET amount = 10115 WHERE year_month = '2026-12' AND category_id IS NULL`)
	same(t, "剛好花完", h.get(now, "").Budget, `{"total":10115,"fixedLeft":115,"left":0,"perDay":0}`)
	testdb.Exec(t, h.s, `UPDATE budgets SET amount = 9000 WHERE year_month = '2026-12' AND category_id IS NULL`)
	same(t, "超出", h.get(now, "").Budget, `{"total":9000,"fixedLeft":115,"left":-1115,"perDay":null}`)
}

// 餘額不足和儀表板的現金預測相同：30 天內第一次變成負數的那一天。
func TestHomeShortfall(t *testing.T) {
	h := newHome(t)
	h.recur("房租", "expense", 600, "weekly", "2026-12-25", "")
	same(t, "餘額不足", h.get("2026-12-24 04:00:00", "").Todo, `{"invoices":0,"uncategorized":0,"recurring":0,"shortfall":{"date":"2027-01-01","balance":-200}}`)
}

// 發票只算自己的，而且只在個人帳本。共用帳本用帳本的時區與資料，檢視者也看得到，不是成員的看不到。
func TestHomeSharedLedger(t *testing.T) {
	h := newHome(t)
	testdb.User(t, h.s, "data")
	testdb.User(t, h.s, "viewer")
	testdb.User(t, h.s, "stranger")
	testdb.Exec(t, h.s, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at) VALUES ('L', '家用', 'u', 'data', 'America/Los_Angeles', 1, 1)`)
	testdb.Exec(t, h.s, `INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ('L', 'u', 'owner'), ('L', 'viewer', 'viewer')`)
	for _, owner := range []string{"viewer", "data"} {
		testdb.Exec(t, h.s, `INSERT INTO expense_invoices (id, user_id, invoice_number, issue_date, issued_at, period, seller_name, seller_id, invoice_total, details_discount_total, allocation_method)
			VALUES ($1, $1, 'AB00000042', '2026-12-01', '', '', '店', '1', 120, '0', 'manual')`, owner)
		testdb.Exec(t, h.s, `INSERT INTO stocks (id, user_id, symbol, name, current_price) VALUES ($1, $1, '2330', '台積電', CASE $1 WHEN 'data' THEN 10 ELSE 99 END)`, owner)
		testdb.Exec(t, h.s, `INSERT INTO stock_transactions (id, user_id, stock_id, type, shares, price, date) VALUES ($1, $1, $1, 'buy', 2, 5, '2026-01-02')`, owner)
	}
	testdb.Exec(t, h.s, `INSERT INTO transactions (id, user_id, type, amount, date) VALUES ('d', 'data', 'expense', 31, '2026-12-31'), ('v', 'viewer', 'expense', 7, '2027-01-01')`)
	a := testapi.NewAt(t, h.s, time.Date(2026, 12, 31, 17, 0, 0, 0, time.UTC), Register, usersettings.Register)
	show := func(p homePayload) []any {
		return []any{p.Today, p.Hour, p.DaysLeft, p.Expense, p.NetWorth.Stocks, p.Todo.Invoices, p.Layout.Order[0]}
	}
	var home homePayload
	if w := a.Do("viewer", "PUT", "/api/user/settings/home", `{"order":["goals"],"hidden":[]}`, "X-Ledger-Id", "L"); w.Code != 200 { // 版面是自己的，檢視者也能改
		t.Fatalf("檢視者儲存版面得到 %d %s", w.Code, w.Body)
	}
	decode(t, a.Do("viewer", "GET", "/api/home", ""), &home)
	same(t, "個人帳本", show(home), `["2027-01-01",1,31,7,198,1,"goals"]`)
	home = homePayload{}
	decode(t, a.Do("viewer", "GET", "/api/home", "", "X-Ledger-Id", "L"), &home)
	same(t, "共用帳本", show(home), `["2026-12-31",9,1,31,20,0,"goals"]`)
	home = homePayload{}
	decode(t, a.Do("u", "GET", "/api/home", "", "X-Ledger-Id", "L"), &home)
	same(t, "擁有者", show(home), `["2026-12-31",9,1,31,20,0,"recent"]`)
	var trend struct{ Points []worthPoint }
	decode(t, a.Do("viewer", "GET", "/api/net-worth?months=1", "", "X-Ledger-Id", "L"), &trend)
	same(t, "走勢", trend.Points, `[{"date":"2026-12-31","total":20,"cash":0,"stocks":20,"debt":0,"complete":true}]`)
	for _, path := range []string{"/api/home", "/api/net-worth"} {
		if w := a.Do("stranger", "GET", path, "", "X-Ledger-Id", "L"); w.Code != 403 && w.Code != 404 {
			t.Errorf("不是成員的人讀取 %s 得到 %d %s", path, w.Code, w.Body)
		}
	}
}
