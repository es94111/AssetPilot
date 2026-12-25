-- name: StockTradesSettings :one
SELECT fee_rate, fee_discount, fee_min_lot, fee_min_odd,
  sell_tax_rate_stock, sell_tax_rate_etf, sell_tax_rate_warrant, sell_tax_min
FROM stock_settings WHERE user_id = $1;

-- name: StockTradesStock :one
SELECT symbol, stock_type, market FROM stocks WHERE id = $1 AND user_id = $2;

-- name: StockTradesAccount :one
SELECT category, account_type FROM accounts WHERE id = $1 AND user_id = $2;

-- name: StockTradesForHoldings :many
SELECT id, stock_id, date, type, shares, price, note, linked_dividend_id FROM stock_transactions
WHERE user_id = @user_id AND stock_id = ANY(@stock_ids::text[]) ORDER BY date, id;

-- name: StockTradesDividendSharesOf :many
SELECT id, stock_id, date, stock_dividend_shares::numeric AS shares FROM stock_dividends
WHERE user_id = @user_id AND stock_id = ANY(@stock_ids::text[]) AND stock_dividend_shares > 0 ORDER BY date, id;

-- name: StockTradesDividendShares :many
SELECT id, stock_id, date, stock_dividend_shares::numeric AS shares FROM stock_dividends
WHERE user_id = @user_id AND date <= @through AND stock_dividend_shares > 0 ORDER BY date, id;

-- name: StockTradesOnDay :many
SELECT id, type, shares, day_trade, price, linked_dividend_id FROM stock_transactions
WHERE user_id = @user_id AND stock_id = @stock_id AND date = @date AND account_id = @account_id::text;

-- name: StockTradesDays :many
SELECT DISTINCT stock_id, date, COALESCE(account_id, '')::text AS account_id FROM stock_transactions
WHERE user_id = @user_id AND id = ANY(@ids::text[]);

-- name: StockTradesLegacyBuys :many
SELECT date, shares FROM stock_transactions
WHERE user_id = $1 AND stock_id = $2 AND type = 'buy' AND price = 0 AND COALESCE(linked_dividend_id, '') = ''
  AND (note LIKE '[SYNTH] 股票股利%' OR note LIKE '股票股利配發%');

-- name: StockTradesUnlinkedDividends :many
SELECT sd.date, sd.stock_dividend_shares FROM stock_dividends sd
WHERE sd.user_id = $1 AND sd.stock_id = $2 AND sd.stock_dividend_shares > 0
  AND NOT EXISTS (
    SELECT 1 FROM stock_transactions st
    WHERE st.user_id = sd.user_id AND st.stock_id = sd.stock_id
      AND st.linked_dividend_id = sd.id AND st.date = sd.date
      AND st.type = 'buy' AND st.price = 0
      AND ABS(st.shares - sd.stock_dividend_shares) < 0.001
      AND (st.note LIKE '[SYNTH] 股票股利%' OR st.note LIKE '股票股利配發%')
  );

-- name: StockTradesStocks :many
SELECT id, symbol, name, market FROM stocks WHERE user_id = $1;

-- name: StockTradesHistory :many
SELECT id, stock_id, date, type, shares, price, fee, tax, note, linked_dividend_id FROM stock_transactions
WHERE user_id = @user_id AND (@stock_id::text = '' OR stock_id = @stock_id::text)
ORDER BY date, created_at, id;

-- name: StockTradesOne :one
-- from_dividend 和 stocks.FromDividend 是同一段條件，要一起改。
SELECT st.stock_id, st.account_id, st.date, st.type, st.shares, st.price, st.day_trade, st.linked_dividend_id,
(st.type = 'buy' AND EXISTS (
  SELECT 1 FROM stock_dividends sd WHERE sd.user_id = st.user_id AND (sd.id = st.linked_dividend_id
    OR (COALESCE(st.linked_dividend_id, '') = '' AND COALESCE(st.price, 0) = 0
      AND sd.stock_id = st.stock_id AND sd.date = st.date AND sd.stock_dividend_shares > 0 AND ABS(sd.stock_dividend_shares - st.shares) < 0.001
      AND NOT EXISTS (SELECT 1 FROM stock_transactions own WHERE own.user_id = sd.user_id AND own.linked_dividend_id = sd.id AND own.type = 'buy' AND own.price = 0)))))::boolean AS from_dividend
FROM stock_transactions st WHERE st.id = $1 AND st.user_id = $2 FOR UPDATE;

-- name: StockTradesZeroPriceBuy :one
SELECT EXISTS (SELECT 1 FROM stock_transactions WHERE id = $1 AND user_id = $2 AND type = 'buy' AND price = 0);

-- name: StockTradesBooked :one
-- 帶 clientRef 重送時，看第一次有沒有存好。
SELECT EXISTS (SELECT 1 FROM stock_transactions WHERE id = $1 AND user_id = $2);

-- name: StockTradesInsert :exec
INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, fee, tax, account_id, note, created_at,
  tax_auto_calculated, day_trade, linked_dividend_id, realized_pl, recurring_plan_id, period_start_date)
VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, '', 0, '', '');

-- name: StockTradesUpdate :exec
UPDATE stock_transactions SET date = $3, type = $4, shares = $5, price = $6, fee = $7, tax = $8, account_id = $9,
  note = $10, tax_auto_calculated = $11, day_trade = $12
WHERE id = $1 AND user_id = $2;
