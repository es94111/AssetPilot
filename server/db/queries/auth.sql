-- name: AuthUser :one
SELECT id, email, display_name, is_admin, admin_role, theme_mode, timezone, token_version, is_active
FROM users WHERE id = $1;

-- name: AuthUserCount :one
SELECT count(*) FROM users;

-- name: AuthSession :one
SELECT token_hash, expires_at, last_seen_at
FROM login_sessions WHERE id = $1 AND user_id = $2 AND revoked_at = 0;

-- name: AuthHoldUser :exec
-- 和復原流程的 FOR UPDATE 互斥，同一個人的其他請求可以同時進行。
SELECT 1 FROM users WHERE id = $1 FOR KEY SHARE;

-- name: AuthTouchSession :exec
-- 條件在上鎖後會重新檢查，同時送出的請求只有一個會寫入。別人正在改這一列時直接略過，不排隊。
UPDATE login_sessions SET last_seen_at = sqlc.arg(now)::bigint
WHERE id = (
  SELECT s.id FROM login_sessions s
  WHERE s.id = sqlc.arg(id) AND s.revoked_at = 0
    AND (COALESCE(s.last_seen_at, 0) = 0 OR s.last_seen_at < sqlc.arg(stale_before)::bigint)
  FOR NO KEY UPDATE SKIP LOCKED
);

-- name: AuthInsertSession :exec
INSERT INTO login_sessions (id, user_id, token_hash, device_name, ip_address, user_agent, device_id, login_at, last_seen_at, expires_at, revoked_at)
VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, 0);

-- name: AuthListSessions :many
-- App 換票登入沿用瀏覽器的登入時間，時間相同時最近使用的在前面。
SELECT id, device_name, ip_address, login_at, device_id FROM login_sessions
WHERE user_id = sqlc.arg(user_id) AND revoked_at = 0 AND (expires_at = 0 OR expires_at > sqlc.arg(now)::bigint)
ORDER BY login_at DESC, COALESCE(last_seen_at, 0) DESC, id;

-- name: AuthRevokeSession :execrows
UPDATE login_sessions SET revoked_at = sqlc.arg(now)::bigint
WHERE id = sqlc.arg(id) AND user_id = sqlc.arg(user_id) AND revoked_at = 0;

-- name: AuthRevokeAllSessions :exec
UPDATE login_sessions SET revoked_at = sqlc.arg(now)::bigint
WHERE user_id = sqlc.arg(user_id) AND revoked_at = 0;

-- name: AuthSetupCompletedAt :one
SELECT completed_at FROM system_bootstrap WHERE id = 1;

-- name: AuthCloseSetup :exec
INSERT INTO system_bootstrap (id, token_hash, created_at, expires_at, consumed_at, completed_at)
VALUES (1, '', sqlc.arg(now)::bigint, 0, 0, sqlc.arg(now)::bigint)
ON CONFLICT (id) DO UPDATE SET completed_at = EXCLUDED.completed_at, token_hash = ''
WHERE system_bootstrap.completed_at = 0;

-- name: AuthInsertLoginAudit :exec
INSERT INTO login_audit_logs (id, user_id, email, login_at, ip_address, login_method, is_admin_login, country, user_agent, device_id)
VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10);

-- name: AuthInsertLoginAttempt :exec
INSERT INTO login_attempt_logs (id, user_id, email, login_at, ip_address, login_method, is_admin_login, is_success, failure_reason, country, user_agent, device_id)
VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12);

-- name: AuthSetLoginAuditCountry :exec
UPDATE login_audit_logs SET country = $1 WHERE id = $2;

-- name: AuthSetLoginAttemptCountry :exec
UPDATE login_attempt_logs SET country = $1 WHERE id = $2;

-- name: AuthConfirmEmail :exec
-- email 是登入服務確認過、已經整理成小寫的信箱，和帳號的相同才算證明。
UPDATE users SET email_verified_at = @now::bigint WHERE id = @id AND email_verified_at = 0 AND LOWER(email) = @email::text;

-- name: AuthEmailConfirmed :one
SELECT email_verified_at > 0 AS confirmed FROM users WHERE id = @id;

-- name: AuthInvited :one
-- 這個信箱有沒有還能用的帳本邀請。admin_only 時只算超級管理員寄出的。
-- 一份邀請只能開一個帳號：信箱的主人已經有帳號時不算，不然 Gmail 換個寫法就能再開一個。
SELECT EXISTS (SELECT 1 FROM ledger_invitations i
  JOIN financial_ledgers l ON l.id = i.ledger_id AND l.is_shared = 1
  JOIN users p ON p.id = i.invited_by AND p.is_active = 1
 WHERE i.accepted_at = 0 AND i.revoked_at = 0 AND i.expires_at > @now_ms
   AND CASE WHEN i.email ~ '^[^@]+@(gmail|googlemail)\.com$' THEN REPLACE(split_part(split_part(i.email, '@', 1), '+', 1), '.', '') || '@gmail.com' ELSE i.email END = @mailbox::text
   AND (NOT @admin_only::boolean OR p.is_admin <> 0 AND LOWER(COALESCE(p.admin_role, '')) <> 'readonly')
   AND NOT EXISTS (SELECT 1 FROM users u WHERE u.email_verified_at > 0
     AND CASE WHEN LOWER(u.email) ~ '^[^@]+@(gmail|googlemail)\.com$' THEN REPLACE(split_part(split_part(LOWER(u.email), '@', 1), '+', 1), '.', '') || '@gmail.com' ELSE LOWER(u.email) END = @mailbox::text));
