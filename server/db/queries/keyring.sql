-- 對應 lib/keyring.ts 與 lib/rootKekProvider.ts。鎖的名稱必須和 Node 相同，兩邊同時啟動才會互相等待。

-- name: KeyringEnabled :one
SELECT EXISTS (SELECT 1 FROM keyring_control WHERE id = 1 AND enabled = 1);

-- name: KeyringLockInitialize :exec
SELECT pg_advisory_xact_lock(hashtext('assetpilot:keyring:initialize:v1'));

-- name: KeyringLockPhotoSeed :exec
SELECT pg_advisory_xact_lock(hashtext('assetpilot:keyring:photo-seed:v1'));

-- name: KeyringActiveKey :one
SELECT * FROM keyring_keys WHERE purpose = $1 AND status = 'active';

-- name: KeyringUsableKey :one
SELECT * FROM keyring_keys WHERE purpose = $1 AND kid = $2 AND status IN ('active', 'previous');

-- name: KeyringPendingKey :one
SELECT * FROM keyring_keys WHERE purpose = $1 AND kid = $2 AND status = 'pending';

-- name: KeyringLegacyKeys :many
SELECT * FROM keyring_keys
WHERE purpose = $1 AND accept_legacy = 1 AND status IN ('active', 'previous')
ORDER BY created_at DESC;

-- name: KeyringInsertKey :exec
INSERT INTO keyring_keys (kid, purpose, wrapped_key, wrap_iv, wrap_tag, status, accept_legacy, created_at)
VALUES ($1, $2, $3, $4, $5, $6, $7, $8);

-- name: KeyringDeleteKeys :exec
DELETE FROM keyring_keys;

-- name: KeyringEnable :exec
UPDATE keyring_control SET enabled = 1, updated_at = $1 WHERE id = 1;

-- name: KeyringReplaceControl :exec
INSERT INTO keyring_control (id, enabled, created_at, updated_at, root_kek_provider, root_kek_wrapped, root_kek_updated_at)
VALUES (1, 1, sqlc.arg(now), sqlc.arg(now), sqlc.arg(provider), sqlc.arg(wrapped), sqlc.arg(root_updated_at))
ON CONFLICT (id) DO UPDATE SET enabled = 1, updated_at = excluded.updated_at,
  root_kek_provider = excluded.root_kek_provider, root_kek_wrapped = excluded.root_kek_wrapped,
  root_kek_updated_at = excluded.root_kek_updated_at;

-- name: KeyringRootKEK :one
SELECT root_kek_wrapped, root_kek_updated_at,
  (enabled = 1 OR EXISTS (SELECT 1 FROM keyring_keys WHERE status = 'active'))::boolean AS in_use
FROM keyring_control WHERE id = 1;

-- name: KeyringStoreRootKEK :execrows
UPDATE keyring_control
SET root_kek_provider = 'openbao', root_kek_wrapped = sqlc.arg(wrapped), root_kek_updated_at = sqlc.arg(now)
WHERE id = 1 AND root_kek_wrapped = '';

-- name: KeyringRewrapRootKEK :execrows
UPDATE keyring_control SET root_kek_wrapped = sqlc.arg(next), root_kek_updated_at = sqlc.arg(now)
WHERE id = 1 AND root_kek_wrapped = sqlc.arg(current);
