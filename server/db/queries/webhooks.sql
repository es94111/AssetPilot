-- name: WebhooksList :many
SELECT * FROM webhook_subscriptions WHERE user_id = @user_id ORDER BY created_at DESC;

-- name: WebhooksCount :one
SELECT count(*) FROM webhook_subscriptions WHERE user_id = @user_id;

-- name: WebhooksInsert :one
INSERT INTO webhook_subscriptions
  (id, user_id, url, secret_encrypted, secret_prefix, events, active, created_at, updated_at, last_success_at, last_failure_at)
VALUES (@id, @user_id, @url, @secret_encrypted, @secret_prefix, @events, 1, @now_ms::bigint, @now_ms::bigint, 0, 0)
RETURNING *;

-- name: WebhooksUpdate :one
-- 只改有送來的欄位，同時修改不同欄位才不會互相蓋掉。
UPDATE webhook_subscriptions
   SET url = coalesce(sqlc.narg(url), url), events = coalesce(sqlc.narg(events), events),
       active = coalesce(sqlc.narg(active), active), updated_at = @now_ms::bigint
 WHERE id = @id AND user_id = @user_id
RETURNING *;

-- name: WebhooksLock :exec
SELECT id FROM webhook_subscriptions WHERE id = @id AND user_id = @user_id FOR UPDATE;

-- name: WebhooksDeleteDeliveries :exec
DELETE FROM webhook_deliveries WHERE subscription_id = @subscription_id AND user_id = @user_id;

-- name: WebhooksDelete :execrows
DELETE FROM webhook_subscriptions WHERE id = @id AND user_id = @user_id;

-- name: WebhooksLockAll :exec
SELECT id FROM webhook_subscriptions WHERE user_id = @user_id ORDER BY id FOR UPDATE;

-- name: WebhooksDisableAll :execrows
UPDATE webhook_subscriptions SET active = 0, updated_at = @now_ms::bigint WHERE user_id = @user_id AND active = 1;

-- name: WebhooksCancelPending :exec
-- 清掉 next_retry_at 之後，正在投遞的程式也會因為租約不同而不再排定重試。
UPDATE webhook_deliveries SET status = 'failed', last_error = @last_error::text, updated_at = @now_ms::bigint, next_retry_at = 0
 WHERE user_id = @user_id AND status = 'pending';

-- name: WebhooksDeliveries :many
SELECT id, subscription_id, event_type, status, attempts, last_status_code, last_error, created_at, updated_at, delivered_at
  FROM webhook_deliveries
 WHERE user_id = @user_id AND (@subscription_id::text = '' OR subscription_id = @subscription_id::text)
 ORDER BY created_at DESC LIMIT @max_rows;

-- name: WebhooksActive :many
-- 刪除訂閱會等這個交易結束，才不會留下沒有訂閱的待投遞紀錄。
-- 依 id 上鎖，和 WebhooksLockAll 順序相同才不會互相等待。
SELECT id, events FROM webhook_subscriptions WHERE user_id = @user_id AND active = 1 ORDER BY id FOR KEY SHARE;

-- name: WebhooksSubscribed :one
SELECT EXISTS (SELECT 1 FROM webhook_subscriptions WHERE user_id = @user_id AND active = 1);

-- name: WebhooksEnqueue :exec
INSERT INTO webhook_deliveries
  (id, subscription_id, user_id, event_type, payload, status, attempts, last_status_code, last_error, response_body,
   created_at, updated_at, next_retry_at, delivered_at)
VALUES (@id, @subscription_id, @user_id, @event_type, @payload, 'pending', 0, 0, '', '', @now_ms::bigint, @now_ms::bigint, 0, 0);

-- name: WebhooksDue :many
-- 每個人輪流，一次最多 per_user 筆。一個人一次改幾百筆交易時，其他人的事件不必等它全部送完。
SELECT id, subscription_id, next_retry_at FROM (
  SELECT id, subscription_id, next_retry_at, created_at, row_number() OVER (PARTITION BY user_id ORDER BY created_at, id) AS turn
    FROM webhook_deliveries
   WHERE status = 'pending' AND attempts < @max_attempts AND (next_retry_at = 0 OR next_retry_at <= @now_ms::bigint)
     AND subscription_id <> ALL(COALESCE(@skip::text[], '{}'))
) due WHERE turn <= @per_user::bigint ORDER BY turn, created_at, id LIMIT @batch;

-- name: WebhooksClaim :execrows
-- 領取一筆：把下次重試時間當成租約往後推。Node 用同一個條件，所以同一筆只有一邊領得到。
UPDATE webhook_deliveries SET next_retry_at = @claimed_until::bigint
 WHERE id = @id AND status = 'pending' AND next_retry_at = @seen::bigint;

-- name: WebhooksClaimed :one
SELECT d.event_type, d.payload, d.attempts, d.subscription_id, s.url, s.secret_encrypted, s.active
  FROM webhook_deliveries d LEFT JOIN webhook_subscriptions s ON s.id = d.subscription_id
 WHERE d.id = @id AND d.status = 'pending';

-- name: WebhooksDrop :exec
-- 訂閱已刪除或停用，不再投遞。
UPDATE webhook_deliveries SET status = 'failed', last_error = @last_error::text, updated_at = @now_ms::bigint
 WHERE id = @id AND status = 'pending';

-- name: WebhooksFinish :execrows
-- 租約已經換人時不寫入，才不會蓋掉另一個程式的結果。
UPDATE webhook_deliveries
   SET status = @status::text, attempts = @attempts, last_status_code = coalesce(sqlc.narg(last_status_code), last_status_code),
       last_error = @last_error::text, response_body = coalesce(sqlc.narg(response_body), response_body),
       updated_at = @now_ms::bigint, next_retry_at = @next_retry_at::bigint,
       delivered_at = CASE WHEN @status::text = 'success' THEN @now_ms::bigint ELSE delivered_at END
 WHERE id = @id AND status = 'pending' AND next_retry_at = @claimed_until::bigint;

-- name: WebhooksMarkSuccess :exec
UPDATE webhook_subscriptions SET last_success_at = @now_ms::bigint, updated_at = @now_ms::bigint WHERE id = @id;

-- name: WebhooksMarkFailure :exec
UPDATE webhook_subscriptions SET last_failure_at = @now_ms::bigint, updated_at = @now_ms::bigint WHERE id = @id;
