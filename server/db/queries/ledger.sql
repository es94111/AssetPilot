-- name: LedgerEnsurePersonal :exec
INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, is_shared, created_at, updated_at)
SELECT @ledger_id::text, 'Personal ledger', users.id, users.id, 0, @now_ms::bigint, @now_ms::bigint
  FROM users WHERE users.id = @user_id FOR KEY SHARE
ON CONFLICT DO NOTHING;

-- name: LedgerEnsurePersonalOwner :exec
WITH active_user AS MATERIALIZED (SELECT users.id FROM users WHERE users.id = @user_id FOR KEY SHARE)
INSERT INTO ledger_members (ledger_id, user_id, role, joined_at)
SELECT ledger.id, active_user.id, 'owner', @now_ms::bigint
  FROM active_user
  JOIN financial_ledgers ledger ON ledger.owner_user_id = active_user.id
 WHERE ledger.id = @ledger_id AND ledger.is_shared = 0 FOR KEY SHARE OF ledger
ON CONFLICT DO NOTHING;

-- name: LedgerForMember :one
SELECT l.id, l.name, l.data_owner_id, l.is_shared, l.timezone, m.role
  FROM financial_ledgers l
  JOIN ledger_members m ON m.ledger_id = l.id AND m.user_id = @user_id
 WHERE l.id = @ledger_id;

-- name: LedgersOfMember :many
SELECT l.id, l.name, l.is_shared, m.role
  FROM financial_ledgers l
  JOIN ledger_members m ON m.ledger_id = l.id
 WHERE m.user_id = @user_id
 ORDER BY l.is_shared DESC, l.created_at DESC, l.id;

-- name: LedgerLock :exec
SELECT id FROM financial_ledgers WHERE id = @ledger_id FOR UPDATE;

-- name: LedgerMemberRole :one
SELECT role FROM ledger_members WHERE ledger_id = @ledger_id AND user_id = @user_id;

-- name: LedgerInsertAudit :exec
INSERT INTO ledger_audit_log
  (id, ledger_id, actor_user_id, actor_email, actor_role, action, resource_type, resource_id,
   result, ip_address, user_agent, metadata, created_at)
VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13);

-- name: LedgerRecurringVersion :one
SELECT COALESCE(MAX(updated_at), 0)::bigint FROM recurring WHERE user_id = @owner_id;

-- name: LedgerStockRecurringVersion :one
SELECT COUNT(*) AS plans,
       COALESCE(MAX(COALESCE(updated_at, created_at, 0)), 0)::bigint AS updated_at,
       COALESCE(MAX(COALESCE(last_generated, '')), '')::text AS last_generated
  FROM stock_recurring WHERE user_id = @owner_id;
