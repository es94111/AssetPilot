-- name: StockPerfStocks :many
SELECT id, symbol, COALESCE(market, '')::text AS market FROM stocks WHERE user_id = $1;

-- name: StockPerfTrades :many
-- 期末以前的所有交易，期初的持股也要由更早的交易算出來。
SELECT stock_id, type, COALESCE(shares, 0)::numeric AS shares, COALESCE(price, 0)::numeric AS price, COALESCE(fee, 0)::numeric AS fee,
  COALESCE(tax, 0)::numeric AS tax, date, COALESCE(note, '')::text AS note, COALESCE(linked_dividend_id, '')::text AS linked_dividend_id
FROM stock_transactions WHERE user_id = $1 AND date <= $2 ORDER BY date, id;

-- name: StockPerfDividends :many
-- 舊資料的現金股利存在 amount。
SELECT stock_id, date, COALESCE(cash_dividend, amount, 0)::numeric AS cash_dividend, COALESCE(reinvest, 0)::bigint AS reinvest,
  COALESCE(reinvest_shares, 0)::numeric AS reinvest_shares, COALESCE(reinvest_price, 0)::numeric AS reinvest_price
FROM stock_dividends WHERE user_id = $1 AND date <= $2 ORDER BY date, id;
