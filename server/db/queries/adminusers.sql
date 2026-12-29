-- name: AdminLockAuditRetention :one
-- 清除期間不讓保留天數改變，否則剛改成較長的天數，仍會照舊的天數刪除。
SELECT audit_log_retention_days FROM system_settings WHERE id = 1 FOR SHARE;

-- name: AdminPurgeAudit :execrows
DELETE FROM data_operation_audit_log WHERE "timestamp" < sqlc.arg(cutoff)::text;

-- name: AdminSetAuditRetention :exec
UPDATE system_settings SET audit_log_retention_days = sqlc.arg(days)::text, updated_at = sqlc.arg(now)::bigint, updated_by = sqlc.arg(updated_by)::text
WHERE id = 1;

-- name: AdminAuditRetention :one
SELECT audit_log_retention_days FROM system_settings WHERE id = 1;

-- name: AdminListUsers :many
SELECT id, email, display_name, created_at, google_id, COALESCE(apple_id, '') <> '' AS apple_linked, is_admin, admin_role
FROM users
ORDER BY created_at DESC, email ASC;

-- name: AdminUser :one
SELECT id, email, display_name, created_at, google_id, COALESCE(apple_id, '') <> '' AS apple_linked, is_admin, admin_role
FROM users WHERE id = $1;

-- name: AdminCounts :one
-- 對應 PUT /api/admin/users/[id] 的兩次計數，沒有寫明 readonly 的管理員都算超級管理員。
SELECT count(*) AS admins, count(*) FILTER (WHERE COALESCE(LOWER(admin_role), 'super') <> 'readonly') AS supers
FROM users WHERE is_admin = 1;

-- name: AdminSetRole :exec
UPDATE users SET is_admin = sqlc.arg(is_admin)::bigint, admin_role = sqlc.arg(admin_role)::text WHERE id = sqlc.arg(id);

-- name: AdminOwnLogins :many
SELECT id, login_at, ip_address, country, login_method, user_agent FROM login_audit_logs
WHERE user_id = $1 AND is_admin_login = 1 ORDER BY login_at DESC LIMIT 200;

-- name: AdminLoginAttempts :many
SELECT l.id, l.user_id, l.email, l.login_at, l.ip_address, l.country, l.login_method, l.is_admin_login, l.is_success,
  l.failure_reason, l.user_agent, u.display_name
FROM login_attempt_logs l LEFT JOIN users u ON u.id = l.user_id
ORDER BY l.login_at DESC LIMIT 500;

-- name: AdminUserLogins :many
SELECT login_at, ip_address, country, login_method, is_admin_login, user_agent, device_id FROM login_audit_logs
WHERE user_id = $1 ORDER BY login_at DESC LIMIT 100;

-- name: AdminDeleteLogins :many
DELETE FROM login_audit_logs WHERE id = ANY(sqlc.arg(ids)::text[]) RETURNING id;

-- name: AdminDeleteLoginAttempts :execrows
DELETE FROM login_attempt_logs WHERE id = ANY(sqlc.arg(ids)::text[]);
