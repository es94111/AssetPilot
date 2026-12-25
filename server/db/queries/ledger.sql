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
-- FOR NO KEY UPDATE 只和成員、邀請、改名與刪除排隊，不擋住一般的寫入（store.HoldOwner 用 FOR KEY SHARE）。
SELECT id FROM financial_ledgers WHERE id = @ledger_id FOR NO KEY UPDATE;

-- name: LedgerMemberRole :one
SELECT role FROM ledger_members WHERE ledger_id = @ledger_id AND user_id = @user_id;

-- name: LedgerInsertAudit :exec
INSERT INTO ledger_audit_log
  (id, ledger_id, actor_user_id, actor_email, actor_role, action, resource_type, resource_id,
   result, ip_address, user_agent, metadata, created_at)
VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13);

-- name: LedgerRecurringVersion :one
-- 筆數也要看。還原備份會加入比較舊的固定收支，最大的更新時間不會變。
SELECT COUNT(*) AS plans, COALESCE(MAX(updated_at), 0)::bigint AS updated_at FROM recurring WHERE user_id = @owner_id;

-- name: LedgerStockRecurringVersion :one
SELECT COUNT(*) AS plans,
       COALESCE(MAX(COALESCE(updated_at, created_at, 0)), 0)::bigint AS updated_at,
       COALESCE(MAX(COALESCE(last_generated, '')), '')::text AS last_generated
  FROM stock_recurring WHERE user_id = @owner_id;

-- name: LedgerStockRecurringLastAudit :one
-- unchanged 代表這筆稽核之後，計畫沒有任何進度或修改。
SELECT a.result, a.metadata, (a.created_at >= COALESCE((SELECT max(r.updated_at) FROM stock_recurring r WHERE r.user_id = @owner_id), 0))::boolean AS unchanged
  FROM ledger_audit_log a
 WHERE a.ledger_id = @ledger_id AND a.action = 'stock_recurring.generated'
 ORDER BY a.created_at DESC, a.id DESC LIMIT 1;

-- name: LedgerList :many
SELECT l.id, l.name, l.is_shared, l.owner_user_id, l.created_at, l.timezone, m.role,
       (SELECT COUNT(*) FROM ledger_members members WHERE members.ledger_id = l.id) AS member_count
  FROM financial_ledgers l
  JOIN ledger_members m ON m.ledger_id = l.id
 WHERE m.user_id = @user_id
 ORDER BY l.is_shared DESC, l.created_at DESC, l.id;

-- name: LedgerCreate :exec
INSERT INTO financial_ledgers
  (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at, updated_at)
VALUES (@id, @name, @owner_id, @data_owner_id, @timezone, 1, @now_ms, @now_ms);

-- name: LedgerAddMember :exec
INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES (@ledger_id, @user_id, @role, @joined_at);

-- name: LedgerLockShared :one
SELECT is_shared FROM financial_ledgers WHERE id = @ledger_id FOR NO KEY UPDATE;

-- name: LedgerSeal :one
-- 刪除前等所有進行中的寫入（store.HoldOwner）做完。
SELECT id FROM financial_ledgers WHERE id = @ledger_id FOR UPDATE;

-- name: LedgerName :one
SELECT name FROM financial_ledgers WHERE id = @ledger_id;

-- name: LedgerRename :exec
UPDATE financial_ledgers SET name = @name, updated_at = @now_ms WHERE id = @id;

-- name: LedgerMemberCount :one
SELECT COUNT(*) FROM ledger_members WHERE ledger_id = @ledger_id;

-- name: LedgerMemberList :many
SELECT u.id, u.email, u.display_name, m.role, m.joined_at
  FROM ledger_members m
  JOIN users u ON u.id = m.user_id
 WHERE m.ledger_id = @ledger_id
 ORDER BY CASE m.role WHEN 'owner' THEN 0 WHEN 'editor' THEN 1 ELSE 2 END, m.joined_at, u.display_name;

-- name: LedgerMemberDetail :one
SELECT m.role, u.email, COALESCE(u.is_active, 0)::bigint AS is_active
  FROM ledger_members m
  JOIN users u ON u.id = m.user_id
 WHERE m.ledger_id = @ledger_id AND m.user_id = @user_id;

-- name: LedgerHasMemberEmail :one
SELECT EXISTS (SELECT 1 FROM ledger_members m JOIN users u ON u.id = m.user_id
                WHERE m.ledger_id = @ledger_id AND LOWER(u.email) = @email::text);

-- name: LedgerSetRole :exec
UPDATE ledger_members SET role = @role WHERE ledger_id = @ledger_id AND user_id = @user_id;

-- name: LedgerRemoveMember :exec
DELETE FROM ledger_members WHERE ledger_id = @ledger_id AND user_id = @user_id AND role <> 'owner';

-- name: LedgerSetOwner :execrows
UPDATE financial_ledgers SET owner_user_id = @new_owner, updated_at = @now_ms
 WHERE id = @ledger_id AND owner_user_id = @old_owner;

-- name: LedgerPendingInvitations :many
SELECT id, email, role, created_at, expires_at
  FROM ledger_invitations
 WHERE ledger_id = @ledger_id AND accepted_at = 0 AND revoked_at = 0 AND expires_at > @now_ms
 ORDER BY created_at DESC;

-- name: LedgerInvitationsSentSince :one
SELECT COUNT(*) FROM ledger_invitations WHERE invited_by = @user_id::text AND created_at >= @since;

-- name: LedgerInvite :exec
INSERT INTO ledger_invitations
  (id, ledger_id, email, role, token_hash, invited_by, created_at, expires_at, accepted_at, revoked_at)
VALUES (@id, @ledger_id, @email, @role, @token_hash, @invited_by::text, @created_at, @expires_at, 0, 0);

-- name: LedgerRevokeInvitation :execrows
UPDATE ledger_invitations SET revoked_at = @now_ms
 WHERE id = @id AND ledger_id = @ledger_id AND accepted_at = 0 AND revoked_at = 0;

-- name: LedgerRevokeUndelivered :exec
UPDATE ledger_invitations SET revoked_at = @now_ms WHERE id = @id AND accepted_at = 0;

-- name: LedgerRevokeInvitationsTo :exec
UPDATE ledger_invitations SET revoked_at = @now_ms
 WHERE ledger_id = @ledger_id AND email = @email AND accepted_at = 0 AND revoked_at = 0;

-- name: LedgerInvitationByToken :one
SELECT id, ledger_id, email, role
  FROM ledger_invitations
 WHERE token_hash = @token_hash AND accepted_at = 0 AND revoked_at = 0 AND expires_at > @now_ms;

-- name: LedgerAcceptInvitation :execrows
UPDATE ledger_invitations SET accepted_at = @now_ms
 WHERE id = @id AND accepted_at = 0 AND revoked_at = 0 AND expires_at > @now_ms;

-- name: LedgerAuditLog :many
SELECT id, actor_user_id, actor_email, actor_role, action, resource_type,
       resource_id, result, ip_address, user_agent, metadata, created_at
  FROM ledger_audit_log
 WHERE ledger_id = @ledger_id
 ORDER BY created_at DESC, id DESC
 LIMIT @max_rows;

-- name: LedgerUserEmail :one
SELECT COALESCE(email, '')::text FROM users WHERE id = @id;
