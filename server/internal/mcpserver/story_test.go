package mcpserver

import (
	"fmt"
	"strings"
)

// seed 建立個人帳本（u）與共用帳本（pool）的資料。同一天、同一時間的交易沒有固定順序，所以每筆都不同。
func seed(s *site) {
	s.t.Helper()
	for _, owner := range []string{"u", "pool"} {
		p := map[string]string{"u": "", "pool": "h-"}[owner]
		s.account(owner, p+"bank", "bank", "銀行", "TWD", 100000.5, "")
		s.account(owner, p+"usd", "bank", "銀行", "USD", 0.1, "")
		s.account(owner, p+"card1", "credit_card", "信用卡", "TWD", -6000, p+"bank")
		s.account(owner, p+"card2", "credit_card", "信用卡", "USD", -99.99, p+"bank")
		s.account(owner, p+"card3", "credit_card", "信用卡", "TWD", 0, p+"bank")
		s.account(owner, p+"off", "credit_card", "信用卡", "TWD", 0, "")
		s.exec(`UPDATE accounts SET is_active = 0, exclude_from_total = 1 WHERE id = $1`, p+"off")
		s.exec(`UPDATE accounts SET created_at = '2026-01-' || lpad((row_number * 2)::text, 2, '0') FROM (SELECT id AS i, row_number() OVER (ORDER BY id) FROM accounts WHERE user_id = $1) n WHERE id = i`, owner)
		s.exec(`INSERT INTO accounts (id, user_id, name, category, account_type, currency, initial_balance, exclude_from_total, created_at) VALUES ($1, $2, '空白', '', '', '', NULL, NULL, '2026-03-01')`, p+"blank", owner)
		for i, c := range [][3]string{{"food", "expense", ""}, {"lunch", "expense", "food"}, {"work", "income", ""}, {"2026", "income", ""}} {
			parent := c[2]
			if parent != "" {
				parent = p + parent
			}
			s.exec(`INSERT INTO categories (id, user_id, name, type, color, parent_id, sort_order, is_default) VALUES ($1, $2, $3, $4, '#112233', $5, $6, 0)`, p+c[0], owner, "類"+c[0], c[1], parent, i)
		}
		s.exec(`INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at, is_manual) VALUES ($1, 'USD', '31.12345678', 1, 0), ($1, 'JPY', '0.2131', 1, 0)`, owner)
		for i := range 45 {
			kind, category := []string{"expense", "income", "expense"}[i%3], []string{"lunch", "work", "food"}[i%3]
			s.exec(`INSERT INTO transactions (id, user_id, type, amount, currency, original_amount, twd_amount, fx_rate, date, category_id, account_id, note, exclude_from_stats, created_at, updated_at)
				VALUES ($1, $2, $3, $4, 'TWD', $4, $4, '1', ('2026-10-01'::date + $5::int)::text, $6, $7, $8, $9, $10, $10)`,
				fmt.Sprintf("%stx%02d", p, i), owner, kind, float64(i)*1.25, i*2, p+category, p+"bank", fmt.Sprintf("第 %d 筆 Coffee 100%%_\\ <b>&\u2028\"x\"", i), i%7/6, 1000+i)
		}
		s.exec(`INSERT INTO transactions (id, user_id, type, amount, currency, date, category_id, account_id, note, created_at, updated_at)
			VALUES ($1, $2, 'expense', 0.0000001, NULL, '2027-01-02', NULL, NULL, NULL, 1, 1), ($3, $2, 'expense', 12345678901.5, '', '2027-01-03', 'gone', '', '', 1, 1)`, p+"tx-null", owner, p+"tx-gone")
		s.exec(`INSERT INTO transactions (id, user_id, type, amount, currency, original_amount, twd_amount, date, account_id, note, is_fx_fee, linked_id, created_at, updated_at)
			VALUES ($1, $2, 'expense', 3, 'TWD', 3, 3, '2026-09-01', $3, '國外刷卡手續費', 1, 'x', 1, 1)`, p+"fee", owner, p+"card1")
		s.exec(`INSERT INTO budgets (id, user_id, category_id, amount, year_month, created_at, updated_at) VALUES ($1 || 'b1', $2, NULL, 5000.5, '2026-10', 1, 1),
			($1 || 'b2', $2, $1 || 'food', 300, '2026-11', 1, 1), ($1 || 'b3', $2, $1 || 'lunch', 1, '2026-12', 1, 1)`, p, owner)
		s.exec(`INSERT INTO recurring (id, user_id, type, amount, currency, category_id, account_id, frequency, start_date, note, is_active, created_at) VALUES
			($1 || 'r1', $2, 'expense', 99.5, 'USD', $1 || 'food', $1 || 'usd', 'monthly', '2026-01-31', '訂閱', 1, 1), ($1 || 'r2', $2, 'income', 1, NULL, NULL, NULL, 'yearly', NULL, NULL, 0, 1)`, p, owner)
		s.exec(`INSERT INTO stocks (id, user_id, symbol, market, name, currency, current_price, created_at, updated_at) VALUES
			($1 || 's1', $2, '2330', 'TW', '台積電', 'TWD', 1050.5, 1, 1), ($1 || 's2', $2, 'AAPL', 'US', 'Apple', 'USD', 230.123, 2, 2), ($1 || 's3', $2, '0050', 'TW', '元大台灣50', 'TWD', 0, 3, 3)`, p, owner)
		s.exec(`INSERT INTO stock_transactions (id, user_id, stock_id, type, shares, price, fee, tax, date, note, day_trade, created_at) VALUES
			($1 || 'st1', $2, $1 || 's1', 'buy', 1000, 500.25, 712, 0, '2025-05-01', '', 0, 1), ($1 || 'st2', $2, $1 || 's1', 'sell', 300, 900, 384, 810, '2025-12-30', '去年', 0, 2),
			($1 || 'st3', $2, $1 || 's1', 'sell', 1, 1000.5, NULL, NULL, '2026-06-02', NULL, 1, 3), ($1 || 'st4', $2, $1 || 's2', 'buy', 10.12345, 180.55, 1.5, 0, '2026-02-01', '', 0, 4),
			($1 || 'st5', $2, $1 || 's2', 'sell', 0.12345, 150, 0, 0, '2026-03-01', '', 0, 5), ($1 || 'st6', $2, $1 || 's3', 'buy', 7, 0.1, 0, 0, '2026-04-01', '', 0, 6), ($1 || 'st7', $2, $1 || 's3', 'buy', 1, 1, 0, 0, '2026-04-02', '', 0, 7)`, p, owner)
		s.exec(`INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares, reinvest, reinvest_shares, reinvest_price, note, created_at) VALUES
			($1 || 'd1', $2, $1 || 's1', '2026-07-01', 3500.5, 0, 0, 0, 0, '', 1), ($1 || 'd2', $2, $1 || 's2', '2026-08-01', 12.34, 0.5, 1, 0.05, 230, '再投資', 2), ($1 || 'd3', $2, $1 || 's3', '2026-09-01', NULL, NULL, 0, NULL, NULL, NULL, 3)`, p, owner)
		s.exec(`INSERT INTO stock_recurring (id, user_id, stock_id, amount, frequency, start_date, note, is_active, created_at) VALUES
			($1 || 'sr1', $2, $1 || 's3', 3000, 'monthly', '2026-01-06', '定期定額', 1, 1), ($1 || 'sr2', $2, $1 || 's1', NULL, 'weekly', '2026-02-06', NULL, 0, 2)`, p, owner)
	}
	s.exec(`INSERT INTO webhook_subscriptions (id, user_id, url, secret_encrypted, secret_prefix, events, active, created_at, updated_at)
		VALUES ('hook-u', 'u', 'https://hook.example.test', 'x', 'whsec_', 'transaction.created transaction.updated', 1, 1, 1), ('hook-h', 'pool', 'https://hook.example.test', 'x', 'whsec_', 'transaction.created transaction.updated', 1, 1, 1)`)
}

var readTools = []string{
	"list_ledgers", "list_transactions", "get_transactions_summary", "list_accounts", "list_categories", "list_budgets", "list_recurring", "list_stock_holdings",
	"list_stock_transactions", "list_stock_dividends", "list_stock_recurring", "get_stock_realized_pl", "list_credit_card_repayments",
}

func reads(s *story) {
	for _, name := range readTools {
		s.call("read", name, nil)
		s.call("u", name, obj{"ledgerId": " shared "})
		s.call("viewer", name, obj{"ledgerId": "shared"})
		s.call("other", name, obj{"ledgerId": "shared"})
		s.call("other", name, obj{"ledgerId": "personal:u"})
		s.call("viewer", name, obj{"ledgerId": ""})
		for _, p := range []obj{{"page": 2, "pageSize": 2}, {"page": 99}, {"pageSize": 200}, {"pageSize": 201}, {"page": 9007199254740991, "pageSize": 200}, {"pageSize": 1, "ledgerId": "nope"}, {"pageSize": 500, "ledgerId": "nope"}} {
			s.call("read", name, p)
		}
	}
	for _, args := range []obj{
		{"type": "expense", "pageSize": 200}, {"type": "transfer_in"}, {"dateFrom": "2026-11-01", "dateTo": "2026-11-20"}, {"dateFrom": "", "dateTo": "x"}, {"categoryId": "food"}, {"categoryId": "nope"},
		{"accountId": "bank", "pageSize": 3}, {"keyword": "coffee", "pageSize": 2}, {"keyword": "100%_"}, {"keyword": "_"}, {"keyword": `\`}, {"keyword": "第 1"}, {"keyword": "' OR 1=1 --"}, {"excludeTransfer": true, "pageSize": 1}, {"excludeTransfer": false, "pageSize": 1},
	} {
		s.call("read", "list_transactions", args)
	}
	for _, args := range []obj{
		{"type": "income", "from": "2026-10-01", "to": "2026-12-31"}, {"type": "expense", "from": "2026-10-01", "to": "2026-12-31"}, {"from": "2026-12-01", "to": "2026-01-01"}, {"from": "2026-11-05"}, {"to": "2026-11-05"},
		{"from": "x", "to": "y"}, {"from": "2020-01-01", "to": "2030-01-01"}, {"type": "income", "ledgerId": "shared", "from": "2026-01-01"},
	} {
		s.call("read", "get_transactions_summary", args)
	}
	for _, month := range []string{"2026-11", "2026-13", ""} {
		s.call("read", "list_budgets", obj{"yearMonth": month})
	}
	for _, name := range []string{"list_stock_transactions", "list_stock_dividends", "get_stock_realized_pl"} {
		for _, args := range []obj{{"stockId": "s1"}, {"stockId": "h-s1"}, {"dateFrom": "2026-01-01"}, {"dateTo": "2026-05-31", "stockId": "s2"}} {
			s.call("read", name, args)
		}
	}
	s.call("read", "list_stock_transactions", obj{"type": "sell"})
	for _, args := range repayments {
		s.call("read", "get_credit_card_repayment_preview", args)
	}
	s.call("viewer", "get_credit_card_repayment_preview", obj{"fromAccountId": "h-bank", "totalAmount": 100, "ledgerId": "shared"})
}

var repayments = []obj{
	{"fromAccountId": "bank", "totalAmount": 0}, {"fromAccountId": "bank", "totalAmount": -5}, {"fromAccountId": "bank", "totalAmount": 1.5}, {"fromAccountId": "bank", "totalAmount": "abc"}, {"fromAccountId": "bank", "totalAmount": ""},
	{"fromAccountId": "nope", "totalAmount": 1.5}, {"fromAccountId": "nope", "totalAmount": 100}, {"fromAccountId": "h-bank", "totalAmount": 100}, {"fromAccountId": "card1", "totalAmount": 100}, {"fromAccountId": "usd", "totalAmount": 100},
	{"fromAccountId": "bank", "totalAmount": 1}, {"fromAccountId": "", "totalAmount": 100}, {"fromAccountId": "bank", "totalAmount": "0x10"}, {"fromAccountId": "bank", "totalAmount": " 500 "}, {"fromAccountId": "bank", "totalAmount": 9112}, {"fromAccountId": "bank", "totalAmount": 20000},
}

func writes(s *story) {
	good := obj{"type": "expense", "amount": 120.5, "accountId": "bank", "categoryId": "lunch", "date": "2026-08-01", "note": "午餐 <&>\u2028"}
	with := func(change obj) obj {
		out := obj{}
		for k, v := range good {
			out[k] = v
		}
		for k, v := range change {
			if v == nil {
				delete(out, k)
			} else {
				out[k] = v
			}
		}
		return out
	}
	day := 0
	for _, change := range []obj{
		{}, {"type": "income", "categoryId": "work"}, {"amount": "99.995"}, {"amount": " 1e3 "}, {"amount": "0x10"}, {"amount": 0.004}, {"categoryId": "nope"}, {"categoryId": "h-food"}, {"categoryId": "work"}, {"categoryId": nil, "note": nil}, {"categoryId": ""},
		{"currency": "usd"}, {"currency": "USD", "fxRate": 30.123456789}, {"currency": "USD", "accountId": "card1"}, {"currency": "USD", "accountId": "card1", "type": "income"}, {"currency": "JPY", "accountId": "card2", "amount": 1000}, {"currency": "xx"}, {"currency": ""}, {"currency": "EUR"},
		{"currency": "TWD", "fxRate": 5}, {"fxRate": 0}, {"accountId": "off", "type": "income"}, {"ledgerId": "shared", "accountId": "h-bank", "categoryId": "h-lunch"},
	} {
		day++
		change["date"] = fmt.Sprintf("2026-07-%02d", day)
		s.call("u", "create_transaction", with(change))
	}
	for _, date := range []string{"20260601", "2026/6/2", " 2026-06-03 ", " ", "2026-02-30", "x", "0099-01-01"} {
		s.call("u", "create_transaction", with(obj{"date": date}))
	}
	for _, change := range []obj{
		{"type": nil}, {"type": "EXPENSE", "amount": 0}, {"amount": nil}, {"amount": 0, "date": "x"}, {"amount": -1}, {"amount": "abc"}, {"amount": "Infinity"}, {"date": "x", "accountId": "nope"}, {"accountId": "nope"}, {"accountId": "h-bank"}, {"accountId": nil}, {"accountId": ""},
		{"accountId": "off", "categoryId": "nope"}, {"currency": "USD", "fxRate": 0}, {"currency": "USD", "fxRate": -1}, {"ledgerId": "shared"}, {"ledgerId": "nope", "type": nil},
		{"type": "transfer"}, {"type": "transfer", "fromAccountId": "bank"}, {"type": "transfer", "fromAccountId": "bank", "toAccountId": "bank"}, {"type": "transfer", "fromAccountId": "bank", "toAccountId": "nope"}, {"type": "transfer", "fromAccountId": "bank", "toAccountId": "h-bank"}, {"type": "transfer", "fromAccountId": "bank", "toAccountId": "usd"},
	} {
		s.call("u", "create_transaction", with(change))
	}
	s.call("u", "create_transaction", with(obj{"type": "transfer", "fromAccountId": "bank", "toAccountId": "card3", "date": "2026-05-01", "note": nil, "currency": "USD"}))
	s.call("u", "create_transaction", with(obj{"type": "transfer", "fromAccountId": "usd", "toAccountId": "card2", "date": "2026-05-02", "amount": "12.34"}))
	s.call("u", "create_transaction", obj{"type": "income", "amount": 5, "accountId": "bank"})                         // 台北時間的今天
	s.call("u", "create_transaction", obj{"type": "income", "amount": 5, "accountId": "h-bank", "ledgerId": "shared"}) // 帳本時區已經是隔天
	s.call("other", "create_transaction", obj{"type": "income", "amount": 5})                                          // 沒有帳戶
	s.sql(`INSERT INTO accounts (id, user_id, name, category, created_at) VALUES ('only', 'other', '唯一', 'cash', '2026-01-01')`)
	s.call("other", "create_transaction", obj{"type": "income", "amount": 5})

	// 冪等鍵依憑證與帳本分開，重送時不看內容。
	keyed := with(obj{"idempotencyKey": "k", "date": "2026-04-01"})
	for _, token := range []string{"u", "u", "create"} {
		s.call(token, "create_transaction", keyed)
	}
	s.call("u", "create_transaction", with(obj{"idempotencyKey": "k", "type": "bad", "amount": 0}))
	s.call("u", "create_transaction", with(obj{"idempotencyKey": "k", "ledgerId": "shared", "accountId": "h-bank", "date": "2026-04-02"}))
	s.call("u", "create_transaction", with(obj{"idempotencyKey": "k2", "type": "bad"}))
	s.call("u", "create_transaction", with(obj{"idempotencyKey": "k2", "type": "transfer", "fromAccountId": "bank", "toAccountId": "card1", "date": "2026-04-03"}))
	s.call("u", "create_credit_card_repayment", obj{"fromAccountId": "bank", "totalAmount": 5, "idempotencyKey": "k2"})
	s.sql(`UPDATE mcp_transaction_idempotency SET expires_at = 5 WHERE idempotency_key = 'k'`)
	s.call("u", "create_transaction", with(obj{"idempotencyKey": "k", "date": "2026-04-04"})) // 過期後是新的一筆
	s.call("u", "create_transaction", with(obj{"idempotencyKey": "k", "date": "2026-04-05"})) // 再重送會拿到新的結果
	s.sql(`UPDATE mcp_transaction_idempotency SET expires_at = 5 WHERE idempotency_key = 'k2'`)
	for range 2 {
		s.call("u", "create_credit_card_repayment", obj{"fromAccountId": "bank", "totalAmount": 6, "idempotencyKey": "k2"})
	}

	for _, args := range repayments {
		s.call("u", "create_credit_card_repayment", args)
	}
	s.call("u", "create_credit_card_repayment", obj{"fromAccountId": "h-bank", "totalAmount": 100, "ledgerId": "shared", "idempotencyKey": "pay"})
	s.call("u", "create_credit_card_repayment", obj{"fromAccountId": "h-bank", "totalAmount": 0, "ledgerId": "shared", "idempotencyKey": "pay"})
	s.call("u", "create_credit_card_repayment", obj{"fromAccountId": "h-bank", "totalAmount": 100, "ledgerId": "shared", "date": "2026/7/1"})
	s.call("u", "create_credit_card_repayment", obj{"fromAccountId": "h-bank", "totalAmount": 100, "ledgerId": "shared", "date": "x"})
	s.sql(`UPDATE transactions SET original_amount = original_amount + 1 WHERE id = (SELECT id FROM transactions WHERE user_id = 'pool' AND date = '2026-07-01' AND type = 'transfer_out' ORDER BY amount LIMIT 1)`)
	s.sql(`DELETE FROM transactions WHERE id = (SELECT id FROM transactions WHERE user_id = 'pool' AND date = '' AND type = 'transfer_in' ORDER BY amount LIMIT 1)`)
	s.sql(`UPDATE accounts SET name = '改名' WHERE id = 'h-bank'`)
	for _, args := range []obj{nil, {"ledgerId": "shared"}, {"ledgerId": "shared", "dateFrom": "2026-07-01", "dateTo": "2026-07-01"}, {"ledgerId": "shared", "pageSize": 1, "page": 2}, {"ledgerId": "shared", "dateTo": "2026-01-01"}} {
		s.call("read", "list_credit_card_repayments", args)
	}

	for _, args := range []obj{
		{"transactionId": "tx01", "note": "新的備註"}, {"transactionId": "tx01", "note": ""}, {"transactionId": "tx01", "note": strings.Repeat("字", 200)}, {"transactionId": "tx01", "note": strings.Repeat("字", 201)},
		{"transactionId": "tx01", "note": strings.Repeat("😀", 100)}, {"transactionId": "tx01", "note": strings.Repeat("😀", 101)}, {"transactionId": "nope", "note": strings.Repeat("字", 201)}, {"transactionId": "fee", "note": "x"}, {"transactionId": "h-tx01", "note": "x"},
		{"transactionId": "bank", "note": "x"}, {"transactionId": "", "note": "x"}, {"transactionId": "h-tx01", "note": "共用", "ledgerId": "shared"}, {"transactionId": "tx01", "note": "夾帶", "amount": 1, "date": "2020-01-01"}, {"transactionId": "tx-gone", "note": "x"},
	} {
		s.call("u", "update_transaction_note", args)
	}
}

// access 確認權限不足、撤銷與移出帳本後的回應，以及 POST 以外的方法。
func access(s *story) {
	write := obj{"type": "income", "amount": 1, "accountId": "h-bank", "ledgerId": "shared"}
	pay := obj{"fromAccountId": "h-bank", "totalAmount": 1000, "ledgerId": "shared"}
	note := obj{"transactionId": "h-tx02", "note": "x", "ledgerId": "shared"}
	for _, token := range []string{"viewer", "other", "read", "create", "note"} {
		s.call(token, "create_transaction", write)
		s.call(token, "create_credit_card_repayment", pay)
		s.call(token, "update_transaction_note", note)
	}
	list := `{"jsonrpc":"2.0","id":1,"method":"tools/list"}`
	for _, token := range []string{"read", "create", "note", "u"} {
		s.send("POST", list, headers(token))
	}
	for _, authorization := range []string{"", "Bearer", "Bearer ", "bearer  ap_mcp_read ", "Basic ap_mcp_read", "Bearer ap_mcp_read, Bearer ap_mcp_read", "Bearer nope", "Bearer ap_mcp_oauth_access_nope", "ap_mcp_read"} {
		h := headers("")
		if authorization != "" {
			h["Authorization"] = authorization
		}
		s.send("POST", list, h)
	}
	for _, origin := range []string{appURL, "https://evil.example.test", "null", ""} {
		h := headers("read")
		h["Origin"] = origin
		for _, method := range []string{"GET", "DELETE", "OPTIONS", "POST"} {
			s.send(method, list, h)
		}
		delete(h, "Authorization")
		s.send("GET", "", h)
		s.send("POST", list, h)
	}
	s.send("POST", `[`+list+`,{"jsonrpc":"2.0","id":2,"method":"ping"}]`, headers("read"))
	s.send("POST", `{"jsonrpc":"2.0","method":"notifications/initialized"}`, headers("read"))
	s.send("POST", `x`, headers("read"))

	// 移出帳本後，連先前的冪等結果也不能再讀回。
	keyed := obj{"type": "income", "amount": 1, "accountId": "h-bank", "ledgerId": "shared", "idempotencyKey": "gone"}
	s.call("u", "create_transaction", keyed)
	s.sql(`UPDATE ledger_members SET role = 'viewer' WHERE user_id = 'u' AND ledger_id = 'shared'`)
	s.call("u", "create_transaction", keyed)
	s.call("u", "list_accounts", obj{"ledgerId": "shared", "pageSize": 1})
	s.sql(`DELETE FROM ledger_members WHERE user_id = 'u' AND ledger_id = 'shared'`)
	s.call("u", "create_transaction", keyed)
	s.call("u", "list_accounts", obj{"ledgerId": "shared"})
	s.call("u", "list_ledgers", nil)
	s.sql(`UPDATE mcp_credentials SET revoked_at = 5 WHERE id = 'cred-u'`)
	s.call("u", "list_ledgers", nil)
	s.sql(`UPDATE mcp_credentials SET expires_at = 5 WHERE id = 'cred-create'`)
	s.call("create", "list_ledgers", nil)
	s.sql(`UPDATE users SET is_active = 0 WHERE id = 'viewer'`)
	s.call("viewer", "list_ledgers", nil)
	s.sql(`UPDATE mcp_credentials SET allow_create = 1 WHERE id = 'cred-read'`)
	s.send("POST", list, headers("read"))
}
