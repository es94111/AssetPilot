-- name: APIV1Accounts :many
-- 同一天建立的帳戶沒有固定順序，和 Node 相同。
SELECT id, name, category, account_type, initial_balance, currency, icon, exclude_from_total,
       linked_bank_id, overseas_fee_rate, statement_closing_day, is_active
  FROM accounts WHERE user_id = @user_id ORDER BY created_at;

-- name: APIV1TransactionAccount :one
-- 公開 API 把 is_active 是 NULL 的信用卡也當成停用，和站內 API 的 TransactionsAccount 不同。
SELECT (COALESCE(category, '') = 'credit_card' OR COALESCE(account_type, '') = '信用卡')::boolean AS is_card,
       (COALESCE(is_active, 0) = 0)::boolean AS disabled
  FROM accounts WHERE id = @id AND user_id = @user_id;

-- name: APIV1LockCategory :one
-- Node 刪除分類時不拿諮詢鎖，所以連資料列也鎖住。
SELECT id FROM categories
 WHERE id = @id AND user_id = @user_id AND type = @type AND COALESCE(parent_id, '') <> '' FOR SHARE;

-- name: APIV1SetCategory :exec
-- 一起修改交易與它的手續費。
UPDATE transactions SET category_id = @category_id::text, updated_at = @now_ms::bigint
 WHERE user_id = @user_id AND (id = @id OR (id = @linked_id::text AND is_fx_fee = 1 AND linked_id = @id));
