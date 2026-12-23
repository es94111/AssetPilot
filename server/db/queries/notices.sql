-- name: NoticesSettings :one
SELECT * FROM notification_ai_settings WHERE id = 1;

-- name: NoticesSaveSettings :execrows
-- 版本不同時不寫入，回傳 0 筆。兩個人同時第一次設定時，後到的也會因為版本不同而失敗。
INSERT INTO notification_ai_settings (id, endpoint, model, key_encrypted, enabled, revision, version)
VALUES (1, @endpoint, @model, @key_encrypted, @enabled, @revision, @version)
ON CONFLICT (id) DO UPDATE SET endpoint = EXCLUDED.endpoint, model = EXCLUDED.model, key_encrypted = EXCLUDED.key_encrypted,
  enabled = EXCLUDED.enabled, revision = EXCLUDED.revision, version = EXCLUDED.version
WHERE notification_ai_settings.version = @previous::bigint;

-- name: NoticesGrant :execrows
-- 登入狀態在同一句裡確認。登入剛被撤銷或帳號剛改過密碼時不會發出憑證。
INSERT INTO notification_capture_grants (session_id, token_hash, token_version, revision)
SELECT l.id, @token_hash::text, @token_version::bigint, @revision::text
FROM login_sessions l JOIN users u ON l.user_id = u.id
WHERE l.id = @session_id AND l.user_id = @user_id AND l.device_id = @device_id::text AND l.revoked_at = 0
  AND u.is_active = 1 AND COALESCE(u.token_version, 0) = @token_version::bigint
ON CONFLICT (session_id) DO UPDATE SET token_hash = EXCLUDED.token_hash, token_version = EXCLUDED.token_version, revision = EXCLUDED.revision;

-- name: NoticesRevoke :exec
DELETE FROM notification_capture_grants WHERE session_id = @session_id;

-- name: NoticesCapture :one
SELECT c.revision, c.token_version AS grant_version, l.expires_at, l.last_seen_at,
  u.id AS user_id, u.is_active, u.timezone, u.token_version
FROM notification_capture_grants c
JOIN login_sessions l ON l.id = c.session_id
JOIN users u ON l.user_id = u.id
WHERE c.token_hash = @token_hash AND l.revoked_at = 0;
