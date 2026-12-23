-- name: AdminLockAuditRetention :one
-- 清除期間不讓保留天數改變，否則剛改成較長的天數，仍會照舊的天數刪除。
SELECT audit_log_retention_days FROM system_settings WHERE id = 1 FOR SHARE;

-- name: AdminPurgeAudit :execrows
DELETE FROM data_operation_audit_log WHERE "timestamp" < sqlc.arg(cutoff)::text;
