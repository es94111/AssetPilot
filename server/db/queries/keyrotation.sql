-- 對應 lib/keyringRotation.ts 與 lib/keyringRotationScheduler.ts。鎖的名稱必須和 Node 相同。

-- name: RotationTryLock :one
SELECT pg_try_advisory_xact_lock(hashtext(sqlc.arg(name)::text));

-- name: RotationLock :exec
SELECT pg_advisory_xact_lock(hashtext(sqlc.arg(name)::text));

-- name: RotationJob :one
SELECT * FROM keyring_rotations WHERE id = $1;

-- name: RotationCurrent :one
SELECT * FROM keyring_rotations WHERE purpose = $1 AND status IN ('prepared', 'running', 'paused') LIMIT 1;

-- name: RotationPrepared :many
SELECT * FROM keyring_rotations WHERE status = 'prepared' ORDER BY id;

-- name: RotationInsert :exec
INSERT INTO keyring_rotations
  (id, purpose, from_kid, to_kid, status, cursor_id, scanned_count, reencrypted_count, created_at, updated_at, completed_at, last_error_code)
VALUES (sqlc.arg(id), sqlc.arg(purpose), sqlc.arg(from_kid), sqlc.arg(to_kid), 'prepared', '', 0, 0, sqlc.arg(now), sqlc.arg(now), 0, '');

-- name: RotationDemoteActive :exec
UPDATE keyring_keys SET status = 'previous' WHERE purpose = $1 AND status = 'active';

-- name: RotationPromote :execrows
UPDATE keyring_keys SET status = 'active' WHERE kid = sqlc.arg(kid) AND purpose = sqlc.arg(purpose) AND status = sqlc.arg(from_status);

-- name: RotationSetStatus :exec
UPDATE keyring_rotations SET status = sqlc.arg(status), updated_at = sqlc.arg(now) WHERE id = sqlc.arg(id);

-- name: RotationResume :exec
UPDATE keyring_rotations SET status = 'running', last_error_code = '', updated_at = sqlc.arg(now)
WHERE id = sqlc.arg(id) AND status = 'paused';

-- 管理員要求暫停時不改錯誤代碼，和 Node 相同。
-- name: RotationStop :exec
UPDATE keyring_rotations SET status = 'paused', updated_at = sqlc.arg(now) WHERE id = sqlc.arg(id) AND status = 'running';

-- name: RotationFail :exec
UPDATE keyring_rotations SET status = 'paused', last_error_code = sqlc.arg(code), updated_at = sqlc.arg(now)
WHERE id = sqlc.arg(id) AND status = 'running';

-- name: RotationAdvance :exec
UPDATE keyring_rotations SET cursor_id = sqlc.arg(cursor_id), scanned_count = scanned_count + sqlc.arg(scanned)::bigint,
  reencrypted_count = reencrypted_count + sqlc.arg(reencrypted)::bigint, updated_at = sqlc.arg(now)
WHERE id = sqlc.arg(id);

-- name: RotationComplete :exec
UPDATE keyring_rotations SET status = 'completed', completed_at = sqlc.arg(now), updated_at = sqlc.arg(now), last_error_code = ''
WHERE id = sqlc.arg(id);

-- name: RotationWebhooks :many
SELECT id, secret_encrypted, secret_prefix FROM webhook_subscriptions WHERE id > sqlc.arg(after) ORDER BY id LIMIT sqlc.arg(batch);

-- name: RotationPhotoKeys :many
SELECT * FROM user_photo_keys WHERE user_id > sqlc.arg(after) ORDER BY user_id LIMIT sqlc.arg(batch);

-- 只換掉剛才讀到的那一份。途中被改掉時不覆寫，之後會再掃到新的內容。
-- name: RotationReplaceWebhook :execrows
UPDATE webhook_subscriptions SET secret_encrypted = sqlc.arg(next) WHERE id = sqlc.arg(id) AND secret_encrypted = sqlc.arg(previous);

-- Node 只比對 key_id。這裡連內容一起比對，同一把金鑰重新建立的 DEK 才不會被舊的蓋掉。
-- name: RotationReplacePhotoKey :execrows
UPDATE user_photo_keys SET wrapped_dek = sqlc.arg(wrapped_dek), iv = sqlc.arg(iv), tag = sqlc.arg(tag), key_id = sqlc.arg(key_id)
WHERE user_id = sqlc.arg(user_id) AND key_id = sqlc.arg(previous_key_id) AND wrapped_dek = sqlc.arg(previous_dek);

-- name: RotationWebhooksLeft :one
SELECT count(*) FROM webhook_subscriptions WHERE NOT starts_with(secret_encrypted, 'v1.' || sqlc.arg(kid)::text || '.');

-- name: RotationPhotoKeysLeft :one
SELECT count(*) FROM user_photo_keys WHERE key_id IS DISTINCT FROM sqlc.arg(kid)::text;

-- name: RotationHeartbeat :exec
INSERT INTO keyring_rotation_instances (instance_id, started_at, last_seen_at, keyring_enabled, protocol_version)
VALUES (sqlc.arg(instance_id), sqlc.arg(started_at), sqlc.arg(now), sqlc.arg(keyring_enabled), sqlc.arg(protocol_version))
ON CONFLICT (instance_id) DO UPDATE SET last_seen_at = EXCLUDED.last_seen_at,
  keyring_enabled = EXCLUDED.keyring_enabled, protocol_version = EXCLUDED.protocol_version;

-- name: RotationReportReady :exec
INSERT INTO keyring_rotation_readiness (instance_id, purpose, kid, ready, checked_at, error_code)
VALUES ($1, $2, $3, $4, $5, $6)
ON CONFLICT (instance_id, purpose, kid) DO UPDATE SET
  ready = EXCLUDED.ready, checked_at = EXCLUDED.checked_at, error_code = EXCLUDED.error_code;

-- name: RotationForgetReadiness :exec
DELETE FROM keyring_rotation_readiness WHERE checked_at < sqlc.arg(before);

-- name: RotationForgetInstances :exec
DELETE FROM keyring_rotation_instances WHERE last_seen_at < sqlc.arg(before);

-- name: RotationReadiness :one
SELECT count(*) AS observed, count(*) FILTER (WHERE r.ready = 1) AS ready, count(*) FILTER (WHERE r.ready <> 1) AS failed
FROM keyring_rotation_instances i
LEFT JOIN keyring_rotation_readiness r ON r.instance_id = i.instance_id
  AND r.purpose = sqlc.arg(purpose) AND r.kid = sqlc.arg(kid) AND r.checked_at >= sqlc.arg(since)
WHERE i.last_seen_at >= sqlc.arg(since);

-- name: RotationSchedule :one
SELECT * FROM keyring_rotation_schedules WHERE purpose = $1;

-- name: RotationLockSchedule :one
SELECT * FROM keyring_rotation_schedules WHERE purpose = $1 FOR UPDATE;

-- last_started_at 只有第一次會寫入，和 Node 相同。
-- name: RotationScheduleStarted :exec
UPDATE keyring_rotation_schedules SET last_rotation_id = sqlc.arg(rotation_id),
  last_started_at = CASE WHEN last_started_at = 0 THEN sqlc.arg(started_at) ELSE last_started_at END, updated_at = sqlc.arg(now)
WHERE purpose = sqlc.arg(purpose);

-- 兩個執行個體同時看到完成時只有一個更新得到，稽核才不會重複。
-- name: RotationScheduleCompleted :execrows
UPDATE keyring_rotation_schedules SET last_completed_at = sqlc.arg(completed_at)::bigint,
  next_run_at = sqlc.arg(completed_at)::bigint + interval_days * 86400000,
  retry_count = 0, retry_after = 0, last_error_code = '', last_error_at = 0, updated_at = sqlc.arg(now)
WHERE purpose = sqlc.arg(purpose) AND last_rotation_id = sqlc.arg(rotation_id) AND last_completed_at < sqlc.arg(completed_at)::bigint;

-- name: RotationSchedulePaused :execrows
UPDATE keyring_rotation_schedules SET paused = 1, retry_after = 0, last_error_code = sqlc.arg(code),
  last_error_at = sqlc.arg(now), updated_at = sqlc.arg(now)
WHERE purpose = sqlc.arg(purpose) AND paused = 0;

-- name: RotationScheduleRetry :exec
UPDATE keyring_rotation_schedules SET retry_count = sqlc.arg(retry_count), retry_after = sqlc.arg(retry_after),
  last_error_code = sqlc.arg(code), last_error_at = sqlc.arg(now), updated_at = sqlc.arg(now)
WHERE purpose = sqlc.arg(purpose) AND paused = 0;

-- name: RotationSettings :one
SELECT * FROM keyring_rotation_settings WHERE id = 1;

-- name: RotationSaveSettings :exec
UPDATE keyring_rotation_settings SET expected_instance_count = sqlc.arg(expected), backup_confirmed_at = sqlc.arg(confirmed_at),
  backup_confirmed_by = sqlc.arg(confirmed_by), updated_at = sqlc.arg(now), updated_by = sqlc.arg(updated_by)
WHERE id = 1;

-- name: RotationSaveSchedule :exec
UPDATE keyring_rotation_schedules SET enabled = sqlc.arg(enabled), interval_days = sqlc.arg(interval_days),
  next_run_at = sqlc.arg(next_run_at), updated_at = sqlc.arg(now), updated_by = sqlc.arg(updated_by)
WHERE purpose = sqlc.arg(purpose);

-- name: RotationSetPaused :execrows
UPDATE keyring_rotation_schedules SET paused = sqlc.arg(paused), retry_after = 0, last_error_code = sqlc.arg(code),
  last_error_at = sqlc.arg(error_at), updated_at = sqlc.arg(now), updated_by = sqlc.arg(updated_by)
WHERE purpose = sqlc.arg(purpose);

-- name: RotationAdminPauseJob :exec
UPDATE keyring_rotations SET status = 'paused', last_error_code = 'ADMIN_PAUSED', updated_at = sqlc.arg(now)
WHERE purpose = sqlc.arg(purpose) AND status = 'running';

-- name: RotationAdminResumeJob :exec
UPDATE keyring_rotations SET last_error_code = '', updated_at = sqlc.arg(now)
WHERE purpose = sqlc.arg(purpose) AND status = 'prepared' AND last_error_code = 'ADMIN_PAUSED';

-- 從舊版升級的資料庫可能還留著 einvoice 用途，畫面和 Node 一樣不顯示。
-- name: RotationListSchedules :many
SELECT * FROM keyring_rotation_schedules WHERE purpose IN ('jwt', 'api-token', 'photo') ORDER BY purpose;

-- name: RotationListInstances :many
SELECT * FROM keyring_rotation_instances WHERE last_seen_at >= sqlc.arg(since) ORDER BY last_seen_at DESC;

-- name: RotationListKeys :many
SELECT kid, purpose, status, created_at, retired_at FROM keyring_keys
WHERE status IN ('active', 'previous', 'pending') AND purpose IN ('jwt', 'api-token', 'photo') ORDER BY purpose, created_at DESC;

-- name: RotationListJobs :many
SELECT * FROM keyring_rotations WHERE purpose IN ('jwt', 'api-token', 'photo') ORDER BY updated_at DESC LIMIT 20;

-- name: RotationWebhook :one
SELECT secret_encrypted FROM webhook_subscriptions WHERE id = $1;

-- 以下給還沒啟用金鑰環的安裝更換 PHOTO_MASTER_KEY。鎖住之後，途中不會有人啟用金鑰環或新增照片金鑰。
-- name: RotationKeyringEnabled :one
SELECT enabled FROM keyring_control WHERE id = 1 FOR SHARE;

-- name: RotationLockPhotoKeys :many
SELECT * FROM user_photo_keys ORDER BY user_id FOR UPDATE;

-- name: RotationRewrapPhotoKey :exec
UPDATE user_photo_keys SET wrapped_dek = sqlc.arg(wrapped_dek), iv = sqlc.arg(iv), tag = sqlc.arg(tag) WHERE user_id = sqlc.arg(user_id);
