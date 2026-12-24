-- name: PushPreferences :one
SELECT push_bill_due, push_budget_exceeded, push_dividend FROM user_settings WHERE user_id = @user_id;

-- name: PushSetPreferences :one
-- 沒有給的種類維持原狀，第一次建立時視為開啟。
INSERT INTO user_settings
  (user_id, pinned_currencies, default_currency, dashboard_layout, dashboard_layout_updated_at, updated_at, language,
   ai_assist_enabled, push_bill_due, push_budget_exceeded, push_dividend, invoice_allocation_method)
VALUES (@user_id, '[]', 'TWD', '{}', 0, @now::bigint, 'zh-TW', 1,
  COALESCE(sqlc.narg(bill_due)::bigint, 1), COALESCE(sqlc.narg(budget_exceeded)::bigint, 1), COALESCE(sqlc.narg(dividend)::bigint, 1), 'proportional')
ON CONFLICT (user_id) DO UPDATE SET
  push_bill_due = COALESCE(sqlc.narg(bill_due)::bigint, user_settings.push_bill_due),
  push_budget_exceeded = COALESCE(sqlc.narg(budget_exceeded)::bigint, user_settings.push_budget_exceeded),
  push_dividend = COALESCE(sqlc.narg(dividend)::bigint, user_settings.push_dividend),
  updated_at = @now::bigint
RETURNING push_bill_due, push_budget_exceeded, push_dividend;

-- name: PushLockSubscriptions :exec
-- 鍵值要和 Node 的 savePushSubscription 完全相同，不能改用 store.LockOwner。
SELECT pg_advisory_xact_lock(hashtext('assetpilot:web-push-subscription-limit:' || @user_id::text));

-- name: PushCountActive :one
SELECT count(*) FROM web_push_subscriptions WHERE user_id = @user_id AND disabled_at = 0;

-- name: PushFindEndpoint :one
SELECT id, user_id, disabled_at FROM web_push_subscriptions WHERE endpoint = @endpoint FOR UPDATE;

-- name: PushReassign :exec
UPDATE web_push_subscriptions
SET user_id = @user_id, p256dh = @p256dh, auth = @auth, user_agent = @user_agent, updated_at = @now, disabled_at = 0, failure_count = 0
WHERE id = @id;

-- name: PushInsert :execrows
INSERT INTO web_push_subscriptions
  (id, user_id, endpoint, p256dh, auth, user_agent, created_at, updated_at, last_success_at, failure_count, disabled_at)
VALUES (@id, @user_id, @endpoint, @p256dh, @auth, @user_agent, @now, @now, 0, 0, 0)
ON CONFLICT (endpoint) DO NOTHING;

-- name: PushRemoveEndpoint :execrows
DELETE FROM web_push_subscriptions WHERE user_id = @user_id AND endpoint = @endpoint;

-- name: PushRemoveID :execrows
DELETE FROM web_push_subscriptions WHERE user_id = @user_id AND id = @id;

-- name: PushRemoveAll :execrows
DELETE FROM web_push_subscriptions WHERE user_id = @user_id;

-- name: PushList :many
SELECT id, endpoint, user_agent, created_at, last_success_at, failure_count, disabled_at
FROM web_push_subscriptions WHERE user_id = @user_id ORDER BY created_at DESC;

-- name: PushActive :many
SELECT id, user_id, endpoint, p256dh, auth FROM web_push_subscriptions WHERE user_id = @user_id AND disabled_at = 0;

-- name: PushMarkDelivered :execrows
-- 送出期間訂閱可能換人或換金鑰。每個欄位都要相符，才不會改到別人的訂閱。
UPDATE web_push_subscriptions SET last_success_at = @now::bigint, failure_count = 0, disabled_at = 0, updated_at = @now::bigint
WHERE id = @id AND user_id = @user_id AND endpoint = @endpoint AND p256dh = @p256dh AND auth = @auth;

-- name: PushRemoveExpired :execrows
DELETE FROM web_push_subscriptions
WHERE id = @id AND user_id = @user_id AND endpoint = @endpoint AND p256dh = @p256dh AND auth = @auth;

-- name: PushMarkFailed :execrows
UPDATE web_push_subscriptions
SET failure_count = failure_count + 1,
    disabled_at = CASE WHEN failure_count + 1 >= @max_failures::bigint THEN @now::bigint ELSE disabled_at END,
    updated_at = @now::bigint
WHERE id = @id AND user_id = @user_id AND endpoint = @endpoint AND p256dh = @p256dh AND auth = @auth AND disabled_at = 0;

-- name: PushClaim :execrows
-- 同一則通知只有第一個寫入的人負責發送，Node 與 Go 共用這個唯一條件。
INSERT INTO web_push_send_log (id, user_id, category, event_key, sent_at_utc, send_status, delivered, error_message)
VALUES (@id, @user_id, @category, @event_key, @sent_at, 'success', 0, '')
ON CONFLICT DO NOTHING;

-- name: PushFinish :exec
UPDATE web_push_send_log SET send_status = @send_status, delivered = @delivered, error_message = @error_message WHERE id = @id;

-- name: PushUnclaim :exec
DELETE FROM web_push_send_log WHERE id = @id;

-- name: PushRegisteredKey :one
SELECT public_key FROM web_push_vapid_config WHERE id = 1;

-- name: PushRegisterKey :exec
INSERT INTO web_push_vapid_config (id, public_key, created_at) VALUES (1, @public_key, @now) ON CONFLICT (id) DO NOTHING;

-- name: PushAcquireLease :execrows
UPDATE web_push_scheduler_locks SET lock_owner = @lock_owner, lock_until = @until
WHERE lock_name = 'event-scan' AND (lock_until <= @now::bigint OR lock_owner = @lock_owner);

-- name: PushRenewLease :execrows
UPDATE web_push_scheduler_locks SET lock_until = @until
WHERE lock_name = 'event-scan' AND lock_owner = @lock_owner AND lock_until > @now::bigint;

-- name: PushReleaseLease :exec
UPDATE web_push_scheduler_locks SET lock_owner = '', lock_until = 0
WHERE lock_name = 'event-scan' AND lock_owner = @lock_owner;

-- name: PushSubscribers :many
SELECT u.id, u.timezone FROM users u
WHERE u.is_active = 1 AND u.id > @after
  AND EXISTS (SELECT FROM web_push_subscriptions s WHERE s.user_id = u.id AND s.disabled_at = 0)
ORDER BY u.id LIMIT @page_size;

-- name: PushCards :many
SELECT id, category, account_type, statement_closing_day FROM accounts
WHERE user_id = @user_id AND is_active <> 0 AND statement_closing_day IS NOT NULL;

-- name: PushCardSpending :one
SELECT COALESCE(SUM(CASE WHEN original_amount > 0 THEN original_amount ELSE amount END), 0)::float8 AS total
FROM transactions
WHERE user_id = @user_id AND account_id = @account_id AND type = 'expense' AND date >= @from_date::text AND date <= @to_date::text;

-- name: PushExceededBudgets :many
-- 沒有指定分類的是總預算。父分類（包括已刪除的分類）連同底下的子分類一起計算。
SELECT b.id FROM budgets b
WHERE b.user_id = @user_id AND b.year_month = @year_month AND b.amount > 0 AND b.amount::float8 < (
  SELECT COALESCE(SUM(COALESCE(NULLIF(t.twd_amount, 0), t.amount)), 0)::float8 FROM transactions t
  WHERE t.user_id = b.user_id AND t.type = 'expense' AND t.date LIKE @year_month || '%' AND t.exclude_from_stats = 0
    AND (COALESCE(b.category_id, '') = '' OR t.category_id = b.category_id OR (
      t.category_id IN (SELECT c.id FROM categories c WHERE c.parent_id = b.category_id AND c.user_id = b.user_id)
      AND NOT EXISTS (SELECT FROM categories p WHERE p.id = b.category_id AND p.user_id = b.user_id AND COALESCE(p.parent_id, '') <> ''))));

-- name: PushDividends :many
SELECT id FROM stock_dividends
WHERE user_id = @user_id AND date = @date AND (cash_dividend > 0 OR stock_dividend_shares > 0);
