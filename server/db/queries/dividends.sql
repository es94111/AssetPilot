-- name: DividendsOne :one
SELECT stock_id, date, stock_dividend_shares, reinvest, reinvest_shares, reinvest_price FROM stock_dividends
WHERE id = $1 AND user_id = $2;

-- name: DividendsByIDs :many
SELECT id, stock_id, date, stock_dividend_shares FROM stock_dividends
WHERE user_id = @user_id AND id = ANY(@ids::text[]);

-- name: DividendsRecorded :many
SELECT stock_id, date, note, cash_dividend, stock_dividend_shares FROM stock_dividends WHERE user_id = $1 ORDER BY date, id;

-- name: DividendsInsert :exec
INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares, account_id, note, created_at,
  reinvest, reinvest_shares, reinvest_price, amount, shares)
VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, 0, 0);

-- name: DividendsUpdate :exec
UPDATE stock_dividends SET date = $3, cash_dividend = $4, stock_dividend_shares = $5, account_id = $6, note = $7,
  reinvest = $8, reinvest_shares = $9, reinvest_price = $10
WHERE id = $1 AND user_id = $2;

-- name: DividendsDelete :execrows
DELETE FROM stock_dividends WHERE user_id = @user_id AND id = ANY(@ids::text[]);

-- name: DividendsInsertBuy :exec
INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, fee, tax, account_id, note, created_at,
  tax_auto_calculated, linked_dividend_id, day_trade, realized_pl, recurring_plan_id, period_start_date)
VALUES ($1, $2, $3, $4, 'buy', $5, $6, 0, 0, $7, $8, $9, 1, $10, 0, 0, '', '');

-- name: DividendsDeleteBuys :execrows
DELETE FROM stock_transactions WHERE user_id = @user_id AND id = ANY(@ids::text[]);

-- name: DividendsLinkedBuys :many
SELECT id, linked_dividend_id, note, shares, price, created_at FROM stock_transactions
WHERE user_id = @user_id AND linked_dividend_id = ANY(@dividend_ids::text[]) AND type = 'buy'
ORDER BY created_at, id;

-- name: DividendsLegacyBuys :many
SELECT id, date, shares, created_at FROM stock_transactions
WHERE user_id = $1 AND stock_id = $2 AND type = 'buy' AND price = 0 AND COALESCE(linked_dividend_id, '') = ''
  AND (note LIKE '[SYNTH] 股票股利%' OR note LIKE '股票股利配發%')
ORDER BY created_at, id;

-- name: DividendsCountUnlinked :one
SELECT count(*) FROM stock_dividends sd
WHERE sd.user_id = @user_id AND sd.stock_id = @stock_id AND sd.date = @date
  AND ABS(sd.stock_dividend_shares - @shares::numeric) < 0.001
  AND NOT EXISTS (
    SELECT 1 FROM stock_transactions st
    WHERE st.user_id = sd.user_id AND st.stock_id = sd.stock_id
      AND st.linked_dividend_id = sd.id AND st.date = sd.date
      AND st.type = 'buy' AND st.price = 0
      AND ABS(st.shares - sd.stock_dividend_shares) < 0.001
      AND (st.note LIKE '[SYNTH] 股票股利%' OR st.note LIKE '股票股利配發%')
  );

-- name: DividendsLastBuyAccount :one
-- 同一天有好幾筆買進時選最後輸入的那一筆。只依日期排序的話，選到哪個帳戶會看運氣。
SELECT st.account_id::text AS account_id FROM stock_transactions st
JOIN accounts a ON a.id = st.account_id AND a.user_id = st.user_id
WHERE st.user_id = $1 AND st.stock_id = $2 AND st.type = 'buy'
  AND st.account_id IS NOT NULL AND st.account_id != ''
ORDER BY st.date DESC, st.created_at DESC NULLS LAST, st.id DESC LIMIT 1;
