-- name: StockAPIDuePlans :many
-- 啟用中的計畫。舊版的計畫把週期和起始日存在 freq 與 next_date。Node 沒有指定順序，這裡依建立先後。
-- 舊版在修改起始日時會清空 last_generated，所以也要看已經入帳的最後一期。
SELECT r.id, COALESCE(NULLIF(r.frequency, ''), r.freq, '')::text AS frequency,
  COALESCE(NULLIF(r.start_date, ''), r.next_date, '')::text AS start_date,
  GREATEST(COALESCE(r.last_generated, ''), COALESCE((SELECT max(t.period_start_date) FROM stock_transactions t
    WHERE t.recurring_plan_id = r.id AND t.user_id = r.user_id), ''))::text AS last_generated
FROM stock_recurring r WHERE r.user_id = $1 AND r.is_active = 1 ORDER BY r.created_at, r.id;

-- name: StockAPIPlan :one
-- 處理一期需要的全部資料。查價前後各讀一次，兩次相同才可以入帳，所以每欄都不是 NULL。
SELECT r.stock_id, COALESCE(NULLIF(r.frequency, ''), r.freq, '')::text AS frequency,
  COALESCE(NULLIF(r.start_date, ''), r.next_date, '')::text AS start_date,
  GREATEST(COALESCE(r.last_generated, ''), COALESCE((SELECT max(t.period_start_date) FROM stock_transactions t
    WHERE t.recurring_plan_id = r.id AND t.user_id = r.user_id), ''))::text AS last_generated,
  COALESCE(r.amount, 0)::numeric AS amount, COALESCE(r.shares, 0)::numeric AS shares, COALESCE(r.price, 0)::numeric AS price,
  COALESCE(r.account_id, '')::text AS account_id, COALESCE(r.note, '')::text AS note,
  COALESCE(s.symbol, '')::text AS symbol, COALESCE(s.market, '')::text AS market,
  (btrim(COALESCE(r.account_id, ''), E' \t\n\r\f\v') <> '' AND NOT EXISTS (
    SELECT 1 FROM accounts a WHERE a.id = btrim(r.account_id, E' \t\n\r\f\v') AND a.user_id = r.user_id))::boolean AS account_missing
FROM stock_recurring r LEFT JOIN stocks s ON s.id = r.stock_id AND s.user_id = r.user_id
WHERE r.id = @id AND r.user_id = @user_id AND r.is_active = 1;

-- name: StockAPIPlanStops :many
-- 判斷每個計畫為什麼沒有買進。
SELECT r.id, (COALESCE(r.is_active, 0) <> 0)::boolean AS active, COALESCE(NULLIF(r.frequency, ''), r.freq, '')::text AS frequency,
  COALESCE(NULLIF(r.start_date, ''), r.next_date, '')::text AS start_date,
  GREATEST(COALESCE(r.last_generated, ''), COALESCE(b.period, ''))::text AS last_period,
  COALESCE(b.period, '')::text AS bought_period, COALESCE(b.day, '')::text AS bought_date,
  COALESCE(r.amount, 0)::numeric AS amount, COALESCE(r.shares, 0)::numeric AS shares, COALESCE(r.price, 0)::numeric AS price,
  COALESCE(s.current_price, 0)::numeric AS current_price, COALESCE(s.market, '')::text AS market,
  (btrim(COALESCE(r.account_id, '')) <> '' AND NOT EXISTS (
    SELECT 1 FROM accounts a WHERE a.id = btrim(r.account_id) AND a.user_id = r.user_id))::boolean AS account_missing
FROM stock_recurring r LEFT JOIN stocks s ON s.id = r.stock_id AND s.user_id = r.user_id
LEFT JOIN LATERAL (SELECT max(t.period_start_date) AS period, max(t.date) AS day FROM stock_transactions t
  WHERE t.recurring_plan_id = r.id AND t.user_id = r.user_id) b ON TRUE
WHERE r.user_id = $1;

-- name: StockAPILockPlan :exec
-- Node 不使用 stocks 鎖。過渡期另外鎖住這一列，Node 同時停用或修改計畫時會等這一期寫完。
SELECT 1 FROM stock_recurring WHERE id = $1 AND user_id = $2 FOR UPDATE;

-- name: StockAPIAdvancePlan :exec
UPDATE stock_recurring SET last_generated = @last_generated, updated_at = @updated_at WHERE id = @id AND user_id = @user_id;

-- name: StockAPIBoughtOn :one
-- 這個計畫在這個交易日是不是已經買過。
SELECT EXISTS (SELECT 1 FROM stock_transactions WHERE recurring_plan_id = @plan_id AND user_id = @user_id AND date = @date);

-- name: StockAPIInsertPeriod :execrows
-- 同一個計畫的同一期已經入帳時不新增，例如把起始日改掉再改回來。
INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, fee, tax, account_id, note, created_at,
  tax_auto_calculated, day_trade, linked_dividend_id, realized_pl, recurring_plan_id, period_start_date)
VALUES (@id, @user_id, @stock_id, @date, 'buy', @shares, @price, @fee, 0, @account_id, @note, @created_at,
  1, 0, '', 0, @recurring_plan_id, @period_start_date)
ON CONFLICT DO NOTHING;

-- name: StockAPITrades :many
SELECT stock_id, date, type, shares, price, fee, tax, COALESCE(note, '')::text AS note, COALESCE(linked_dividend_id, '')::text AS linked_dividend_id FROM stock_transactions WHERE user_id = $1 ORDER BY date, created_at, id;

-- name: StockAPIDividends :many
SELECT id, stock_id, date, cash_dividend, stock_dividend_shares FROM stock_dividends WHERE user_id = $1 ORDER BY date DESC;

-- name: StockAPISymbolTaken :one
SELECT EXISTS (SELECT 1 FROM stocks WHERE user_id = $1 AND market = $2 AND symbol = $3);

-- name: StockAPIInsert :exec
-- Node 沒有寫 created_at，留空才會相同。
INSERT INTO stocks (id, user_id, symbol, market, name, shares, avg_cost, currency, account_id, created_at, updated_at, current_price, stock_type, delisted)
VALUES (@id, @user_id, @symbol, @market, @name, 0, 0, @currency, '', NULL, @updated_at, 0, @stock_type, 0);

-- name: StockAPILock :one
-- 自動更新股價時不拿 stocks 鎖，所以另外鎖住這一列，改名稱才不會把剛更新的股價蓋回去。
SELECT symbol, market, stock_type FROM stocks WHERE id = $1 AND user_id = $2 FOR UPDATE;

-- name: StockAPIUpdate :exec
-- name 是空字串、current_price 是 NULL 時不改。股價以原始文字傳入，由資料庫判斷格式。
UPDATE stocks SET name = COALESCE(NULLIF(@name::text, ''), name), current_price = COALESCE(sqlc.narg(current_price)::text::numeric, current_price),
  stock_type = @stock_type, updated_at = @updated_at
WHERE id = @id AND user_id = @user_id;

-- name: StockAPIAutoTaxedSales :many
SELECT id, date, shares, price, day_trade FROM stock_transactions
WHERE user_id = $1 AND stock_id = $2 AND type = 'sell' AND COALESCE(tax_auto_calculated, 1) = 1 ORDER BY id;

-- name: StockAPISetTaxes :exec
UPDATE stock_transactions SET tax = t.tax
FROM (SELECT unnest(@ids::text[]) AS id, unnest(@taxes::numeric[]) AS tax) AS t
WHERE stock_transactions.id = t.id AND stock_transactions.user_id = @user_id;

-- name: StockAPIDeleteTrades :exec
DELETE FROM stock_transactions WHERE stock_id = $1 AND user_id = $2;

-- name: StockAPIDeleteDividends :exec
DELETE FROM stock_dividends WHERE stock_id = $1 AND user_id = $2;

-- name: StockAPIDelete :execrows
-- 這檔股票的定期定額由外鍵一併刪除。
DELETE FROM stocks WHERE id = $1 AND user_id = $2;

-- name: StockAPIDeleteUnused :execrows
-- 剛設定好、還沒到第一期的定期定額沒有交易，刪掉股票會連同計畫一起刪除，所以啟用中的要保留。
DELETE FROM stocks s WHERE s.user_id = $1
  AND NOT EXISTS (SELECT 1 FROM stock_transactions t WHERE t.stock_id = s.id AND t.user_id = s.user_id)
  AND NOT EXISTS (SELECT 1 FROM stock_dividends d WHERE d.stock_id = s.id AND d.user_id = s.user_id)
  AND NOT EXISTS (SELECT 1 FROM stock_recurring r WHERE r.stock_id = s.id AND r.user_id = s.user_id AND r.is_active = 1);

-- name: StockAPISaveSettings :exec
INSERT INTO stock_settings (user_id, fee_rate, fee_discount, fee_min_lot, fee_min_odd, sell_tax_rate_stock, sell_tax_rate_etf,
  sell_tax_rate_warrant, sell_tax_min, updated_at)
VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
ON CONFLICT (user_id) DO UPDATE SET fee_rate = excluded.fee_rate, fee_discount = excluded.fee_discount,
  fee_min_lot = excluded.fee_min_lot, fee_min_odd = excluded.fee_min_odd, sell_tax_rate_stock = excluded.sell_tax_rate_stock,
  sell_tax_rate_etf = excluded.sell_tax_rate_etf, sell_tax_rate_warrant = excluded.sell_tax_rate_warrant,
  sell_tax_min = excluded.sell_tax_min, updated_at = excluded.updated_at;

-- name: StockAPIPlanTargets :one
SELECT EXISTS (SELECT 1 FROM stocks s WHERE s.id = @stock_id::text AND s.user_id = @user_id) AS stock,
  (@account_id::text = '' OR EXISTS (SELECT 1 FROM accounts a WHERE a.id = @account_id::text AND a.user_id = @user_id))::boolean AS account;

-- name: StockAPIInsertPlan :exec
INSERT INTO stock_recurring (id, user_id, stock_id, amount, frequency, start_date, account_id, note, is_active, last_generated,
  created_at, updated_at, freq, shares, price, next_date)
VALUES (@id, @user_id, @stock_id, @amount, @frequency, @start_date, @account_id, @note, 1, NULL, @created_at, @created_at, '', 0, 0, NULL);

-- name: StockAPIUpdatePlan :exec
-- 不清空 last_generated，已經執行過的期數才不會再買一次。
UPDATE stock_recurring SET stock_id = @stock_id, amount = @amount, frequency = @frequency, start_date = @start_date,
  account_id = @account_id, note = @note, updated_at = @updated_at
WHERE id = @id AND user_id = @user_id;

-- name: StockAPIDeletePlan :exec
DELETE FROM stock_recurring WHERE id = $1 AND user_id = $2;

-- name: StockAPIPlanActive :one
SELECT is_active FROM stock_recurring WHERE id = $1 AND user_id = $2;

-- name: StockAPIPlanProgress :one
-- last_generated 是原本的進度，last_period 另外看已經入帳的最後一期。
SELECT COALESCE(NULLIF(r.frequency, ''), r.freq, '')::text AS frequency, COALESCE(NULLIF(r.start_date, ''), r.next_date, '')::text AS start_date,
  r.last_generated, GREATEST(COALESCE(r.last_generated, ''), COALESCE((SELECT max(t.period_start_date) FROM stock_transactions t
    WHERE t.recurring_plan_id = r.id AND t.user_id = r.user_id), ''))::text AS last_period
FROM stock_recurring r WHERE r.id = $1 AND r.user_id = $2;

-- name: StockAPISetPlanActive :exec
UPDATE stock_recurring SET is_active = @is_active, last_generated = sqlc.narg(last_generated), updated_at = @updated_at WHERE id = @id AND user_id = @user_id;
