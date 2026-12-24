-- 交易的讀寫。清單的篩選與排序是組出來的，見 internal/transactions/list.go。

-- name: TransactionsInsert :exec
-- 每一欄都明確寫入，不依賴資料表的預設值。
--
-- 沒有帳戶時寫 NULL。從 SQLite 搬來的資料庫不允許 NULL，改寫空字串，v6 在這種資料庫會寫入失敗。
-- 讀取時兩種都當成沒有帳戶。其他寫入帳戶的查詢也這樣做。
INSERT INTO transactions (id, user_id, type, amount, currency, original_amount, fx_rate, fx_fee, twd_amount, date,
                          category_id, account_id, transfer_to_account_id, note, tags, exclude_from_stats, linked_id,
                          is_fx_fee, source_recurring_id, scheduled_date, repayment_summary_id, ai_created,
                          note_ai_modified, pre_ai_note, client_ref, created_at, updated_at)
VALUES (@id, @user_id, @type, @twd_amount::numeric, @currency::text, @original_amount::numeric, @fx_rate::text, 0,
        @twd_amount::numeric, @date, sqlc.narg(category_id),
        COALESCE(sqlc.narg(account_id)::text, (SELECT '' FROM pg_catalog.pg_attribute WHERE attrelid = 'transactions'::regclass AND attname = 'account_id' AND attnotnull)),
        @transfer_to_account_id::text,
        @note::text, '[]', @exclude_from_stats::bigint, @linked_id::text, @is_fx_fee::bigint,
        @source_recurring_id::text, sqlc.narg(scheduled_date), '', @ai_created, 0, '', @client_ref,
        @now_ms::bigint, @now_ms::bigint);

-- name: TransactionsLink :exec
UPDATE transactions SET linked_id = @linked_id::text WHERE id = @id AND user_id = @user_id;

-- name: TransactionsByClientRef :one
SELECT id, COALESCE(twd_amount, 0)::numeric AS twd_amount, COALESCE(updated_at, 0)::bigint AS updated_at
  FROM transactions WHERE user_id = @user_id AND client_ref = @client_ref AND is_fx_fee = 0;

-- name: TransactionsFeeOf :one
SELECT id, amount FROM transactions WHERE user_id = @user_id AND linked_id = @main_id::text AND is_fx_fee = 1;

-- name: TransactionsTransferOut :one
SELECT * FROM transactions WHERE user_id = @user_id AND client_ref = @client_ref AND type = 'transfer_out';

-- name: TransactionsTransferIn :one
SELECT * FROM transactions WHERE user_id = @user_id AND id = @id AND type = 'transfer_in';

-- name: TransactionsGet :one
SELECT * FROM transactions WHERE id = @id AND user_id = @user_id;

-- name: TransactionsLockPair :many
-- 鎖住一筆交易與連動的那一筆，依 id 排序才不會和其他人互相等待。
SELECT * FROM transactions t
 WHERE t.user_id = @user_id
   AND (t.id = @id OR t.id = (SELECT m.linked_id FROM transactions m WHERE m.id = @id AND m.user_id = @user_id))
 ORDER BY t.id FOR UPDATE;

-- name: TransactionsLock :exec
SELECT id FROM transactions WHERE user_id = @user_id AND id = ANY(@ids::text[]) ORDER BY id FOR UPDATE;

-- name: TransactionsUpdate :exec
UPDATE transactions
   SET type = @type, amount = @twd_amount::numeric, currency = @currency::text, original_amount = @original_amount::numeric,
       fx_rate = @fx_rate::text, fx_fee = 0, twd_amount = @twd_amount::numeric, date = @date,
       category_id = sqlc.narg(category_id), note = @note::text,
       account_id = COALESCE(sqlc.narg(account_id)::text, (SELECT '' FROM pg_catalog.pg_attribute WHERE attrelid = 'transactions'::regclass AND attname = 'account_id' AND attnotnull)),
       exclude_from_stats = @exclude_from_stats::bigint, note_ai_modified = @note_ai_modified,
       pre_ai_note = @pre_ai_note, updated_at = @now_ms::bigint
 WHERE id = @id AND user_id = @user_id;

-- name: TransactionsUpdateFee :exec
UPDATE transactions
   SET amount = @fee::numeric, original_amount = @fee::numeric, twd_amount = @fee::numeric, date = @date,
       category_id = sqlc.narg(category_id),
       account_id = COALESCE(sqlc.narg(account_id)::text, (SELECT '' FROM pg_catalog.pg_attribute WHERE attrelid = 'transactions'::regclass AND attname = 'account_id' AND attnotnull)),
       exclude_from_stats = @exclude_from_stats::bigint, updated_at = @now_ms::bigint
 WHERE id = @id AND user_id = @user_id AND is_fx_fee = 1;

-- name: TransactionsDelete :exec
DELETE FROM transactions WHERE user_id = @user_id AND id = ANY(@ids::text[]);

-- name: TransactionsCategory :one
SELECT type, COALESCE(parent_id, '')::text AS parent_id FROM categories WHERE id = @id AND user_id = @user_id;

-- name: TransactionsChildCategories :many
SELECT id FROM categories WHERE user_id = @user_id AND parent_id = ANY(@parent_ids::text[]);

-- name: TransactionsAccount :one
SELECT COALESCE(currency, '')::text AS currency,
       (COALESCE(category, '') = 'credit_card' OR COALESCE(account_type, '') = '信用卡')::boolean AS is_card,
       (is_active IS NOT DISTINCT FROM 0)::boolean AS disabled
  FROM accounts WHERE id = @id AND user_id = @user_id;

-- name: TransactionsRecurringName :one
SELECT COALESCE(NULLIF(note, ''), '（未命名配方）')::text FROM recurring WHERE id = @id AND user_id = @user_id;

-- name: TransactionsLockMany :many
-- 鎖住要處理的交易與各自連動的那一筆，理由和 TransactionsLockPair 相同。
SELECT t.id, t.type, COALESCE(t.linked_id, '')::text AS linked_id, COALESCE(t.account_id, '')::text AS account_id,
       (t.is_fx_fee IS NOT DISTINCT FROM 1)::boolean AS is_fee, COALESCE(t.updated_at, 0)::bigint AS updated_at
  FROM transactions t
 WHERE t.user_id = @user_id
   AND (t.id = ANY(@ids::text[])
    OR t.id IN (SELECT m.linked_id FROM transactions m WHERE m.user_id = @user_id AND m.id = ANY(@ids::text[])))
 ORDER BY t.id FOR UPDATE;

-- name: TransactionsBatchUpdate :exec
-- linked_ids 是各自連動的那一筆，只會改到其中的手續費，不會改到另一筆轉帳。轉帳沒有分類。
UPDATE transactions
   SET category_id = CASE WHEN @set_category::boolean AND type NOT IN ('transfer_in', 'transfer_out') THEN sqlc.narg(category_id)::text ELSE category_id END,
       account_id = CASE WHEN @set_account::boolean
         THEN COALESCE(sqlc.narg(account_id)::text, (SELECT '' FROM pg_catalog.pg_attribute WHERE attrelid = 'transactions'::regclass AND attname = 'account_id' AND attnotnull))
         ELSE account_id END,
       date = CASE WHEN @set_date::boolean THEN @date::text ELSE date END,
       updated_at = @now_ms::bigint
 WHERE user_id = @user_id AND (id = ANY(@ids::text[]) OR is_fx_fee = 1 AND id = ANY(@linked_ids::text[]));

-- name: TransactionsBatchPeers :exec
-- ids 是轉帳的另一筆。兩筆的日期要相同，對方帳戶也要指到新的帳戶。
UPDATE transactions
   SET date = CASE WHEN @set_date::boolean THEN @date::text ELSE date END,
       transfer_to_account_id = CASE WHEN @set_account::boolean THEN @account_id::text ELSE transfer_to_account_id END,
       updated_at = @now_ms::bigint
 WHERE user_id = @user_id AND id = ANY(@ids::text[]);

-- name: TransactionsSyncPeer :exec
-- 轉帳的另一筆：日期、金額與幣別要相同，對方帳戶指到剛修改的這一筆。
UPDATE transactions
   SET amount = @twd_amount::numeric, currency = @currency::text, original_amount = @original_amount::numeric,
       fx_rate = @fx_rate::text, twd_amount = @twd_amount::numeric, date = @date,
       transfer_to_account_id = @account_id::text, updated_at = @now_ms::bigint
 WHERE id = @id AND user_id = @user_id;

-- name: TransactionsEventRows :many
SELECT id, type, amount, currency, date, account_id, category_id, note FROM transactions
 WHERE user_id = @user_id AND id = ANY(@ids::text[]) ORDER BY array_position(@ids::text[], id);

-- name: TransactionsRestoreNote :exec
UPDATE transactions SET note = @note::text, note_ai_modified = 0, pre_ai_note = '', updated_at = @now_ms::bigint
 WHERE id = @id AND user_id = @user_id;
