-- Restic 定期備份的設定與執行紀錄，對應 lib/resticBackupScheduler.ts。

-- name: BackupResticSettings :one
SELECT * FROM restic_backup_settings WHERE id = 1;

-- name: BackupSaveResticSettings :exec
UPDATE restic_backup_settings SET
  schedule_started_at = CASE WHEN enabled <> @enabled OR interval_hours <> @interval_hours THEN @now ELSE schedule_started_at END,
  enabled = @enabled, interval_hours = @interval_hours, retention_days = @retention_days, minimum_snapshots = @minimum_snapshots
WHERE id = 1;

-- name: BackupResticPruned :exec
UPDATE restic_backup_settings SET last_pruned_at = @now WHERE id = 1;

-- name: BackupLastRun :one
SELECT * FROM restic_backup_runs ORDER BY COALESCE(finished_at, started_at, requested_at) DESC, id DESC LIMIT 1;

-- name: BackupLastSuccess :one
SELECT * FROM restic_backup_runs WHERE status = 'success' ORDER BY finished_at DESC, id DESC LIMIT 1;

-- name: BackupActiveRun :one
SELECT * FROM restic_backup_runs WHERE status IN ('queued', 'running');

-- name: BackupSlotTaken :one
SELECT EXISTS (SELECT 1 FROM restic_backup_runs WHERE scheduled_for = @slot::bigint);

-- name: BackupEnqueue :execrows
-- 唯一索引保證同時只有一筆等待或執行中，同一個時段也只有一筆。
INSERT INTO restic_backup_runs (id, source, scheduled_for, status, requested_at, known_gaps, maintenance_error)
VALUES (@id, @source, @scheduled_for, 'queued', @requested_at, 0, FALSE)
ON CONFLICT DO NOTHING;

-- name: BackupRunStarted :exec
UPDATE restic_backup_runs SET status = 'running', started_at = COALESCE(started_at, @now) WHERE id = @id;

-- name: BackupRunFailed :exec
UPDATE restic_backup_runs SET status = 'failed', finished_at = @now, error_code = @code WHERE id = @id;

-- name: BackupRunSucceeded :execrows
UPDATE restic_backup_runs SET status = 'success', finished_at = @now, snapshot_id = @snapshot_id, known_gaps = @known_gaps
WHERE id = @id AND status = 'running';

-- name: BackupMaintenanceFailed :exec
UPDATE restic_backup_runs SET maintenance_error = TRUE WHERE id = @id;

-- name: BackupFinishedRuns :many
SELECT id, status, snapshot_id FROM restic_backup_runs WHERE status IN ('success', 'failed') AND id = ANY(@ids::text[]);

-- name: BackupTryLocks :one
-- 交易層級的鎖，經過交易型代理也有效。
SELECT (pg_try_advisory_xact_lock(hashtextextended(@backup::text, 0))
  AND pg_try_advisory_xact_lock(hashtextextended(@restore::text, 0)))::boolean;

-- name: BackupAttachmentExists :one
SELECT EXISTS (SELECT 1 FROM transaction_attachments WHERE id = $1);
