-- name: RecurringList :many
SELECT * FROM recurring WHERE user_id = @user_id ORDER BY start_date DESC;

-- name: RecurringActive :many
SELECT id FROM recurring WHERE user_id = @user_id AND is_active = 1 AND needs_attention = 0 ORDER BY id;

-- name: RecurringStopped :many
-- 不會入帳的固定收支，見 recurring.Stopped。條件和 post.go 入帳時相同。
SELECT r.id FROM recurring r
  LEFT JOIN categories c ON c.id = r.category_id AND c.user_id = r.user_id
  LEFT JOIN accounts a ON a.id = r.account_id AND a.user_id = r.user_id
 WHERE r.user_id = @user_id
   AND (COALESCE(r.needs_attention, 0) <> 0
        OR (COALESCE(r.category_id, '') <> '' AND c.id IS NULL)
        OR (COALESCE(r.account_id, '') <> '' AND a.id IS NULL)
        OR (r.type = 'expense' AND a.is_active IS NOT DISTINCT FROM 0 AND a.id IS NOT NULL
            AND (COALESCE(a.category, '') = 'credit_card' OR COALESCE(a.account_type, '') = '信用卡')));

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
-- 版本只往前。剛換過內容就入帳時，兩次在同一毫秒，不能蓋回比較小的時間。
UPDATE recurring SET last_generated = @last_generated::text, updated_at = GREATEST(updated_at, @now_ms::bigint) WHERE id = @id;

-- name: RecurringTimezone :one
-- 資料擁有者是使用者時只看使用者的時區，否則看帳本的時區。
SELECT COALESCE((SELECT COALESCE(u.timezone, '') FROM users u WHERE u.id = @owner_id),
                (SELECT l.timezone FROM financial_ledgers l WHERE l.data_owner_id = @owner_id LIMIT 1), '')::text;

-- name: RecurringInsert :exec
INSERT INTO recurring (id, user_id, type, amount, currency, fx_rate, category_id, account_id, frequency, start_date, note,
                       is_active, last_generated, needs_attention, updated_at, fx_fee, exclude_from_stats)
VALUES (@id, @user_id, @type, @amount, @currency::text, @fx_rate::text, sqlc.narg(category_id), sqlc.narg(account_id),
        @frequency, @start_date::text, @note::text, 1, NULL, 0, @now_ms::bigint, @fx_fee::numeric, @exclude_from_stats::bigint);

-- name: RecurringUpdate :exec
UPDATE recurring
   SET type = @type, amount = @amount, category_id = sqlc.narg(category_id), account_id = sqlc.narg(account_id), frequency = @frequency,
       start_date = @start_date::text, note = @note::text, currency = @currency::text, fx_rate = @fx_rate::text,
       fx_fee = @fx_fee::numeric, exclude_from_stats = @exclude_from_stats::bigint, last_generated = sqlc.narg(last_generated),
       needs_attention = 0, updated_at = @now_ms::bigint
 WHERE id = @id AND user_id = @user_id;

-- name: RecurringSetActive :exec
UPDATE recurring SET is_active = @is_active::bigint, last_generated = sqlc.narg(last_generated), updated_at = @now_ms::bigint WHERE id = @id AND user_id = @user_id;

-- name: RecurringDelete :exec
DELETE FROM recurring WHERE id = @id AND user_id = @user_id;

-- name: RecurringFirstSent :one
-- 用 clientRef 建立、之後沒有被編輯過的固定收支，傳回目前內容的送出時間。編輯過或超過期限的沒有。
SELECT created_at FROM mcp_transaction_idempotency
 WHERE credential_id = 'recurring' AND ledger_id = '' AND idempotency_key = @id::text AND expires_at > @now_ms::bigint;

-- name: RecurringRemember :exec
-- 固定收支沒有欄位可以記這件事，舊的資料庫也不能加，所以借用 MCP 防重複的表。credential_id 固定是 recurring，不會和 MCP 的憑證相同。
INSERT INTO mcp_transaction_idempotency
  (id, credential_id, ledger_id, user_id, idempotency_key, transaction_id, linked_transaction_id, response_json, created_at, expires_at)
VALUES ('recurring:' || @id::text, 'recurring', '', @user_id, @id::text, @id::text, '', '{}', @sent_at::bigint, @expires_at::bigint)
ON CONFLICT (credential_id, ledger_id, idempotency_key) DO UPDATE
   SET user_id = EXCLUDED.user_id, created_at = EXCLUDED.created_at, expires_at = EXCLUDED.expires_at;

-- name: RecurringForget :exec
-- 這一筆被編輯或刪除了。順便清掉同一個擁有者過期的。
DELETE FROM mcp_transaction_idempotency
 WHERE credential_id = 'recurring' AND ledger_id = '' AND (idempotency_key = @id::text OR user_id = @user_id AND expires_at <= @now_ms::bigint);

-- name: RecurringPostings :many
-- 一筆固定收支入過的帳，不含手續費。touched 代表使用者改過、綁了發票、附了照片或加了標籤，不能收回。
-- 手續費只能跟著原交易改，照片可以附在手續費上。金額用來分辨使用者有沒有改成實際扣的數字。
SELECT t.id, t.type, COALESCE(t.scheduled_date, '')::text AS scheduled_date, COALESCE(t.linked_id, '')::text AS linked_id,
       COALESCE(t.twd_amount, 0)::float8 AS twd_amount, COALESCE(t.original_amount, 0)::float8 AS original_amount, COALESCE(t.currency, '')::text AS currency,
       COALESCE((SELECT f.twd_amount FROM transactions f WHERE f.id = NULLIF(t.linked_id, '') AND f.is_fx_fee = 1), 0)::float8 AS fee,
       (t.updated_at IS DISTINCT FROM t.created_at
        OR EXISTS (SELECT 1 FROM expense_invoices i WHERE i.transaction_id = t.id)
        OR EXISTS (SELECT 1 FROM transaction_attachments a WHERE a.transaction_id IN (t.id, NULLIF(t.linked_id, '')))
        OR EXISTS (SELECT 1 FROM transaction_tag_links l WHERE l.transaction_id = t.id))::boolean AS touched
  FROM transactions t
 WHERE t.user_id = @user_id AND t.source_recurring_id = @id::text AND t.is_fx_fee = 0
 ORDER BY t.scheduled_date, t.id;
