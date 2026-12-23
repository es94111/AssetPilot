-- 以下兩個查詢沒有指定先後，與 Node 相同，由 PostgreSQL 決定。
-- name: DashboardStocks :many
SELECT id, name, symbol, currency, current_price FROM stocks WHERE user_id = @user_id;

-- name: DashboardStockDividends :many
SELECT stock_id, stock_dividend_shares FROM stock_dividends WHERE user_id = @user_id;

-- name: DashboardStockTrades :many
SELECT stock_id, date, type, shares, price, fee, tax, note FROM stock_transactions
 WHERE user_id = @user_id ORDER BY date, created_at, id;

-- name: DashboardBankAccounts :many
SELECT id, initial_balance, currency FROM accounts
 WHERE user_id = @user_id AND COALESCE(exclude_from_total, 0) = 0 AND (category = 'bank' OR account_type = '銀行');

-- name: DashboardBankEntries :many
-- 一次讀出所有銀行帳戶的交易。included 是到 through_date 為止的交易，預測只用這些。
SELECT account_id::text AS account_id, type, amount, COALESCE(currency, '')::text AS currency,
       COALESCE(original_amount, 0)::numeric AS original_amount, (date <= @through_date)::boolean AS included
  FROM transactions WHERE user_id = @user_id AND account_id = ANY(@account_ids::text[]);

-- name: DashboardRecurring :many
SELECT r.id, r.type, r.amount, r.fx_fee, r.currency, r.fx_rate, r.frequency, r.start_date, r.last_generated,
       r.note, r.account_id, r.category_id, r.needs_attention, a.id AS matched_account_id, c.id AS matched_category_id
  FROM recurring r
  LEFT JOIN accounts a ON r.account_id = a.id AND a.user_id = r.user_id
  LEFT JOIN categories c ON r.category_id = c.id AND c.user_id = r.user_id
 WHERE r.user_id = @user_id AND r.is_active = 1;

-- name: DashboardTodayExpense :one
SELECT COALESCE(SUM(amount), 0)::numeric AS total FROM transactions
 WHERE user_id = @user_id AND type = 'expense' AND date = @today AND exclude_from_stats = 0;

-- name: DashboardUncategorized :one
SELECT COUNT(*) AS count, COALESCE(SUM(amount), 0)::numeric AS total FROM transactions
 WHERE user_id = @user_id AND type IN ('income', 'expense') AND date LIKE @month::text || '%'
   AND exclude_from_stats = 0 AND (category_id IS NULL OR category_id = '');

-- 對應沒有指定語系的 localeCompare，正式環境的 Node 使用 en-US。
-- 做法和 SmartassistNameRanks 相同：Go 的 x/text/collate 順序和 Node 不同，所以交給 ICU。
-- name: DashboardNameRanks :many
SELECT label::text AS name, dense_rank() OVER (ORDER BY normalize(label, NFC) COLLATE "en-US-x-icu") AS rank
  FROM unnest(@names::text[]) AS names(label);
