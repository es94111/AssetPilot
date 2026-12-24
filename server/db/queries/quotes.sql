-- name: QuotesStock :one
SELECT id, symbol, name, market FROM stocks WHERE id = $1 AND user_id = $2;

-- name: QuotesTrades :many
SELECT id, date, type, shares, price FROM stock_transactions
WHERE stock_id = @stock_id AND user_id = @user_id AND date >= @from_date AND date <= @to_date
ORDER BY date, created_at, id;

-- name: QuotesHoldings :many
-- market 是空字串、ids 是空陣列時代表不限。
SELECT id, symbol, market FROM stocks
WHERE user_id = @user_id AND COALESCE(delisted, 0) = 0
  AND (@market::text = '' OR market = @market::text)
  AND (cardinality(@ids::text[]) = 0 OR id = ANY (@ids::text[]))
ORDER BY id;

-- name: QuotesLockPrices :many
SELECT id, current_price FROM stocks WHERE user_id = @user_id AND id = ANY (@ids::text[]) ORDER BY id FOR UPDATE;

-- name: QuotesSetPrices :exec
-- delisted 是 -1 時不改下市狀態。
UPDATE stocks SET current_price = p.price, updated_at = @updated_at::bigint,
  delisted = CASE WHEN p.delisted < 0 THEN stocks.delisted ELSE p.delisted END
FROM (SELECT unnest(@ids::text[]) AS id, unnest(@prices::numeric[]) AS price, unnest(@delisted::bigint[]) AS delisted) AS p
WHERE stocks.id = p.id AND stocks.user_id = @user_id;

-- name: QuotesActiveSymbols :many
SELECT DISTINCT market, symbol FROM stocks WHERE COALESCE(delisted, 0) = 0 AND symbol != '';

-- name: QuotesUpdateMarketPrices :execrows
-- 先依 id 鎖住要改的資料列，避免和其他寫入互相等待。
WITH target AS (
  SELECT s.id, p.price FROM stocks s
  JOIN (SELECT unnest(@markets::text[]) AS market, unnest(@symbols::text[]) AS symbol, unnest(@prices::numeric[]) AS price) AS p
    ON s.market = p.market AND s.symbol = p.symbol
  WHERE COALESCE(s.delisted, 0) = 0
  ORDER BY s.id FOR UPDATE OF s
)
UPDATE stocks SET current_price = target.price, updated_at = @updated_at::bigint FROM target WHERE stocks.id = target.id;

-- name: QuotesSchedule :one
SELECT stock_auto_update_enabled, stock_auto_update_interval_min, stock_auto_update_last_run FROM system_settings WHERE id = 1;

-- name: QuotesClaimRun :exec
UPDATE system_settings SET stock_auto_update_last_run = @started_at WHERE id = 1;

-- name: QuotesFinishRun :exec
UPDATE system_settings SET stock_auto_update_last_run = @started_at, stock_auto_update_last_summary = @summary WHERE id = 1;
