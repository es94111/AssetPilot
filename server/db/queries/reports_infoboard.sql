-- 滿月資訊版永遠是登入的人自己的資料。查詢的條件與排序都和 lib/fullMoonInfoBoard.ts 相同。

-- name: ReportsBoardAccounts :many
SELECT id, name, category, account_type, initial_balance, currency, exclude_from_total, created_at
  FROM accounts WHERE user_id = @user_id ORDER BY sort_order, created_at, name;

-- name: ReportsBoardEntries :many
-- 一次讀出所有帳戶的交易，每個帳戶內的先後和逐一查詢相同。
SELECT account_id::text AS account_id, date, type, amount, COALESCE(currency, '')::text AS currency,
       COALESCE(original_amount, 0)::numeric AS original_amount
  FROM transactions
 WHERE user_id = @user_id AND account_id = ANY(@account_ids::text[]) AND date <= @through_date
 ORDER BY date, created_at;

-- name: ReportsBoardCategories :many
SELECT t.date, t.amount, c.name AS cat_name, c.sort_order AS cat_sort_order,
       p.name AS cat_parent_name, p.sort_order AS cat_parent_sort_order
  FROM transactions t
  LEFT JOIN categories c ON t.category_id = c.id AND c.user_id = t.user_id
  LEFT JOIN categories p ON c.parent_id = p.id AND p.user_id = t.user_id
 WHERE t.user_id = @user_id AND t.type = @type AND t.date >= @from_date AND t.date <= @to_date
   AND COALESCE(t.exclude_from_stats, 0) = 0
 ORDER BY COALESCE(p.sort_order, c.sort_order, 9999), COALESCE(c.sort_order, 9999), c.name;

-- name: ReportsBoardStocks :many
SELECT id, symbol, market, name, current_price, currency
  FROM stocks WHERE user_id = @user_id AND COALESCE(delisted, 0) = 0 ORDER BY symbol, name;

-- name: ReportsBoardTrades :many
SELECT stock_id, date, type, shares, price, note, linked_dividend_id FROM stock_transactions
 WHERE user_id = @user_id AND date <= @through_date ORDER BY date, created_at, id;

-- name: ReportsBoardDividends :many
SELECT sd.date, sd.cash_dividend, s.currency
  FROM stock_dividends sd JOIN stocks s ON s.id = sd.stock_id AND s.user_id = sd.user_id
 WHERE sd.user_id = @user_id AND sd.date >= @from_date AND sd.date <= @to_date;

-- name: ReportsClosePrices :many
SELECT symbol, year_month, close_price FROM stock_month_close_prices
 WHERE symbol = ANY(@symbols::text[]) AND year_month = ANY(@year_months::text[]);

-- name: ReportsSaveClosePrice :exec
-- 收盤價是所有使用者共用的市場資料。同時補抓同一檔股票時，主鍵保證只有一列。
INSERT INTO stock_month_close_prices (symbol, year_month, close_price, close_date, updated_at)
VALUES (@symbol, @year_month, @close_price, @close_date::text, @updated_at::bigint)
ON CONFLICT (symbol, year_month) DO UPDATE
   SET close_price = excluded.close_price, close_date = excluded.close_date, updated_at = excluded.updated_at;
