-- 股票交易與股利的匯入、匯出。讀取刻意不加 ORDER BY：同名資料要取第一筆時，
-- Node 依資料庫回傳的順序決定，這裡保持相同。

-- name: StockFilesTradeKeys :many
-- 判斷重複交易用的欄位。股利的合成買進不算，條件和匯出相同。
SELECT st.date, st.type, st.shares, st.price, COALESCE(st.account_id, '')::text AS account_id, s.symbol, COALESCE(s.market, '')::text AS market
FROM stock_transactions st JOIN stocks s ON st.stock_id = s.id
WHERE st.user_id = $1 AND NOT (st.type = 'buy' AND (
  COALESCE(st.linked_dividend_id, '') <> ''
  OR COALESCE(st.note, '') LIKE '[SYNTH] 股票股利%'
  OR COALESCE(st.note, '') LIKE '股票股利配發%'
  OR COALESCE(st.note, '') LIKE '[DRIP] 股利再投資%'));

-- name: StockFilesDividendKeys :many
SELECT sd.date, COALESCE(sd.cash_dividend, 0)::numeric AS cash_dividend, COALESCE(sd.stock_dividend_shares, 0)::numeric AS stock_dividend_shares,
  s.symbol, COALESCE(s.market, '')::text AS market
FROM stock_dividends sd JOIN stocks s ON sd.stock_id = s.id WHERE sd.user_id = $1;

-- name: StockFilesStocks :many
SELECT id, symbol, COALESCE(market, '')::text AS market, name, COALESCE(stock_type, '')::text AS stock_type FROM stocks WHERE user_id = $1;

-- name: StockFilesAccounts :many
-- day_trade 是可以用於當沖的帳戶，broker 是純股票股利沒寫帳戶時可以代填的帳戶，兩者的條件不同。
SELECT id, name, (COALESCE(category = 'securities', false) OR COALESCE(account_type = '證券帳戶', false))::boolean AS day_trade,
  (COALESCE(account_type = 'securities', false) OR COALESCE(icon = 'fa-chart-line', false) OR LOWER(name) LIKE '%證券%')::boolean AS broker
FROM accounts WHERE user_id = $1;

-- name: StockFilesDayTradeDays :many
SELECT DISTINCT stock_id, date, account_id::text AS account_id FROM stock_transactions
WHERE user_id = $1 AND type = 'sell' AND day_trade = 1 AND account_id IS NOT NULL;

-- name: StockFilesTakenIDs :many
-- 交易的識別碼全站不能重複，所以刻意不限使用者。
SELECT id FROM stock_transactions WHERE id = ANY(@ids::text[]);

-- name: StockFilesInsertStocks :exec
-- 各陣列長度相同。Node 沒有寫 created_at，留空才會相同。
INSERT INTO stocks (id, user_id, symbol, market, name, shares, avg_cost, currency, account_id, created_at, updated_at, current_price, stock_type, delisted)
SELECT unnest(@ids::text[]), @user_id::text, unnest(@symbols::text[]), unnest(@markets::text[]), unnest(@names::text[]), 0, 0,
  unnest(@currencies::text[]), '', NULL, @updated_at::bigint, unnest(@prices::text[])::numeric, unnest(@stock_types::text[]), 0;

-- name: StockFilesRenameStocks :exec
UPDATE stocks SET name = n.name FROM (SELECT unnest(@ids::text[]) AS id, unnest(@names::text[]) AS name) AS n
WHERE stocks.id = n.id AND stocks.user_id = @user_id;

-- name: StockFilesInsertTrades :exec
-- 金額用文字傳入，和 Node 一樣由 PostgreSQL 轉成 NUMERIC。建立時間是空字串時存成 NULL。
INSERT INTO stock_transactions (id, user_id, stock_id, type, date, shares, price, fee, tax, account_id, note, created_at, realized_pl,
  tax_auto_calculated, day_trade, linked_dividend_id, recurring_plan_id, period_start_date)
SELECT unnest(@ids::text[]), @user_id::text, unnest(@stock_ids::text[]), unnest(@types::text[]), unnest(@dates::text[]),
  unnest(@shares::text[])::numeric, unnest(@prices::text[])::numeric, unnest(@fees::text[])::numeric, unnest(@taxes::text[])::numeric,
  unnest(@account_ids::text[]), unnest(@notes::text[]), NULLIF(unnest(@created_ats::text[]), '')::bigint, unnest(@realized_pls::text[])::numeric,
  unnest(@auto_taxes::bigint[]), unnest(@day_trades::bigint[]), '', '', '';

-- name: StockFilesLegacyStocks :many
-- 有舊版股票股利合成買進的股票，匯出前要逐檔確認配對。
SELECT DISTINCT stock_id FROM stock_transactions
WHERE user_id = $1 AND type = 'buy' AND price = 0 AND COALESCE(linked_dividend_id, '') = ''
  AND (note LIKE '[SYNTH] 股票股利%' OR note LIKE '股票股利配發%');
