-- MCP 個人存取憑證（lib/mcpAuth.ts）

-- name: McpAuthActiveCredentials :one
SELECT count(*) FROM mcp_credentials
WHERE user_id = sqlc.arg(user_id) AND COALESCE(revoked_at, 0) = 0 AND (COALESCE(expires_at, 0) = 0 OR expires_at > sqlc.arg(now)::bigint);

-- name: McpAuthInsertCredential :exec
INSERT INTO mcp_credentials (id, user_id, name, token_hash, created_at, last_used_at, expires_at, revoked_at, allow_create, allow_update_note)
VALUES (sqlc.arg(id), sqlc.arg(user_id), sqlc.arg(name), sqlc.arg(token_hash), sqlc.arg(created_at), 0, sqlc.arg(expires_at)::bigint, 0, 0, 0);

-- name: McpAuthUseCredential :one
-- 檢查與更新寫在同一句，撤銷和停用帳號會立刻生效。到期時立即失效。
UPDATE mcp_credentials mc SET last_used_at = sqlc.arg(now)::bigint
FROM users u
WHERE mc.token_hash = sqlc.arg(token_hash) AND u.id = mc.user_id AND u.is_active = 1
  AND COALESCE(mc.revoked_at, 0) = 0 AND (COALESCE(mc.expires_at, 0) = 0 OR mc.expires_at > sqlc.arg(now)::bigint)
RETURNING mc.id, mc.user_id, mc.name, mc.allow_create, mc.allow_update_note, mc.read_tools;

-- name: McpAuthListCredentials :many
SELECT id, name, created_at, last_used_at, expires_at, revoked_at, allow_create, allow_update_note, read_tools
FROM mcp_credentials WHERE user_id = $1 ORDER BY created_at DESC;

-- name: McpAuthRevokeCredential :execrows
UPDATE mcp_credentials SET revoked_at = sqlc.arg(now)::bigint
WHERE id = sqlc.arg(id) AND user_id = sqlc.arg(user_id) AND COALESCE(revoked_at, 0) = 0;

-- name: McpAuthSetCredentialPermissions :one
-- 沒有送的權限傳 NULL，維持原狀。
UPDATE mcp_credentials
SET expires_at = COALESCE(sqlc.narg(new_expiry)::bigint, expires_at),
    read_tools = COALESCE(sqlc.narg(tools)::text, read_tools),
    allow_create = COALESCE(sqlc.narg(allow_create)::bigint, allow_create),
    allow_update_note = COALESCE(sqlc.narg(allow_update_note)::bigint, allow_update_note)
WHERE id = sqlc.arg(id) AND user_id = sqlc.arg(user_id) AND COALESCE(revoked_at, 0) = 0 AND (COALESCE(expires_at,0)=0 OR expires_at > sqlc.arg(now)::bigint)
RETURNING id, name, created_at, last_used_at, expires_at, revoked_at, allow_create, allow_update_note, read_tools;

-- MCP 的 OAuth（lib/mcpOAuth.ts）

-- name: McpAuthClient :one
SELECT * FROM mcp_oauth_clients WHERE client_id = $1;

-- name: McpAuthClientCount :one
SELECT count(*) FROM mcp_oauth_clients;

-- name: McpAuthInsertClient :exec
INSERT INTO mcp_oauth_clients (
  client_id, client_id_issued_at, redirect_uris, token_endpoint_auth_method, client_secret_hash, client_secret_expires_at,
  jwks_uri, token_endpoint_auth_signing_alg, grant_types, response_types, client_name, client_uri, logo_uri, scope, created_at
) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15);

-- name: McpAuthPruneAssertions :exec
DELETE FROM mcp_oauth_client_assertions WHERE expires_at < $1;

-- name: McpAuthInsertAssertion :execrows
INSERT INTO mcp_oauth_client_assertions (client_id, jti, expires_at, created_at)
VALUES ($1, $2, $3, $4) ON CONFLICT (client_id, jti) DO NOTHING;

-- name: McpAuthPruneCodes :exec
DELETE FROM mcp_oauth_authorization_codes WHERE expires_at < $1;

-- name: McpAuthPruneTokens :exec
DELETE FROM mcp_oauth_tokens
WHERE expires_at < sqlc.arg(before)::bigint OR (revoked_at > 0 AND revoked_at < sqlc.arg(before)::bigint);

-- name: McpAuthPruneClients :exec
DELETE FROM mcp_oauth_clients c
WHERE c.created_at < $1
  AND NOT EXISTS (SELECT 1 FROM mcp_oauth_authorization_codes a WHERE a.client_id = c.client_id)
  AND NOT EXISTS (SELECT 1 FROM mcp_oauth_tokens t WHERE t.client_id = c.client_id);

-- name: McpAuthInsertCode :exec
INSERT INTO mcp_oauth_authorization_codes (
  code_hash, user_id, client_id, client_name, redirect_uri, code_challenge, resource, scope, created_at, expires_at, consumed_at
) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, 0);

-- name: McpAuthCodeOwner :one
SELECT user_id FROM mcp_oauth_authorization_codes WHERE code_hash = $1;

-- name: McpAuthCode :one
SELECT * FROM mcp_oauth_authorization_codes WHERE code_hash = $1;

-- name: McpAuthConsumeCode :execrows
UPDATE mcp_oauth_authorization_codes SET consumed_at = sqlc.arg(now)::bigint
WHERE code_hash = sqlc.arg(code_hash) AND consumed_at = 0;

-- name: McpAuthUserActive :one
SELECT EXISTS (SELECT 1 FROM users WHERE id = $1 AND is_active = 1);

-- name: McpAuthHasLiveToken :one
SELECT EXISTS (
  SELECT 1 FROM mcp_oauth_tokens
  WHERE user_id = sqlc.arg(user_id) AND client_id = sqlc.arg(client_id) AND COALESCE(revoked_at, 0) = 0 AND expires_at > sqlc.arg(now)::bigint
);

-- name: McpAuthInsertToken :exec
INSERT INTO mcp_oauth_tokens (
  token_hash, token_type, family_id, user_id, client_id, client_name, resource, scope,
  issued_at, expires_at, revoked_at, replaced_by_hash, last_used_at
) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, 0, '', 0);

-- name: McpAuthSaveConnection :exec
-- 原本的授權都失效後重新連線時，寫入權限要重新由使用者開啟。
INSERT INTO mcp_oauth_connections (user_id, client_id, client_name, allow_create, allow_update_note, first_connected_at, last_used_at)
VALUES (sqlc.arg(user_id), sqlc.arg(client_id), sqlc.arg(client_name), 0, 0, sqlc.arg(now)::bigint, sqlc.arg(now)::bigint)
ON CONFLICT (user_id, client_id) DO UPDATE SET
  read_tools = CASE WHEN sqlc.arg(keep_permissions)::boolean THEN mcp_oauth_connections.read_tools ELSE '*' END,
  expires_at = CASE WHEN sqlc.arg(keep_permissions)::boolean THEN mcp_oauth_connections.expires_at ELSE 0 END,
  client_name = EXCLUDED.client_name, last_used_at = EXCLUDED.last_used_at,
  allow_create = CASE WHEN sqlc.arg(keep_permissions)::boolean THEN mcp_oauth_connections.allow_create ELSE 0 END,
  allow_update_note = CASE WHEN sqlc.arg(keep_permissions)::boolean THEN mcp_oauth_connections.allow_update_note ELSE 0 END;

-- name: McpAuthTokenOwner :one
SELECT user_id, client_id, family_id FROM mcp_oauth_tokens WHERE token_hash = $1;

-- name: McpAuthRefreshToken :one
SELECT t.family_id, t.user_id, t.client_id, t.client_name, t.resource, t.scope, t.expires_at, t.revoked_at, t.replaced_by_hash,
  COALESCE(u.is_active, 0)::bigint AS user_is_active, COALESCE(c.expires_at,0)::bigint AS grant_expiry
FROM mcp_oauth_tokens t LEFT JOIN users u ON u.id = t.user_id
LEFT JOIN mcp_oauth_connections c ON c.user_id=t.user_id AND c.client_id=t.client_id
WHERE t.token_hash = $1 AND t.token_type = 'refresh';

-- name: McpAuthRotateRefreshToken :execrows
UPDATE mcp_oauth_tokens SET revoked_at = sqlc.arg(now)::bigint, replaced_by_hash = sqlc.arg(replaced_by)::text
WHERE token_hash = sqlc.arg(token_hash) AND token_type = 'refresh' AND COALESCE(revoked_at, 0) = 0;

-- name: McpAuthRevokeFamily :exec
UPDATE mcp_oauth_tokens SET revoked_at = sqlc.arg(now)::bigint
WHERE family_id = sqlc.arg(family_id) AND COALESCE(revoked_at, 0) = 0;

-- name: McpAuthUseAccessToken :one
-- 檢查與更新寫在同一句，撤銷和停用帳號會立刻生效。
WITH used AS (
  UPDATE mcp_oauth_tokens t SET last_used_at = sqlc.arg(now)::bigint
  FROM users u
  WHERE t.token_hash = sqlc.arg(token_hash) AND t.token_type = 'access' AND t.resource = sqlc.arg(resource)
    AND t.scope IN (sqlc.arg(scope)::text, '') AND COALESCE(t.revoked_at, 0) = 0 AND t.expires_at > sqlc.arg(now)::bigint
    AND u.id = t.user_id AND u.is_active = 1
  RETURNING t.family_id, t.user_id, t.client_id, t.client_name
)
SELECT used.family_id, used.user_id, used.client_id, used.client_name,
  COALESCE(c.allow_create, 0)::bigint AS allow_create, COALESCE(c.allow_update_note, 0)::bigint AS allow_update_note,
  COALESCE(c.read_tools, '*')::text AS read_tools
FROM used LEFT JOIN mcp_oauth_connections c ON c.user_id = used.user_id AND c.client_id = used.client_id
WHERE COALESCE(c.expires_at,0)=0 OR c.expires_at > sqlc.arg(now)::bigint;

-- name: McpAuthListConnections :many
SELECT c.client_id, c.client_name, c.allow_create, c.allow_update_note, c.first_connected_at, c.last_used_at, c.read_tools, c.expires_at
FROM mcp_oauth_connections c
WHERE c.user_id = sqlc.arg(user_id) AND (c.expires_at = 0 OR c.expires_at > sqlc.arg(now)::bigint) AND EXISTS (
  SELECT 1 FROM mcp_oauth_tokens t
  WHERE t.user_id = c.user_id AND t.client_id = c.client_id AND COALESCE(t.revoked_at, 0) = 0 AND t.expires_at > sqlc.arg(now)::bigint
)
ORDER BY c.last_used_at DESC;

-- name: McpAuthSetConnectionPermissions :one
-- 沒有送的權限傳 NULL，維持原狀。到期的連線不能延長。
UPDATE mcp_oauth_connections
SET expires_at = COALESCE(sqlc.narg(new_expiry)::bigint, expires_at),
    read_tools = COALESCE(sqlc.narg(tools)::text, read_tools),
    allow_create = COALESCE(sqlc.narg(allow_create)::bigint, allow_create),
    allow_update_note = COALESCE(sqlc.narg(allow_update_note)::bigint, allow_update_note)
WHERE user_id = sqlc.arg(user_id) AND client_id = sqlc.arg(client_id) AND (expires_at = 0 OR expires_at > sqlc.arg(now)::bigint)
RETURNING client_id, client_name, allow_create, allow_update_note, first_connected_at, last_used_at, read_tools, expires_at;

-- 復原帳號時撤銷所有 AI 工具（lib/accountRecovery.ts）。呼叫前要先鎖住使用者。

-- name: McpAuthRevokeAllCredentials :execrows
UPDATE mcp_credentials SET revoked_at = sqlc.arg(now)::bigint
WHERE user_id = sqlc.arg(user_id) AND COALESCE(revoked_at, 0) = 0
  AND (COALESCE(expires_at, 0) = 0 OR expires_at >= sqlc.arg(now)::bigint);

-- name: McpAuthRevokeAllTokens :one
-- 回傳失去授權的 AI 工具數，同一個工具有很多權杖也只算一個。
WITH revoked AS (
  UPDATE mcp_oauth_tokens SET revoked_at = sqlc.arg(now)::bigint
  WHERE user_id = sqlc.arg(user_id) AND COALESCE(revoked_at, 0) = 0 AND expires_at > sqlc.arg(now)::bigint
  RETURNING client_id
)
SELECT count(DISTINCT client_id) FROM revoked;

-- name: McpAuthConsumeAllCodes :exec
UPDATE mcp_oauth_authorization_codes SET consumed_at = sqlc.arg(now)::bigint
WHERE user_id = sqlc.arg(user_id) AND COALESCE(consumed_at, 0) = 0;

-- name: McpAuthForgetConnections :exec
DELETE FROM mcp_oauth_connections WHERE user_id = $1;

-- 使用者中斷一個 AI 工具。呼叫前要先用 lockGrants 上鎖。

-- name: McpAuthRevokeClientTokens :execrows
UPDATE mcp_oauth_tokens SET revoked_at = sqlc.arg(now)::bigint
WHERE user_id = sqlc.arg(user_id) AND client_id = sqlc.arg(client_id) AND COALESCE(revoked_at, 0) = 0;

-- name: McpAuthConsumeClientCodes :exec
UPDATE mcp_oauth_authorization_codes SET consumed_at = sqlc.arg(now)::bigint
WHERE user_id = sqlc.arg(user_id) AND client_id = sqlc.arg(client_id) AND COALESCE(consumed_at, 0) = 0;

-- name: McpAuthForgetConnection :execrows
DELETE FROM mcp_oauth_connections WHERE user_id = sqlc.arg(user_id) AND client_id = sqlc.arg(client_id);
