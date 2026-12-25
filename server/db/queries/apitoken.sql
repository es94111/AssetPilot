-- name: ApiTokenByHash :one
SELECT t.id, t.user_id, t.name, t.scopes, t.expires_at, t.revoked_at, u.is_active
  FROM api_tokens t
  JOIN users u ON u.id = t.user_id
 WHERE t.token_hash = @token_hash;

-- name: ApiTokenTouch :exec
-- 同一個權杖的大量請求會更新同一列。別人正在寫入時直接略過，不排隊等待，
-- 對方寫入的時間和這次幾乎相同。
UPDATE api_tokens SET last_used_at = @now_ms::bigint
 WHERE id = (SELECT t.id FROM api_tokens t WHERE t.id = @id FOR NO KEY UPDATE SKIP LOCKED);

-- name: ApiTokenCountActive :one
SELECT count(*) FROM api_tokens
 WHERE user_id = @user_id AND COALESCE(revoked_at, 0) = 0 AND (COALESCE(expires_at, 0) = 0 OR expires_at > @now_ms::bigint);

-- name: ApiTokenInsert :exec
INSERT INTO api_tokens
  (id, user_id, name, token_hash, token_prefix, scopes, created_at, last_used_at, expires_at, revoked_at)
VALUES (@id, @user_id, @name, @token_hash, @token_prefix, @scopes, @created_at, 0, @expires_at::bigint, 0);

-- name: ApiTokenList :many
SELECT id, name, token_prefix, scopes, created_at, last_used_at, expires_at, revoked_at
  FROM api_tokens WHERE user_id = @user_id ORDER BY created_at DESC;

-- name: ApiTokenEdit :one
UPDATE api_tokens SET scopes = COALESCE(sqlc.narg(new_scopes)::text, scopes),
    expires_at = COALESCE(sqlc.narg(new_expiry)::bigint, expires_at)
 WHERE id = @id AND user_id = @user_id AND COALESCE(revoked_at, 0) = 0
   AND (COALESCE(expires_at, 0) = 0 OR expires_at > @now_ms::bigint)
RETURNING id, name, token_prefix, scopes, created_at, last_used_at, expires_at, revoked_at;

-- name: ApiTokenRevoke :one
UPDATE api_tokens SET revoked_at = @now_ms::bigint
 WHERE id = @id AND user_id = @user_id AND COALESCE(revoked_at, 0) = 0
RETURNING id, name, token_prefix, scopes, created_at, last_used_at, expires_at, revoked_at;

-- name: ApiTokenLive :one
SELECT EXISTS (SELECT FROM api_tokens WHERE id = @id AND COALESCE(revoked_at, 0) = 0);

-- name: ApiTokenRevokeAll :execrows
-- 只動仍然有效的，回傳的筆數才是使用者失去的權杖數。剛好到期的那一毫秒仍有效。
UPDATE api_tokens SET revoked_at = @now_ms::bigint
 WHERE user_id = @user_id AND COALESCE(revoked_at, 0) = 0
   AND (COALESCE(expires_at, 0) = 0 OR expires_at >= @now_ms::bigint);

-- name: ApiTokenUser :one
SELECT id, email, display_name, timezone FROM users WHERE id = @id;
