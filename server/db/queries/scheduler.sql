-- 對應 lib/requestMaintenance.ts 的 pruneAuditTable。登入紀錄固定保留 90 天。

-- name: SchedulerPruneLogins :execrows
DELETE FROM login_audit_logs WHERE id IN (
  SELECT l.id FROM login_audit_logs l WHERE l.login_at < sqlc.arg(before) LIMIT sqlc.arg(batch));
