-- name: CalendarTransactions :many
SELECT t.id, t.date, t.type, COALESCE(NULLIF(t.original_amount, 0), t.amount)::numeric AS amount,
       t.currency, t.note, c.name AS category_name, a.name AS account_name
  FROM transactions t
  LEFT JOIN categories c ON c.id = t.category_id AND c.user_id = t.user_id
  LEFT JOIN accounts a ON a.id = t.account_id AND a.user_id = t.user_id
 WHERE t.user_id = @user_id AND t.date >= @from_date AND t.date <= @to_date
 ORDER BY t.date, t.created_at, t.id;

-- name: CalendarDividends :many
SELECT sd.id, sd.date, sd.cash_dividend, sd.stock_dividend_shares, sd.note,
       s.symbol, s.name AS stock_name, s.currency
  FROM stock_dividends sd
  LEFT JOIN stocks s ON s.id = sd.stock_id AND s.user_id = sd.user_id
 WHERE sd.user_id = @user_id AND sd.date >= @from_date AND sd.date <= @to_date
 ORDER BY sd.date, sd.created_at, sd.id;

-- name: CalendarSchedules :many
SELECT r.id, r.type, r.frequency, r.start_date, r.last_generated, r.amount, r.fx_rate, r.note, r.currency,
       c.name AS category_name, a.name AS account_name
  FROM recurring r
  LEFT JOIN categories c ON c.id = r.category_id AND c.user_id = r.user_id
  LEFT JOIN accounts a ON a.id = r.account_id AND a.user_id = r.user_id
 WHERE r.user_id = @user_id AND r.is_active = 1
 ORDER BY r.start_date, r.id;

-- name: CalendarDailyTotals :many
-- 和儀表板的統計口徑相同，不計轉帳與「不列入統計」的交易。
SELECT t.date, t.type, COALESCE(SUM(t.amount), 0)::numeric AS total
  FROM transactions t
 WHERE t.user_id = @user_id AND t.date >= @from_date AND t.date <= @to_date
   AND t.type IN ('income', 'expense') AND COALESCE(t.exclude_from_stats, 0) = 0
 GROUP BY t.date, t.type;
