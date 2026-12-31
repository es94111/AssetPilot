-- name: UserDataLockUser :exec
SELECT id FROM users WHERE id = $1 FOR UPDATE;

-- name: UserDataOwnsSharedLedger :one
SELECT EXISTS (SELECT 1 FROM financial_ledgers WHERE owner_user_id = $1 AND is_shared = 1);

-- name: UserDataAnonymizeAttempts :exec
-- 停用的帳號、第三方登入失敗時只記下信箱，沒有使用者編號，也要一起處理。
UPDATE login_attempt_logs SET user_id = '', email = sqlc.arg(hashed_email)::text
WHERE is_success IS DISTINCT FROM 1
  AND (user_id = sqlc.arg(user_id)::text OR COALESCE(user_id, '') = '' AND email = sqlc.arg(email)::text AND email <> '');

-- name: UserDataDeleteAttempts :exec
DELETE FROM login_attempt_logs WHERE user_id = sqlc.arg(user_id)::text;

-- name: UserDataReportTargets :one
SELECT report_schedule_user_ids FROM system_settings WHERE id = 1 FOR UPDATE;

-- name: UserDataSetReportTargets :exec
UPDATE system_settings SET report_schedule_user_ids = sqlc.arg(targets)::text WHERE id = 1;

-- name: UserDataDeleteLedgers :exec
DELETE FROM financial_ledgers WHERE owner_user_id = $1 AND is_shared = 0;

-- name: UserDataKeepRecentInvitations :exec
-- 刪除帳本以前，把今天寄出的邀請改掛在擁有者的個人帳本並收回。寄信次數是數邀請有幾份，不留著的話，
-- 一直建立帳本、邀請、刪除，就能一直寄給同一個人。信裡的連結和帳本一起消失，所以權杖也換掉。
-- 滿一天就用不到了，由 LedgerForgetDeletedInvitations 刪除。
UPDATE ledger_invitations SET ledger_id = p.id, revoked_at = GREATEST(revoked_at, @now_ms::bigint), token_hash = 'deleted:' || ledger_invitations.id
  FROM financial_ledgers p
 WHERE ledger_id = @ledger_id AND ledger_invitations.created_at >= @since::bigint AND p.owner_user_id = @owner_id AND p.is_shared = 0;

-- name: UserDataDeleteLedger :exec
DELETE FROM financial_ledgers WHERE id = $1;

-- name: UserDataTransactionCount :one
SELECT COUNT(*) FROM transactions WHERE user_id = $1;

-- name: UserDataDeleteUser :exec
DELETE FROM users WHERE id = $1;

-- name: UserDataTableExists :one
SELECT EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema = current_schema() AND table_name = sqlc.arg(name)::text);

-- name: UserDataInvoiceDuplicate :one
SELECT EXISTS (SELECT 1 FROM expense_invoices WHERE user_id = $1 AND invoice_number = $2 AND issue_date = $3);

-- name: UserDataLinkableExpense :one
-- 還沒有對應發票的台幣支出才能連結。別的交易正在使用這一列時略過，不等待。
SELECT t.id FROM transactions t
WHERE t.user_id = $1 AND t.id = $2 AND t.type = 'expense' AND t.currency = 'TWD' AND COALESCE(t.is_fx_fee, 0) = 0
  AND NOT EXISTS (SELECT 1 FROM expense_invoices i WHERE i.transaction_id = t.id)
FOR KEY SHARE OF t SKIP LOCKED;

-- name: UserDataInvoiceExists :one
SELECT EXISTS (SELECT 1 FROM expense_invoices WHERE user_id = $1 AND id = $2);

-- name: UserDataInvoicePositionTaken :one
SELECT EXISTS (SELECT 1 FROM expense_invoice_items WHERE invoice_id = $1 AND position = $2);

-- name: UserDataExpenseCategoryExists :one
SELECT EXISTS (SELECT 1 FROM categories WHERE user_id = $1 AND id = $2 AND type = 'expense');

-- name: UserDataCategories :many
SELECT id, type, name, COALESCE(parent_id, '')::text AS parent_id FROM categories WHERE user_id = $1 ORDER BY sort_order, id;

-- name: UserDataBudgetPlaces :many
-- 這些月份與分類目前已經有的預算。沒有分類的是總預算，用空字串表示。
SELECT DISTINCT b.year_month::text AS year_month, COALESCE(b.category_id, '')::text AS category_id
FROM budgets b JOIN (SELECT unnest(@months::text[]) AS month, unnest(@categories::text[]) AS category) w ON b.year_month = w.month AND COALESCE(b.category_id, '') = w.category
WHERE b.user_id = @user_id;

-- name: UserDataTagByNameKey :one
SELECT id FROM transaction_tags WHERE user_id = $1 AND name_key = $2;

-- name: UserDataTransactionExists :one
SELECT EXISTS (SELECT 1 FROM transactions WHERE id = $1 AND user_id = $2);

-- name: UserDataColumns :many
-- 還原時只接受資料表真正有的欄位。資料表不存在時沒有任何一列。
SELECT column_name::text FROM information_schema.columns WHERE table_schema = current_schema() AND table_name = sqlc.arg(name)::text;

-- name: UserDataTransactionsNeedAccount :one
-- 從 SQLite 搬來的資料庫，交易的帳戶不可以是 NULL。
SELECT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = current_schema() AND table_name = 'transactions'
  AND column_name = 'account_id' AND is_nullable = 'NO');

-- name: UserDataAttachmentExists :one
SELECT EXISTS (SELECT 1 FROM transaction_attachments WHERE id = $1);
