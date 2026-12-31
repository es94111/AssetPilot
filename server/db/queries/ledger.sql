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

-- name: LedgerOwner :one
SELECT u.id, u.email, COALESCE(u.timezone, '')::text AS timezone, l.name AS ledger_name
  FROM financial_ledgers l JOIN users u ON u.id = l.owner_user_id
 WHERE l.id = @ledger_id;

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
-- 信箱的比對方式和 auth.Mailbox 相同。
SELECT EXISTS (SELECT 1 FROM ledger_members m JOIN users u ON u.id = m.user_id
                WHERE m.ledger_id = @ledger_id
                  AND CASE WHEN LOWER(u.email) ~ '^[^@]+@(gmail|googlemail)\.com$' THEN REPLACE(split_part(split_part(LOWER(u.email), '@', 1), '+', 1), '.', '') || '@gmail.com' ELSE LOWER(u.email) END = @mailbox::text);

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

-- name: LedgerSentInvitations :many
-- 等待中的，加上 @since 以後過期或被拒絕的。過期與被拒絕的只列那個信箱最後的一份，之後又邀請過就不列。
-- 同一個 Gmail 換一種寫法再邀請，也是同一個人。
SELECT i.id, i.email, i.role, i.created_at, i.expires_at, i.declined_at
  FROM (SELECT l.id, l.email, l.role, l.created_at, l.expires_at, l.declined_at, l.accepted_at, l.revoked_at, row_number() OVER (PARTITION BY CASE WHEN l.email ~ '^[^@]+@(gmail|googlemail)\.com$' THEN REPLACE(split_part(split_part(l.email, '@', 1), '+', 1), '.', '') || '@gmail.com' ELSE l.email END
                                       ORDER BY l.created_at DESC, l.id) AS place
          FROM ledger_invitations l WHERE l.ledger_id = @ledger_id) i
 WHERE i.accepted_at = 0
   AND (i.revoked_at = 0 AND i.expires_at > @now_ms::bigint
        OR (i.revoked_at = 0 OR i.declined_at > 0) AND i.expires_at > @since::bigint AND i.place = 1)
 ORDER BY i.created_at DESC, i.id;

-- name: LedgerInvitationsSentSince :one
-- total 是這個人寄出的，to_inbox 是其中寄給這個人的，received 是這個人從所有人收到的。
-- 算次數時，任何網域都不看加號後面的字（inbox）。大部分的郵件服務會送到同一個人，擋錯的代價也很小。
-- notified_at 是這個人今天最後一次推播給這個信箱的時間，沒有就是 0。
SELECT COUNT(*) FILTER (WHERE i.invited_by = @user_id::text AND i.created_at >= @hour::bigint) AS total,
       COUNT(*) FILTER (WHERE i.invited_by = @user_id::text AND i.inbox = @inbox::text) AS to_inbox,
       COUNT(*) FILTER (WHERE i.inbox = @inbox::text) AS received,
       COALESCE(MAX(i.notified_at) FILTER (WHERE i.invited_by = @user_id::text AND i.mailbox = @mailbox::text AND i.notified_at >= @day::bigint), 0)::bigint AS notified_at
  FROM (SELECT m.invited_by, m.created_at, m.notified_at, m.mailbox, split_part(split_part(m.mailbox, '@', 1), '+', 1) || '@' || split_part(m.mailbox, '@', 2) AS inbox
          FROM (SELECT invited_by, created_at, notified_at, CASE WHEN email ~ '^[^@]+@(gmail|googlemail)\.com$' THEN REPLACE(split_part(split_part(email, '@', 1), '+', 1), '.', '') || '@gmail.com' ELSE email END AS mailbox
                  FROM ledger_invitations WHERE created_at >= @day::bigint) m) i;

-- name: LedgerInvite :exec
INSERT INTO ledger_invitations
  (id, ledger_id, email, role, token_hash, invited_by, created_at, expires_at, accepted_at, revoked_at, notified_at, reminded_at)
VALUES (@id, @ledger_id, @email, @role, @token_hash, @invited_by::text, @created_at, @expires_at, 0, 0, @notified_at, @reminded_at);

-- name: LedgerRevokeInvitation :execrows
UPDATE ledger_invitations SET revoked_at = @now_ms
 WHERE id = @id AND ledger_id = @ledger_id AND accepted_at = 0 AND revoked_at = 0;

-- name: LedgerRevokeInvitationsTo :many
-- 回傳還沒過期的那些有沒有推播、提醒過。重寄是同一個邀請，不能因此再通知一次。
UPDATE ledger_invitations SET revoked_at = @now_ms
 WHERE ledger_id = @ledger_id AND accepted_at = 0 AND revoked_at = 0
   AND CASE WHEN email ~ '^[^@]+@(gmail|googlemail)\.com$' THEN REPLACE(split_part(split_part(email, '@', 1), '+', 1), '.', '') || '@gmail.com' ELSE email END = @mailbox::text
RETURNING (CASE WHEN expires_at > @now_ms THEN notified_at ELSE 0 END)::bigint AS notified_at,
          (CASE WHEN expires_at > @now_ms THEN reminded_at ELSE 0 END)::bigint AS reminded_at;

-- name: LedgerInvitationByToken :one
-- 不看狀態，由呼叫端決定要告訴對方多少。
SELECT * FROM ledger_invitations WHERE token_hash = @token_hash;

-- name: LedgerInvitationByID :one
SELECT * FROM ledger_invitations WHERE id = @id;

-- name: LedgerInvitationNewest :one
-- 收回以後又重寄時，舊連結改看同一本帳、同一個信箱最新的那一份。
SELECT * FROM ledger_invitations
 WHERE ledger_id = @ledger_id AND CASE WHEN email ~ '^[^@]+@(gmail|googlemail)\.com$' THEN REPLACE(split_part(split_part(email, '@', 1), '+', 1), '.', '') || '@gmail.com' ELSE email END = @mailbox::text
 ORDER BY created_at DESC, revoked_at = 0 DESC, id LIMIT 1;

-- name: LedgerInvitationParties :one
-- 邀請的人已經刪除帳號時，改列現在的擁有者。
SELECT l.name AS ledger_name, COALESCE(p.display_name, '')::text AS inviter_name, COALESCE(p.email, '')::text AS inviter_email,
       COALESCE(p.timezone, '')::text AS inviter_timezone, COALESCE(p.email_verified_at, 0) > 0 AS inviter_confirmed
  FROM ledger_invitations i
  JOIN financial_ledgers l ON l.id = i.ledger_id
  LEFT JOIN users p ON p.id = COALESCE(i.invited_by, l.owner_user_id)
 WHERE i.id = @id;

-- name: LedgerInvitationsFor :many
-- 寄給這個信箱、還沒回覆的邀請，已經是成員的不列。
SELECT i.id, i.role, i.created_at, i.expires_at, l.name AS ledger_name,
       COALESCE(p.display_name, '')::text AS inviter_name, COALESCE(p.email, '')::text AS inviter_email
  FROM ledger_invitations i
  JOIN financial_ledgers l ON l.id = i.ledger_id AND l.is_shared = 1
  LEFT JOIN users p ON p.id = COALESCE(i.invited_by, l.owner_user_id)
 WHERE i.accepted_at = 0 AND i.revoked_at = 0 AND i.expires_at > @now_ms
   AND CASE WHEN i.email ~ '^[^@]+@(gmail|googlemail)\.com$' THEN REPLACE(split_part(split_part(i.email, '@', 1), '+', 1), '.', '') || '@gmail.com' ELSE i.email END = @mailbox::text
   AND NOT EXISTS (SELECT 1 FROM ledger_members m WHERE m.ledger_id = l.id AND m.user_id = @user_id)
 ORDER BY i.created_at DESC, i.id LIMIT 50;

-- name: LedgerRecentJoins :many
-- 最近用邀請加入我的帳本的人。看過了沒有由裝置自己記。帳本移交給我時，原本的擁有者不算。
SELECT l.id AS ledger_id, l.name AS ledger_name, COALESCE(u.display_name, '')::text AS name, u.email, m.joined_at
  FROM financial_ledgers l
  JOIN ledger_members m ON m.ledger_id = l.id AND m.user_id <> l.owner_user_id AND m.joined_at > @since
  JOIN users u ON u.id = m.user_id
 WHERE l.owner_user_id = @user_id AND l.is_shared = 1
   AND EXISTS (SELECT 1 FROM ledger_invitations i WHERE i.ledger_id = l.id AND i.accepted_at = m.joined_at)
 ORDER BY m.joined_at DESC, u.id LIMIT 20;

-- name: LedgerDeclineInvitation :execrows
-- 同時寫 revoked_at：信裡的連結跟著失效，退回沒有 declined_at 的上一版時也不會變回等待中。
UPDATE ledger_invitations SET declined_at = @now_ms, revoked_at = @now_ms
 WHERE id = @id AND accepted_at = 0 AND revoked_at = 0 AND expires_at > @now_ms;

-- name: LedgerForgetDeletedInvitations :exec
-- 帳本已經刪除、只為了計算寄信次數留下來的邀請，見 UserDataKeepRecentInvitations。
DELETE FROM ledger_invitations WHERE token_hash LIKE 'deleted:%' AND created_at < @day::bigint;

-- name: LedgerClaimReminder :one
-- 先登記再寄。幾個執行個體同時執行時，每一份只有一個領得到。邀請的人停用或刪除帳號時不寄。
-- 寄失敗過的隔一陣子再試，而且排在後面；沒試過的隨機挑。幾個寄不出去的信箱才不會一直擋在別人前面。
-- 同一個信箱一天最多一封，好幾個人邀請他也一樣，其餘的明天再寄。
UPDATE ledger_invitations SET reminded_at = @now_ms
 WHERE id = (SELECT i.id FROM ledger_invitations i JOIN users p ON p.id = i.invited_by AND p.is_active = 1
              WHERE i.reminded_at = 0 AND i.accepted_at = 0 AND i.revoked_at = 0 AND i.created_at <= @due AND i.expires_at > @latest
                AND i.reminder_failed_at <= @retry
                AND CASE WHEN i.email ~ '^[^@]+@(gmail|googlemail)\.com$' THEN REPLACE(split_part(split_part(i.email, '@', 1), '+', 1), '.', '') || '@gmail.com' ELSE i.email END <> ALL
                    (SELECT CASE WHEN o.email ~ '^[^@]+@(gmail|googlemail)\.com$' THEN REPLACE(split_part(split_part(o.email, '@', 1), '+', 1), '.', '') || '@gmail.com' ELSE o.email END FROM ledger_invitations o WHERE o.reminded_at > @quiet_since::bigint)
              ORDER BY i.reminder_failed_at, random() LIMIT 1 FOR UPDATE OF i SKIP LOCKED)
RETURNING *;

-- name: LedgerReleaseReminders :exec
UPDATE ledger_invitations SET reminded_at = 0, reminder_failed_at = @now_ms WHERE id = ANY(@ids::text[]);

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
