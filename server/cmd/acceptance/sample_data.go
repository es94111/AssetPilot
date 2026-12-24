package main

import (
	"fmt"
	"strings"
)

// sampleUsers 是每位合成使用者的交易筆數。第一位是首次設定建立的管理員，最後一位已經停用。
var sampleUsers = []int{6000, 3500, 2000, 600, 20}

// fill 用 SQL 放入使用者、帳戶與大量交易。金額與日期由編號算出，每次都相同。
func (l *lab) fill(pg *database) {
	admin := pg.query("assetpilot", "SELECT id FROM users")
	zones := []string{"", "Asia/Taipei", "America/Los_Angeles", "Asia/Taipei", "Asia/Taipei"}
	for i, count := range sampleUsers {
		id, active := fmt.Sprintf("sample-%d", i+1), 1
		if i == len(sampleUsers)-1 {
			active = 0
		}
		if i == 0 {
			id = admin
		} else {
			pg.query("assetpilot", fmt.Sprintf(`INSERT INTO users (id, email, password_hash, display_name, created_at, role, is_admin, timezone, is_active, admin_role)
				VALUES ('%s', 'sample%d@example.com', '', '合成使用者%d', '2027-01-0%d', 'user', 0, '%s', %d, '')`, id, i+1, i+1, i+1, zones[i], active))
		}
		pg.query("assetpilot", strings.NewReplacer("{u}", id, "{k}", fmt.Sprint(i+1), "{n}", fmt.Sprint(count)).Replace(sampleSQL))
	}
	pg.query("assetpilot", strings.ReplaceAll(sampleShared, "{admin}", admin))
	// 會受金額修正（fix/money-all）影響的舊資料：匯入時沒有台幣金額的支出，以及有小數的美股。
	pg.query("assetpilot", `UPDATE transactions SET twd_amount = 0 WHERE user_id = 'sample-2' AND currency = 'TWD' AND id ~ '5$';
		UPDATE stock_transactions SET shares = shares + 0.333 WHERE stock_id LIKE '%-3' AND type = 'buy'`)
}

// sampleSQL 是一位使用者的資料。{u} 是識別碼，{k} 是編號，{n} 是交易筆數。
const sampleSQL = `
INSERT INTO categories (id, user_id, name, type, sort_order, parent_id)
SELECT 'c{k}-' || n, '{u}', (ARRAY['三餐','車資','衣物','電影','房租','看診','書','雜項','月薪','獎金','利息','退款'])[n],
 CASE WHEN n > 8 THEN 'income' ELSE 'expense' END, n, CASE WHEN n = 2 THEN 'c{k}-1' ELSE '' END FROM generate_series(1, 12) n;

INSERT INTO accounts (id, user_id, name, initial_balance, currency, type, category, account_type, linked_bank_id, overseas_fee_rate, statement_closing_day, created_at, updated_at, exclude_from_total)
VALUES ('a{k}-1', '{u}', '錢包', 3000, 'TWD', 'cash', 'cash', '現金', '', 0, NULL, '2021-01-01', 1, 0),
 ('a{k}-2', '{u}', '薪轉戶', 152340.55, 'TWD', 'checking', 'bank', '銀行', '', 0, NULL, '2021-01-01', 1, 0),
 ('a{k}-3', '{u}', '美元戶', 2150.37, 'USD', 'checking', 'bank', '銀行', '', 0, NULL, '2021-06-01', 1, 0),
 ('a{k}-4', '{u}', '日圓戶', 88000, 'JPY', 'checking', 'bank', '銀行', '', 0, NULL, '2022-01-01', 1, 1),
 ('a{k}-5', '{u}', '甲卡', 0, 'TWD', 'credit', 'credit_card', '信用卡', 'a{k}-2', 1.5, 15, '2021-01-01', 1, 0),
 ('a{k}-6', '{u}', '乙卡', -1200, 'TWD', 'credit', 'credit_card', '信用卡', 'a{k}-2', 1.5, 31, '2022-03-01', 1, 0);

INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at, is_manual)
VALUES ('{u}', 'USD', '31.4275', 1, 1), ('{u}', 'JPY', '0.2136', 1, 1), ('{u}', 'EUR', '34.81', 1, 1) ON CONFLICT DO NOTHING;

INSERT INTO transactions (id, user_id, type, amount, currency, original_amount, fx_rate, date, category_id, account_id, note, created_at, updated_at, twd_amount, exclude_from_stats)
SELECT 't{k}-' || n, '{u}', CASE WHEN income THEN 'income' ELSE 'expense' END, twd, ccy, original, rate::text, to_char(now()::date - (n * 1900 / {n}), 'YYYY-MM-DD'),
 CASE WHEN income THEN 'c{k}-' || (9 + n % 4) ELSE 'c{k}-' || (1 + n % 8) END, account, CASE WHEN n % 5 = 0 THEN '合成備註 ' || n ELSE '' END,
 1600000000000 + n, 1600000000000 + n, twd, CASE WHEN n % 97 = 0 THEN 1 ELSE 0 END
FROM (SELECT n, income, ccy, rate, original, account, CASE WHEN ccy = 'TWD' THEN original ELSE round(original * rate, 2) END twd FROM (
 SELECT n, n % 11 = 0 income, CASE n % 13 WHEN 0 THEN 'USD' WHEN 1 THEN 'JPY' ELSE 'TWD' END ccy, CASE n % 13 WHEN 0 THEN 31.4275 WHEN 1 THEN 0.2136 ELSE 1 END rate,
  CASE WHEN n % 11 = 0 THEN 20000 + n % 900 ELSE 15 + (n * 7919) % 2300 + CASE WHEN n % 17 = 0 THEN 0.55 ELSE 0 END END::numeric original,
  CASE n % 13 WHEN 0 THEN 'a{k}-3' WHEN 1 THEN 'a{k}-4' ELSE 'a{k}-' || CASE WHEN n % 11 = 0 THEN 2 ELSE (ARRAY[1, 2, 5, 6, 2, 5])[1 + n % 6] END END account FROM generate_series(1, {n}) n) x) y;

INSERT INTO budgets (id, user_id, category_id, amount, period, year, month, created_at, updated_at, year_month)
SELECT 'b{k}-' || m || '-' || c, '{u}', CASE WHEN c = 0 THEN NULL ELSE 'c{k}-' || c END, 9000 + 500 * c, 'monthly', extract(year FROM d)::int, extract(month FROM d)::int, 1, 1, to_char(d, 'YYYY-MM')
FROM generate_series(0, 23) m, generate_series(0, 3) c, LATERAL (SELECT date_trunc('month', now()) - make_interval(months => m) d) x;

INSERT INTO savings_goals (id, user_id, name, target_amount, target_date, start_date, account_id, category_id, created_at, updated_at)
VALUES ('g{k}-1', '{u}', '旅行', 200000, '2028-06-30', '2025-01-01', 'a{k}-2', '', 1, 1), ('g{k}-2', '{u}', '進修', 80000, '2027-12-31', '2026-01-01', '', 'c{k}-10', 1, 1);

INSERT INTO repayment_plans (id, user_id, name, principal, annual_rate, periods, start_date, account_id, created_at, updated_at)
VALUES ('p{k}-1', '{u}', '車貸', 480000, 0.0285, 60, '2024-03-31', 'a{k}-2', 1, 1);

INSERT INTO recurring (id, user_id, type, amount, currency, fx_rate, category_id, account_id, frequency, start_date, note, is_active, last_generated, needs_attention, created_at, updated_at)
VALUES ('r{k}-1', '{u}', 'expense', 15000, 'TWD', '1', 'c{k}-5', 'a{k}-2', 'monthly', '2023-01-31', '房租', 1, to_char(now() - interval '70 days', 'YYYY-MM-DD'), 0, 1, 1),
 ('r{k}-2', '{u}', 'expense', 330, 'USD', '31.4275', 'c{k}-4', 'a{k}-5', 'monthly', '2024-02-29', '影音訂閱', 1, NULL, 0, 1, 1),
 ('r{k}-3', '{u}', 'income', 52000, 'TWD', '1', 'c{k}-9', 'a{k}-2', 'monthly', '2022-05-05', '薪水', 0, '2024-05-05', 0, 1, 1);

INSERT INTO transaction_tags (id, user_id, name, name_key, created_at, updated_at) SELECT 'tag{k}-' || n, '{u}', '標籤' || n, '標籤' || n, n, n FROM generate_series(1, 4) n;
INSERT INTO transaction_tag_links (transaction_id, tag_id, user_id, created_at) SELECT 't{k}-' || n, 'tag{k}-' || (1 + n % 4), '{u}', n FROM generate_series(3, {n}, 9) n;

INSERT INTO stocks (id, user_id, symbol, market, name, currency, account_id, created_at, updated_at, current_price, stock_type)
VALUES ('s{k}-1', '{u}', '2330', 'TW', '合成甲', 'TWD', 'a{k}-2', 1, 1, 1085, 'stock'), ('s{k}-2', '{u}', '0050', 'TW', '合成乙', 'TWD', 'a{k}-2', 1, 1, 61.35, 'etf'),
 ('s{k}-3', '{u}', 'AAPL', 'US', '合成丙', 'USD', 'a{k}-3', 1, 1, 243.17, 'stock');

INSERT INTO stock_transactions (id, user_id, stock_id, type, shares, price, fee, tax, date, created_at, day_trade, account_id, tax_auto_calculated)
SELECT 'st{k}-' || s || '-' || n, '{u}', 's{k}-' || s, CASE WHEN n % 5 = 0 THEN 'sell' ELSE 'buy' END, CASE WHEN n % 5 = 0 THEN 60 + n ELSE 100 + n * 3 END,
 round((ARRAY[600, 55, 170])[s] * (1 + n * 0.013), 2), 20 + n, CASE WHEN n % 5 = 0 THEN 30 + n ELSE 0 END, to_char(now()::date - 1500 + n * 35, 'YYYY-MM-DD'), n * 10 + s, 0,
 'a{k}-' || (ARRAY[2, 2, 3])[s], 0 FROM generate_series(1, 3) s, generate_series(1, 40) n;

INSERT INTO stock_dividends (id, user_id, stock_id, amount, shares, date, created_at, reinvest, cash_dividend, stock_dividend_shares, account_id)
SELECT 'd{k}-' || s || '-' || n, '{u}', 's{k}-' || s, 900 + n * 37.25, 300 + n * 10, to_char(now()::date - 1400 + n * 91, 'YYYY-MM-DD'), n, 0, 900 + n * 37.25, 0,
 'a{k}-' || (ARRAY[2, 2, 3])[s] FROM generate_series(1, 3) s, generate_series(1, 14) n;

INSERT INTO stock_recurring (id, user_id, stock_id, amount, frequency, freq, start_date, account_id, is_active, last_generated, created_at, updated_at, shares, price)
VALUES ('sr{k}-1', '{u}', 's{k}-2', 5000, 'monthly', 'monthly', '2025-01-31', 'a{k}-2', 1, NULL, 1, 1, 0, 0);
INSERT INTO report_schedules (id, user_id, freq, enabled, created_at, updated_at) VALUES ('rs{k}', '{u}', 'daily', 1, 1, 1);
INSERT INTO web_push_subscriptions (id, user_id, endpoint, p256dh, auth, created_at, updated_at) VALUES ('wp{k}', '{u}', 'https://fcm.googleapis.com/fcm/send/sample{k}', 'BPsample', 'sample', 1, 1);`

// sampleShared 是共用帳本：第二位擁有，第一位可編輯，第三位只能看。
const sampleShared = `
INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, is_shared, created_at, updated_at) VALUES ('ledger-1', '合成家用', 'sample-2', 'ledger-data-1', 1, 1, 1);
INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES ('ledger-1', 'sample-2', 'owner', 1), ('ledger-1', '{admin}', 'editor', 2), ('ledger-1', 'sample-3', 'viewer', 3);
INSERT INTO categories (id, user_id, name, type) VALUES ('lc-1', 'ledger-data-1', '家用', 'expense'), ('lc-2', 'ledger-data-1', '補助', 'income');
INSERT INTO accounts (id, user_id, name, initial_balance, currency, type, category, account_type, created_at, updated_at)
VALUES ('la-1', 'ledger-data-1', '家用戶', 20000, 'TWD', 'checking', 'bank', '銀行', '2024-01-01', 1);
INSERT INTO transactions (id, user_id, type, amount, currency, original_amount, date, category_id, account_id, created_at, updated_at, twd_amount)
SELECT 'lt-' || n, 'ledger-data-1', 'expense', 100 + n, 'TWD', 100 + n, to_char(now()::date - n * 2, 'YYYY-MM-DD'), 'lc-1', 'la-1', n, n, 100 + n FROM generate_series(1, 300) n;`
