-- name: RecurringList :many
SELECT * FROM recurring WHERE user_id = @user_id ORDER BY start_date DESC;

-- name: RecurringActive :many
SELECT id FROM recurring WHERE user_id = @user_id AND is_active = 1 AND needs_attention = 0 ORDER BY id;

-- name: RecurringForPosting :one
-- 等鎖的時候可能剛被停用、修改或入帳，所以條件要在鎖住之後重新確認。
SELECT * FROM recurring WHERE id = @id AND user_id = @user_id AND is_active = 1 AND needs_attention = 0 FOR UPDATE;

-- name: RecurringGet :one
SELECT * FROM recurring WHERE id = @id AND user_id = @user_id FOR UPDATE;

-- name: RecurringPlaces :one
-- 空字串代表沒有指定，視為存在。
SELECT (@category_id::text = '' OR EXISTS (SELECT 1 FROM categories c WHERE c.id = @category_id::text AND c.user_id = @user_id::text))::boolean AS category,
       (@account_id::text = '' OR EXISTS (SELECT 1 FROM accounts a WHERE a.id = @account_id::text AND a.user_id = @user_id::text))::boolean AS account;

-- name: RecurringHalfPosted :many
-- Node 先寫交易、再更新 last_generated。建立時間比規則最後的更新還晚，就是還沒更新完的那一筆。
SELECT scheduled_date::text FROM transactions
 WHERE user_id = @user_id AND source_recurring_id = @id::text AND is_fx_fee = 0
   AND scheduled_date >= @from_date::text AND created_at > @updated_at::bigint;

-- name: RecurringLastPosted :one
-- 已經入帳的最後一期，沒有入帳過是空字串。
SELECT COALESCE(max(scheduled_date), '')::text FROM transactions
 WHERE user_id = @user_id AND source_recurring_id = @id::text AND is_fx_fee = 0;

-- name: RecurringFlag :exec
UPDATE recurring SET needs_attention = 1, updated_at = @now_ms::bigint WHERE id = @id;

-- name: RecurringPosted :exec
UPDATE recurring SET last_generated = @last_generated::text, updated_at = @now_ms::bigint WHERE id = @id;

-- name: RecurringTimezone :one
-- 資料擁有者是使用者時只看使用者的時區，否則看帳本的時區。
SELECT COALESCE((SELECT COALESCE(u.timezone, '') FROM users u WHERE u.id = @owner_id),
                (SELECT l.timezone FROM financial_ledgers l WHERE l.data_owner_id = @owner_id LIMIT 1), '')::text;

-- name: RecurringInsert :exec
INSERT INTO recurring (id, user_id, type, amount, currency, fx_rate, category_id, account_id, frequency, start_date, note,
                       is_active, last_generated, needs_attention, updated_at, created_at, fx_fee, exclude_from_stats)
VALUES (@id, @user_id, @type, @amount, @currency::text, @fx_rate::text, sqlc.narg(category_id), sqlc.narg(account_id),
        @frequency, @start_date::text, @note::text, 1, NULL, 0, @now_ms::bigint, NULL, @fx_fee::numeric, @exclude_from_stats::bigint);

-- name: RecurringUpdate :exec
UPDATE recurring
   SET amount = @amount, category_id = sqlc.narg(category_id), account_id = sqlc.narg(account_id), frequency = @frequency,
       start_date = @start_date::text, note = @note::text, currency = @currency::text, fx_rate = @fx_rate::text,
       fx_fee = @fx_fee::numeric, exclude_from_stats = @exclude_from_stats::bigint, last_generated = sqlc.narg(last_generated),
       needs_attention = 0, updated_at = @now_ms::bigint
 WHERE id = @id AND user_id = @user_id;

-- name: RecurringSetActive :exec
UPDATE recurring SET is_active = @is_active::bigint, last_generated = sqlc.narg(last_generated), updated_at = @now_ms::bigint WHERE id = @id AND user_id = @user_id;

-- name: RecurringDelete :exec
DELETE FROM recurring WHERE id = @id AND user_id = @user_id;
