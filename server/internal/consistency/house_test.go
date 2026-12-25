// Package consistency 確認同一份資料在每個頁面與 API 的數字都相同。
//
// 這裡只有測試。帳本混合了外幣、沒有匯率的幣別、共用帳本、發票拆分、手續費、轉帳、日期在未來的交易、
// 停用與不計入總資產的帳戶、賣光與下市的股票、沒有股價的股票。以後有人只改其中一處的算法，這裡就會失敗。
package consistency

import (
	"encoding/json"
	"fmt"
	"math"
	"net/http"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// book 是從某個人的角度看的一本帳。
type book struct {
	name   string
	user   string
	owner  string // 資料擁有者
	ledger string // 空字串是個人帳本
	today  string // 帳本時區的今天。伺服器的時間是台北 2026-12-23 12:00
}

// house 有兩本內容相同的帳（發票只有個人帳本有）：u 的個人帳本，以及 v 只能檢視的共用帳本，時區在洛杉磯，今天還是 22 日。
type house struct {
	t *testing.T
	s *store.Store
	a *testapp.App
}

var books = []book{
	{"個人帳本", "u", "u", "", "2026-12-23"},
	{"共用帳本", "v", "pool", "home", "2026-12-22"},
}

type noMarket struct{}

func (noMarket) RoundTrip(*http.Request) (*http.Response, error) {
	return &http.Response{StatusCode: 404, Header: http.Header{}, Body: http.NoBody}, nil
}

func newHouse(t *testing.T) house {
	t.Helper()
	t.Parallel()
	s := testdb.New(t)
	for _, id := range []string{"u", "v"} {
		testdb.User(t, s, id)
	}
	testdb.Exec(t, s, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at) VALUES ('home', '家用', 'u', 'pool', 'America/Los_Angeles', 1, 1)`)
	testdb.Exec(t, s, `INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ('home', 'u', 'owner'), ('home', 'v', 'viewer')`)
	for _, id := range []string{"u", "v"} {
		testdb.Exec(t, s, `INSERT INTO api_tokens (id, user_id, name, token_hash, token_prefix, scopes, created_at, last_used_at, expires_at, revoked_at)
			VALUES ($1, $1, $1, encode(sha256(convert_to('ap_api_' || $1, 'UTF8')), 'hex'), 'ap_api_', 'accounts:read transactions:read categories:read invoices:read', 1, 0, 0, 0)`, id)
		testdb.Exec(t, s, `INSERT INTO mcp_credentials (id, user_id, name, token_hash, created_at, last_used_at, expires_at, revoked_at, allow_create, allow_update_note)
			VALUES ('mcp-' || $1, $1, $1, encode(sha256(convert_to('ap_mcp_' || $1, 'UTF8')), 'hex'), 1, 0, 0, 0, 0, 0)`, id)
	}
	for _, b := range books {
		furnish(t, s, b.owner)
	}
	// 收盤價都已經有了，看板不必對外連線。
	testdb.Exec(t, s, `INSERT INTO stock_month_close_prices (symbol, year_month, close_price)
		SELECT s, '2026-' || lpad(m::text, 2, '0'), 90 FROM unnest(ARRAY['2330', '0050', '9999', '1101', '2002']) s, generate_series(1, 11) m`)
	return house{t, s, testapp.New(t, s, testapp.Options{HTTP: noMarket{}})}
}

// furnish 放進一本帳的資料，識別碼以擁有者開頭。
func furnish(t *testing.T, s *store.Store, owner string) {
	t.Helper()
	exec := func(sql string) {
		t.Helper()
		testdb.Exec(t, s, strings.NewReplacer("@o", "'"+owner+"'", "#", owner+"-").Replace(sql))
	}
	exec(`INSERT INTO exchange_rates (user_id, currency, rate_to_twd) VALUES (@o, 'USD', '32'), (@o, 'JPY', '0.2')`) // 泰銖與韓元沒有匯率
	exec(`INSERT INTO accounts (id, user_id, name, category, account_type, currency, initial_balance, exclude_from_total, is_active, statement_closing_day, linked_bank_id, created_at) VALUES
		('#bank', @o, '薪轉戶', 'bank', '銀行', 'TWD', 100000.5, 0, 1, NULL, NULL, '2026-01-01'),
		('#usd', @o, '美元戶', 'bank', '銀行', 'USD', 100.25, 0, 1, NULL, NULL, '2026-01-01'),
		('#thb', @o, '泰銖', 'cash', '現金', 'THB', 1000, 0, 1, NULL, NULL, '2026-01-01'),
		('#krw', @o, '空的韓元', 'cash', '現金', 'KRW', 0, 0, 1, NULL, NULL, '2026-01-01'),
		('#old', @o, '停用的帳戶', 'cash', '現金', 'TWD', 50, 0, 0, NULL, NULL, '2026-01-01'),
		('#hidden', @o, '不計入', 'bank', '銀行', 'TWD', 999, 1, 1, NULL, NULL, '2026-01-01'),
		('#card', @o, '台幣卡', 'credit_card', '信用卡', 'TWD', 0, 0, 1, 10, '#bank', '2026-01-01'),
		('#usdcard', @o, '美元卡', 'credit_card', '信用卡', 'USD', -12.34, 0, 1, 31, '#bank', '2026-01-02'),
		('#thbcard', @o, '泰銖卡', 'credit_card', '信用卡', 'THB', 0, 0, 1, 5, NULL, '2026-01-03'),
		('#oldcard', @o, '停用的卡', 'credit_card', '信用卡', 'TWD', 0, 0, 0, 20, NULL, '2026-01-04')`)
	exec(`INSERT INTO categories (id, user_id, name, type, color, parent_id) VALUES
		('#food', @o, '餐飲', 'expense', '#111111', ''), ('#lunch', @o, '午餐', 'expense', '#222222', '#food'), ('#home', @o, '家用', 'expense', '#333333', NULL),
		('#trip', @o, '旅行', 'expense', '#444444', ''), ('#hotel', @o, '飯店', 'expense', '#555555', '#trip'), ('#pay', @o, '薪水', 'income', '#666666', '')`)
	exec(`INSERT INTO transactions (id, user_id, type, amount, twd_amount, currency, original_amount, fx_rate, date, category_id, account_id, transfer_to_account_id, exclude_from_stats, is_fx_fee, linked_id, created_at) VALUES
		('#pay1', @o, 'income', 50000, 50000, 'TWD', 50000, '1', '2026-12-05', '#pay', '#bank', '', 0, 0, '', 1),
		('#mart', @o, 'expense', 1000, 1000, 'TWD', 1000, '1', '2026-12-06', '#food', '#card', '', 0, 0, '', 2),
		('#mart2', @o, 'expense', 300, 300, 'TWD', 300, '1', '2026-12-07', '#lunch', '#bank', '', 0, 0, '', 3),
		('#changed', @o, 'expense', 500, 500, 'TWD', 500, '1', '2026-12-08', '#food', '#bank', '', 0, 0, '', 4),
		('#hotel1', @o, 'expense', 3200, 3200, 'USD', 100, '32', '2026-12-12', '#hotel', '#card', '', 0, 0, '#hotelfee', 5),
		('#hotelfee', @o, 'expense', 48, 48, 'TWD', 48, '1', '2026-12-12', '#hotel', '#card', '', 0, 1, '#hotel1', 6),
		('#ramen', @o, 'expense', 200, 200, 'JPY', 1000, '0.2', '2026-12-13', '#lunch', '#usdcard', '', 0, 0, '', 7),
		('#taxi', @o, 'expense', 333, 333, 'TWD', 333, '1', '2026-12-14', '#trip', '#usdcard', '', 0, 0, '', 8),
		('#book', @o, 'expense', 640, 640, 'USD', 20, '32', '2026-12-15', NULL, '#usdcard', '', 0, 0, '', 9),
		('#market', @o, 'expense', 90, 90, 'TWD', 90, '1', '2026-12-16', '#home', '#thbcard', '', 0, 0, '', 10),
		('#secret', @o, 'expense', 7777, 7777, 'TWD', 7777, '1', '2026-12-17', '#food', '#bank', '', 1, 0, '', 11),
		('#gone', @o, 'expense', 60, 60, 'TWD', 60, '1', '2026-12-18', '#deleted', '#oldcard', '', 0, 0, '', 12),
		('#out', @o, 'transfer_out', 2000, 2000, 'TWD', 2000, '1', '2026-12-20', '', '#bank', '#card', 0, 0, '#in', 13),
		('#in', @o, 'transfer_in', 2000, 2000, 'TWD', 2000, '1', '2026-12-20', '', '#card', '#bank', 0, 0, '#out', 14),
		('#last', @o, 'expense', 1600, 1600, 'USD', 50, '32', '2026-11-20', '#hotel', '#card', '', 0, 0, '', 15),
		('#before', @o, 'expense', 700, 700, 'TWD', 700, '1', '2026-10-20', '#home', '#card', '', 0, 0, '', 16),
		('#paid', @o, 'transfer_in', 640, 640, 'USD', 20, '32', '2026-12-02', '', '#usdcard', '#usd', 0, 0, '#paidout', 17),
		('#paidout', @o, 'transfer_out', 640, 640, 'USD', 20, '32', '2026-12-02', '', '#usd', '#usdcard', 0, 0, '#paid', 18),
		('#soon', @o, 'expense', 1200, 1200, 'TWD', 1200, '1', '2026-12-28', '#home', '#bank', '', 0, 0, '', 19),
		('#next', @o, 'expense', 1500.55, 1500.55, 'TWD', 1500.55, '1', '2027-01-05', '#home', '#bank', '', 0, 0, '', 20)`)
	if owner == "u" { // 發票只有個人帳本能用，共用帳本沒有
		// 大賣場拆成餐飲 600、家用 400。午餐那筆拆成午餐 100（品項沒有分類，沿用交易的）與飯店 200。改過金額的不能拆。
		for _, v := range [][3]string{{"#mart", "1000", "1000"}, {"#mart2", "300", "300"}, {"#changed", "450", "450"}} {
			exec(fmt.Sprintf(`INSERT INTO expense_invoices (id, user_id, invoice_number, issue_date, issued_at, period, seller_name, seller_id, invoice_total, transaction_id, bound_amount, allocation_method)
				VALUES ('%s-v', @o, '%s', '2026-12-06', '2026-12-06T00:00:00Z', '11512', '店家', '1', %s, '%s', %s, 'proportional')`, v[0], v[0], v[1], v[0], v[2]))
		}
		exec(`INSERT INTO expense_invoice_items (id, user_id, invoice_id, position, name, subtotal, adjusted_subtotal, category_id) VALUES
			('#i1', @o, '#mart-v', 0, '便當', '600', '600', '#food'), ('#i2', @o, '#mart-v', 1, '衛生紙', '400', '400', '#home'),
			('#i3', @o, '#mart2-v', 0, '飯糰', '100', '100', NULL), ('#i4', @o, '#mart2-v', 1, '盥洗包', '200', '200', '#hotel'),
			('#i5', @o, '#changed-v', 0, '便當', '450', '450', '#home')`)
	}
	exec(`INSERT INTO budgets (id, user_id, category_id, amount, year_month, created_at, updated_at) VALUES
		('#b-all', @o, NULL, 45000, '2026-12', 1, 1), ('#b-food', @o, '#food', 1000, '2026-12', 1, 1), ('#b-lunch', @o, '#lunch', 299, '2026-12', 1, 1), ('#b-home', @o, '#home', 1500, '2026-12', 1, 1),
		('#b-trip', @o, '#trip', 3500, '2026-12', 1, 1), ('#b-hotel', @o, '#hotel', 9000, '2026-12', 1, 1), ('#b-gone', @o, '#deleted', 100, '2026-12', 1, 1),
		('#b-old', @o, '#trip', 100, '2026-11', 1, 1)`)
	exec(`INSERT INTO stocks (id, user_id, symbol, name, market, currency, stock_type, current_price, delisted, updated_at) VALUES
		('#2330', @o, '2330', '台積電', 'TW', 'TWD', 'stock', 101.5, 0, 1), ('#0050', @o, '0050', '賣光的', 'TW', 'TWD', 'etf', 88, 0, 1), ('#9999', @o, '9999', '沒有股價', 'TW', 'TWD', 'stock', 0, 0, 1),
		('#1101', @o, '1101', '下市的', 'TW', 'TWD', 'stock', 5, 1, 1), ('#2002', @o, '2002', '只有配股', 'TW', 'TWD', 'stock', 20, 0, 1), ('#AAPL', @o, 'AAPL', '蘋果', 'US', 'USD', 'stock', 9.5, 0, 1)`)
	exec(`INSERT INTO stock_transactions (id, user_id, stock_id, type, shares, price, fee, tax, date, created_at) VALUES
		('#s1', @o, '#2330', 'buy', 10, 60, 1, 0, '2026-01-05', 1), ('#s2', @o, '#2330', 'sell', 3, 90.5, 1, 1, '2026-08-05', 2), ('#s3', @o, '#2330', 'buy', 2, 100, 1, 0, '2027-01-04', 3),
		('#s4', @o, '#0050', 'buy', 7, 50, 1, 0, '2026-02-05', 4), ('#s5', @o, '#0050', 'sell', 7, 61.3, 1, 1, '2026-06-05', 5), ('#s6', @o, '#9999', 'buy', 5, 10, 1, 0, '2026-03-05', 6),
		('#s7', @o, '#1101', 'buy', 4, 30, 1, 0, '2026-03-05', 7), ('#s8', @o, '#AAPL', 'buy', 1.5, 8, 0.1, 0, '2026-04-05', 8), ('#s9', @o, '#AAPL', 'sell', 0.5, 9.33, 0, 0, '2026-12-01', 9)`)
	exec(`INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares, created_at) VALUES
		('#d1', @o, '#2330', '2026-07-15', 25.5, 0, 1), ('#d2', @o, '#2330', '2026-12-31', 500, 0, 2), ('#d3', @o, '#2002', '2026-05-05', 0, 6, 3), ('#d4', @o, '#AAPL', '2026-12-22', 1.27, 0, 4),
		('#d5', @o, '#AAPL', '2027-02-01', 9, 0, 5), ('#d6', @o, '#0050', '2026-03-01', 7, 0, 6), ('#d7', @o, '#2330', '2026-12-23', 3, 0, 7)`)
	// 只有前四筆會入帳。後面的分類或帳戶不能用，最後兩筆還沒到入帳日，所以還沒標示。
	exec(`INSERT INTO recurring (id, user_id, type, amount, currency, fx_rate, fx_fee, category_id, account_id, frequency, start_date, last_generated, note, is_active, needs_attention, exclude_from_stats) VALUES
		('#r-rent', @o, 'expense', 699, 'TWD', '1', 0, '#home', '#bank', 'monthly', '2026-01-27', '2026-11-27', '電信費', 1, 0, 0),
		('#r-app', @o, 'expense', 320, 'USD', '32', 5, '#trip', '#card', 'monthly', '2026-01-25', '2026-11-25', '訂閱', 1, 0, 0),
		('#r-own', @o, 'expense', 500, 'TWD', '1', 0, NULL, NULL, 'monthly', '2026-01-26', '2026-11-26', '不列入統計', 1, 0, 1),
		('#r-pay', @o, 'income', 1000, 'TWD', '1', 0, '#pay', '#bank', 'monthly', '2026-01-29', '2026-11-29', '獎金', 1, 0, 0),
		('#r-gym', @o, 'expense', 1200, 'TWD', '1', 0, '#deleted', '', 'monthly', '2026-01-28', '2026-11-28', '健身房', 1, 1, 0),
		('#r-paused', @o, 'expense', 80, 'TWD', '1', 0, '#home', '#bank', 'monthly', '2026-01-28', '2026-11-28', '停用', 0, 0, 0),
		('#r-card', @o, 'expense', 60, 'TWD', '1', 0, '#home', '#oldcard', 'monthly', '2026-01-28', '2026-11-28', '停用的卡', 1, 0, 0),
		('#r-lost', @o, 'expense', 70, 'TWD', '1', 0, '#deleted', '#bank', 'monthly', '2026-01-28', '2026-11-28', '分類剛刪掉', 1, 0, 0)`)
	exec(`INSERT INTO savings_goals (id, user_id, name, target_amount, target_date, start_date, account_id, category_id, created_at, updated_at) VALUES
		('#g-food', @o, '餐飲', 99999, '2027-12-31', '2026-12-01', '', '#food', 1, 1), ('#g-hotel', @o, '飯店', 99999, '2027-12-31', '2026-11-01', '', '#hotel', 1, 1)`)
}

// request 送出讀取的請求，並把回應讀成 T。
func get[T any](h house, b book, target string) T {
	h.t.Helper()
	var headers []string
	if b.ledger != "" {
		headers = []string{"X-Ledger-Id", b.ledger}
	}
	w := h.a.Do(b.user, "GET", target, nil, headers...)
	return read[T](h.t, target, w.Code, w.Body.Bytes())
}

// public 呼叫公開 API。
func public[T any](h house, b book, target string) T {
	h.t.Helper()
	if b.ledger != "" {
		target += map[bool]string{true: "&", false: "?"}[strings.Contains(target, "?")] + "ledgerId=" + b.ledger
	}
	w := h.a.Do("", "GET", "/api/v1"+target, nil, "Authorization", "Bearer ap_api_"+b.user)
	return read[T](h.t, target, w.Code, w.Body.Bytes())
}

// tool 呼叫 AI 工具。
func tool[T any](h house, b book, name string, args map[string]any) T {
	h.t.Helper()
	if args == nil {
		args = map[string]any{}
	}
	if b.ledger != "" {
		args["ledgerId"] = b.ledger
	}
	body := map[string]any{"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": map[string]any{"name": name, "arguments": args}}
	w := h.a.Do("", "POST", "/api/mcp", body, "Origin", "", "Authorization", "Bearer ap_mcp_"+b.user, "Accept", "application/json, text/event-stream", "Content-Type", "application/json")
	data, _, _ := strings.Cut(strings.TrimPrefix(w.Body.String(), "event: message\ndata: "), "\n")
	var reply struct {
		Result struct {
			IsError bool `json:"isError"`
			Content []struct {
				Text string `json:"text"`
			} `json:"content"`
		} `json:"result"`
	}
	if err := json.Unmarshal([]byte(data), &reply); err != nil || reply.Result.IsError || len(reply.Result.Content) != 1 {
		h.t.Fatalf("%s 得到 %d %s", name, w.Code, w.Body)
	}
	return read[T](h.t, name, 200, []byte(reply.Result.Content[0].Text))
}

func read[T any](t *testing.T, what string, status int, body []byte) (out T) {
	t.Helper()
	if err := json.Unmarshal(body, &out); err != nil || status != 200 {
		t.Fatalf("%s 得到 %d %.500s（%v）", what, status, body, err)
	}
	return out
}

// each 對每一本帳執行一次。
func (h house) each(run func(t *testing.T, h house, b book)) {
	for _, b := range books {
		h.t.Run(b.name, func(t *testing.T) { run(t, house{t, h.s, h.a}, b) })
	}
}

// same 核對金額，差 0.005 以內算相同。
func same(t *testing.T, what string, got, want float64) {
	t.Helper()
	if math.Abs(got-want) >= 0.005 {
		t.Errorf("%s 是 %v，應為 %v", what, got, want)
	}
}
