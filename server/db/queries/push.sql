-- name: PushPreferences :one
SELECT push_bill_due, push_budget_exceeded, push_dividend, push_ledger FROM user_settings WHERE user_id = @user_id;

-- name: PushSetPreferences :one
-- 沒有給的種類維持原狀，第一次建立時視為開啟。
INSERT INTO user_settings
  (user_id, pinned_currencies, default_currency, dashboard_layout, dashboard_layout_updated_at, updated_at, language,
   ai_assist_enabled, push_bill_due, push_budget_exceeded, push_dividend, push_ledger, invoice_allocation_method)
VALUES (@user_id, '[]', 'TWD', '{}', 0, @now::bigint, 'zh-TW', 1,
  COALESCE(sqlc.narg(bill_due)::bigint, 1), COALESCE(sqlc.narg(budget_exceeded)::bigint, 1), COALESCE(sqlc.narg(dividend)::bigint, 1),
  COALESCE(sqlc.narg(ledger)::bigint, 1), 'proportional')
ON CONFLICT (user_id) DO UPDATE SET
  push_bill_due = COALESCE(sqlc.narg(bill_due)::bigint, user_settings.push_bill_due),
  push_budget_exceeded = COALESCE(sqlc.narg(budget_exceeded)::bigint, user_settings.push_budget_exceeded),
  push_dividend = COALESCE(sqlc.narg(dividend)::bigint, user_settings.push_dividend),
  push_ledger = COALESCE(sqlc.narg(ledger)::bigint, user_settings.push_ledger),
  updated_at = @now::bigint
RETURNING push_bill_due, push_budget_exceeded, push_dividend, push_ledger;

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

-- name: PushClaimed :one
SELECT EXISTS (SELECT FROM web_push_send_log WHERE user_id = @user_id AND category = @category AND event_key = @event_key);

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
  AND (EXISTS (SELECT FROM web_push_subscriptions s WHERE s.user_id = u.id AND s.disabled_at = 0)
    OR EXISTS (SELECT FROM push_devices d WHERE d.user_id = u.id))
ORDER BY u.id LIMIT @page_size;

-- name: PushDevices :many
-- 手機跟著登入：登出、遠端登出、復原帳號都會撤銷登入，之後就不再送到那支手機。
-- 登入閒置過期不算撤銷，還是同一個人的手機，太久沒打開 App 的才停。
SELECT d.* FROM push_devices d
WHERE d.user_id = @user_id AND d.updated_at >= @since
  AND EXISTS (SELECT FROM login_sessions s WHERE s.id = d.session_id AND s.user_id = d.user_id AND s.revoked_at = 0)
ORDER BY d.created_at, d.id;

-- name: PushDeviceCurrent :one
-- 送出之前再確認一次。等別的裝置時，這支手機可能已經登出或換人登入。
SELECT d.* FROM push_devices d
WHERE d.id = @id AND d.token = @token AND d.user_id = @user_id AND d.updated_at >= @since
  AND EXISTS (SELECT FROM login_sessions s WHERE s.id = d.session_id AND s.user_id = d.user_id AND s.revoked_at = 0);

-- name: PushDeviceOfSession :one
SELECT * FROM push_devices WHERE user_id = @user_id AND session_id = @session_id ORDER BY updated_at DESC, id LIMIT 1;

-- name: PushDeviceSave :exec
-- 同一支手機換人登入時整列換成新的人，識別碼也換掉。
INSERT INTO push_devices (id, user_id, session_id, platform, token, sandbox, created_at, updated_at, last_success_at, failure_count)
VALUES (@id, @user_id, @session_id, @platform, @token, 0, @now, @now, 0, 0)
ON CONFLICT (platform, token) DO UPDATE SET
  id = CASE WHEN push_devices.user_id = EXCLUDED.user_id THEN push_devices.id ELSE EXCLUDED.id END,
  created_at = CASE WHEN push_devices.user_id = EXCLUDED.user_id THEN push_devices.created_at ELSE EXCLUDED.created_at END,
  last_success_at = CASE WHEN push_devices.user_id = EXCLUDED.user_id THEN push_devices.last_success_at ELSE 0 END,
  user_id = EXCLUDED.user_id, session_id = EXCLUDED.session_id, updated_at = EXCLUDED.updated_at, failure_count = 0;

-- name: PushDeviceTrim :exec
-- 一次登入只留最新的權杖，一個人最多留最近用過的幾支手機。
DELETE FROM push_devices d WHERE d.user_id = @user_id AND NOT (d.platform = @platform AND d.token = @token)
  AND (d.session_id = @session_id OR d.id NOT IN (
    SELECT o.id FROM push_devices o WHERE o.user_id = @user_id
    ORDER BY (o.platform = @platform AND o.token = @token) DESC, o.updated_at DESC, o.id LIMIT @most));

-- name: PushDeviceRemove :execrows
DELETE FROM push_devices WHERE user_id = @user_id AND session_id = @session_id;

-- name: PushDeviceRemoveAll :execrows
DELETE FROM push_devices WHERE user_id = @user_id;

-- name: PushDeviceClean :execrows
DELETE FROM push_devices d WHERE d.updated_at < @since
  OR NOT EXISTS (SELECT FROM login_sessions s WHERE s.id = d.session_id AND s.user_id = d.user_id AND s.revoked_at = 0);

-- name: PushDeviceDelivered :exec
-- 送出期間手機可能換人登入，識別碼會跟著換，所以更新不到別人的。
UPDATE push_devices SET last_success_at = @now, failure_count = 0, sandbox = @sandbox WHERE id = @id AND token = @token;

-- name: PushDeviceGone :exec
DELETE FROM push_devices WHERE id = @id AND token = @token;

-- name: PushDeviceFailed :exec
-- 連續被拒絕太多次就刪除。App 下次打開會重新登記。
WITH gone AS (
  DELETE FROM push_devices d WHERE d.id = @id AND d.token = @token AND d.failure_count + 1 >= @max_failures::bigint RETURNING d.id AS removed
)
UPDATE push_devices p SET failure_count = p.failure_count + 1
WHERE p.id = @id AND p.token = @token AND NOT EXISTS (SELECT g.removed FROM gone g);

-- name: PushCards :many
SELECT id, category, account_type, statement_closing_day, currency FROM accounts
WHERE user_id = @user_id AND is_active <> 0 AND statement_closing_day IS NOT NULL;

-- name: PushDividends :many
SELECT id FROM stock_dividends
WHERE user_id = @user_id AND date = @date AND (cash_dividend > 0 OR stock_dividend_shares > 0);

-- name: PushInvitees :many
SELECT id FROM users WHERE is_active = 1
   AND CASE WHEN LOWER(email) ~ '^[^@]+@(gmail|googlemail)\.com$' THEN REPLACE(split_part(split_part(LOWER(email), '@', 1), '+', 1), '.', '') || '@gmail.com' ELSE LOWER(email) END = @mailbox::text;

-- name: PushInvitations :many
-- 還沒有通知過的帳本邀請。同一個人一天內邀請好幾次只通知一次，才不能拿來洗別人的鎖定畫面，其餘仍列在 App 裡。
SELECT DISTINCT ON (i.invited_by) i.id
  FROM users u
  JOIN ledger_invitations i ON CASE WHEN i.email ~ '^[^@]+@(gmail|googlemail)\.com$' THEN REPLACE(split_part(split_part(i.email, '@', 1), '+', 1), '.', '') || '@gmail.com' ELSE i.email END
     = CASE WHEN LOWER(u.email) ~ '^[^@]+@(gmail|googlemail)\.com$' THEN REPLACE(split_part(split_part(LOWER(u.email), '@', 1), '+', 1), '.', '') || '@gmail.com' ELSE LOWER(u.email) END
  JOIN financial_ledgers l ON l.id = i.ledger_id AND l.is_shared = 1
 WHERE u.id = @user_id AND i.notified_at = 0 AND i.accepted_at = 0 AND i.revoked_at = 0 AND i.expires_at > @now::bigint
   AND NOT EXISTS (SELECT FROM ledger_members m WHERE m.ledger_id = l.id AND m.user_id = u.id)
   AND NOT EXISTS (SELECT FROM ledger_invitations o WHERE o.invited_by = i.invited_by AND o.notified_at > @quiet_since
                      AND CASE WHEN o.email ~ '^[^@]+@(gmail|googlemail)\.com$' THEN REPLACE(split_part(split_part(o.email, '@', 1), '+', 1), '.', '') || '@gmail.com' ELSE o.email END
                        = CASE WHEN LOWER(u.email) ~ '^[^@]+@(gmail|googlemail)\.com$' THEN REPLACE(split_part(split_part(LOWER(u.email), '@', 1), '+', 1), '.', '') || '@gmail.com' ELSE LOWER(u.email) END)
 ORDER BY i.invited_by, i.created_at DESC, i.id;

-- name: PushClaimInvitation :one
-- 這一則代表同一個人目前所有還沒通知的邀請，所以一起登記，之後不會每天再各來一則。
-- 兩個工作同時登記同一個人的不同邀請時，先依同樣的順序鎖住，才不會互相等到出錯。
WITH same AS (
  SELECT i.id FROM ledger_invitations n
    JOIN ledger_invitations i ON i.id = n.id OR i.invited_by = n.invited_by
     AND CASE WHEN i.email ~ '^[^@]+@(gmail|googlemail)\.com$' THEN REPLACE(split_part(split_part(i.email, '@', 1), '+', 1), '.', '') || '@gmail.com' ELSE i.email END
       = CASE WHEN n.email ~ '^[^@]+@(gmail|googlemail)\.com$' THEN REPLACE(split_part(split_part(n.email, '@', 1), '+', 1), '.', '') || '@gmail.com' ELSE n.email END
   WHERE n.id = @id AND i.notified_at = 0 AND i.accepted_at = 0 AND i.revoked_at = 0 AND i.expires_at > @now::bigint
   ORDER BY i.id FOR UPDATE OF i
), claimed AS (
  UPDATE ledger_invitations i SET notified_at = @now::bigint FROM same
   WHERE i.id = same.id AND EXISTS (SELECT 1 FROM same WHERE same.id = @id) -- 要推播的那一份剛被收回，其他的留給自己的那一則
  RETURNING i.id
)
SELECT EXISTS (SELECT 1 FROM claimed);

-- name: PushUnclaimInvitation :exec
-- 連同一起登記的那幾份，它們的時間完全相同。
UPDATE ledger_invitations i SET notified_at = 0 FROM ledger_invitations n
 WHERE n.id = @id AND i.notified_at = n.notified_at AND (i.id = n.id OR i.invited_by = n.invited_by
   AND CASE WHEN i.email ~ '^[^@]+@(gmail|googlemail)\.com$' THEN REPLACE(split_part(split_part(i.email, '@', 1), '+', 1), '.', '') || '@gmail.com' ELSE i.email END
     = CASE WHEN n.email ~ '^[^@]+@(gmail|googlemail)\.com$' THEN REPLACE(split_part(split_part(n.email, '@', 1), '+', 1), '.', '') || '@gmail.com' ELSE n.email END);
