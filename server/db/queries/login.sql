-- 複合操作的上鎖順序：categories 諮詢鎖 → users → passkey_credentials 或 account_recovery_codes。

-- name: LoginPasskey :one
SELECT * FROM passkey_credentials WHERE credential_id = $1;

-- name: LoginListPasskeys :many
SELECT credential_id, device_name, created_at FROM passkey_credentials WHERE user_id = $1 ORDER BY created_at DESC;

-- name: LoginCountPasskeys :one
SELECT count(*) FROM passkey_credentials WHERE user_id = $1;

-- name: LoginInsertPasskey :execrows
-- 已經註冊過時新增 0 筆。
INSERT INTO passkey_credentials (credential_id, user_id, public_key, algorithm, transports, counter, device_name, created_at)
VALUES ($1, $2, $3, $4, $5, 0, $6, $7) ON CONFLICT (credential_id) DO NOTHING;

-- name: LoginRenamePasskey :execrows
UPDATE passkey_credentials SET device_name = $1 WHERE credential_id = $2 AND user_id = $3;

-- name: LoginDeletePasskey :execrows
DELETE FROM passkey_credentials WHERE credential_id = $1 AND user_id = $2;

-- name: LoginDeleteOtherPasskeys :execrows
DELETE FROM passkey_credentials WHERE user_id = $1 AND credential_id <> $2;

-- name: LoginLockPasskey :one
SELECT COALESCE(counter, 0)::bigint FROM passkey_credentials WHERE credential_id = $1 AND user_id = $2 FOR UPDATE;

-- name: LoginSetPasskeyCounter :exec
UPDATE passkey_credentials SET counter = $1 WHERE credential_id = $2;

-- name: LoginUser :one
SELECT * FROM users WHERE id = $1;

-- name: LoginShareUser :one
-- 登入期間不讓帳號被停用或刪除。同一個人的多次登入可以同時進行。
SELECT * FROM users WHERE id = $1 FOR SHARE;

-- name: LoginLockUser :one
SELECT * FROM users WHERE id = $1 FOR UPDATE;

-- name: LoginUnlinkGoogle :exec
UPDATE users SET google_id = '' WHERE id = $1;

-- name: LoginUnlinkApple :exec
UPDATE users SET apple_id = '' WHERE id = $1;

-- name: LoginSessionStartedAt :one
SELECT login_at FROM login_sessions WHERE id = $1 AND user_id = $2 AND revoked_at = 0;

-- name: LoginRecoveryUser :one
SELECT id, COALESCE(is_active, 0)::bigint AS is_active FROM users WHERE LOWER(email) = sqlc.arg(email)::text;

-- name: LoginRecoveryCodes :many
SELECT id, code_hash, hash_version FROM account_recovery_codes
WHERE user_id = $1 AND used_at = 0 AND revoked_at = 0;

-- name: LoginRecoveryStatus :one
SELECT count(*) AS total, count(*) FILTER (WHERE COALESCE(used_at, 0) = 0) AS remaining, COALESCE(max(created_at), 0)::bigint AS created_at
FROM account_recovery_codes WHERE user_id = $1 AND revoked_at = 0;

-- name: LoginRevokeRecoveryCodes :exec
UPDATE account_recovery_codes SET revoked_at = sqlc.arg(now)::bigint WHERE user_id = sqlc.arg(user_id) AND revoked_at = 0;

-- name: LoginRevokeUnusedRecoveryCodes :exec
UPDATE account_recovery_codes SET revoked_at = sqlc.arg(now)::bigint
WHERE user_id = sqlc.arg(user_id) AND used_at = 0 AND revoked_at = 0;

-- name: LoginInsertRecoveryCodes :exec
INSERT INTO account_recovery_codes (id, user_id, code_hash, hash_version, created_at, used_at, revoked_at)
SELECT unnest(@ids::text[]), @user_id::text, unnest(@code_hashes::text[]), 2, @now::bigint, 0, 0;

-- name: LoginRecoveryCodeUsable :one
SELECT EXISTS (SELECT FROM account_recovery_codes WHERE id = $1 AND user_id = $2 AND used_at = 0 AND revoked_at = 0);

-- name: LoginUseRecoveryCode :execrows
-- 影響 1 筆才算成功，同一個復原碼只有一個請求會成功。
UPDATE account_recovery_codes SET used_at = sqlc.arg(now)::bigint
WHERE id = sqlc.arg(id) AND user_id = sqlc.arg(user_id) AND used_at = 0 AND revoked_at = 0;

-- name: LoginRevokeRecoverySessions :exec
UPDATE account_recovery_sessions SET revoked_at = sqlc.arg(now)::bigint
WHERE user_id = sqlc.arg(user_id) AND revoked_at = 0 AND consumed_at = 0;

-- name: LoginInsertRecoverySession :exec
INSERT INTO account_recovery_sessions (id, user_id, code_id, token_hash, ip_address, created_at, expires_at, consumed_at, revoked_at)
VALUES ($1, $2, $3, $4, $5, $6, $7, 0, 0);

-- name: LoginRecoverySession :one
SELECT s.id, s.user_id, s.code_id FROM account_recovery_sessions s
JOIN account_recovery_codes c ON c.id = s.code_id AND c.used_at = 0 AND c.revoked_at = 0
WHERE s.token_hash = sqlc.arg(token_hash) AND s.consumed_at = 0 AND s.revoked_at = 0 AND s.expires_at > sqlc.arg(now)::bigint;

-- name: LoginFinishRecoverySession :execrows
UPDATE account_recovery_sessions SET consumed_at = sqlc.arg(now)::bigint
WHERE id = sqlc.arg(id) AND user_id = sqlc.arg(user_id) AND code_id = sqlc.arg(code_id)
  AND consumed_at = 0 AND revoked_at = 0 AND expires_at > sqlc.arg(now)::bigint;

-- name: LoginSetupState :one
SELECT token_hash, expires_at, consumed_at, completed_at FROM system_bootstrap WHERE id = 1;

-- name: LoginSaveSetupToken :execrows
-- 已經初始化時影響 0 筆，不會重新開放。
INSERT INTO system_bootstrap (id, token_hash, created_at, expires_at, consumed_at, completed_at)
VALUES (1, sqlc.arg(token_hash), sqlc.arg(now)::bigint, sqlc.arg(expires_at)::bigint, 0, 0)
ON CONFLICT (id) DO UPDATE SET token_hash = EXCLUDED.token_hash, created_at = EXCLUDED.created_at, expires_at = EXCLUDED.expires_at
WHERE system_bootstrap.completed_at = 0;

-- name: LoginFinishSetup :execrows
-- 影響 1 筆才算搶到，兩個請求同時完成初始化時只有一個成功。
UPDATE system_bootstrap SET consumed_at = sqlc.arg(now)::bigint, completed_at = sqlc.arg(now)::bigint
WHERE id = 1 AND completed_at = 0 AND consumed_at = 0 AND token_hash = sqlc.arg(token_hash) AND expires_at > sqlc.arg(now)::bigint;

-- name: LoginInsertAdmin :one
-- 每個欄位都填值，不靠預設值：從舊版升級的資料庫預設值不同。
INSERT INTO users (id, email, password_hash, display_name, created_at, role, is_admin, timezone, theme_mode, google_id, google_sub, line_id,
                   apple_id, has_password, avatar_url, token_version, passkey_credentials, updated_at, is_active, admin_role)
VALUES ($1, $2, $3, $4, $5, 'user', 1, 'Asia/Taipei', 'system', '', '', '', '', 0, '', 0, '[]', 0, 1, 'super')
RETURNING *;
