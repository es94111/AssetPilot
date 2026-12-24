-- name: TagsList :many
SELECT g.id, g.name, g.color, g.is_active,
       (SELECT COUNT(*) FROM transaction_tag_links l WHERE l.tag_id = g.id AND l.user_id = g.user_id) AS usage_count
FROM transaction_tags g WHERE g.user_id = @user_id ORDER BY g.name_key;

-- name: TagsByNameKey :one
SELECT id, name, color, is_active FROM transaction_tags WHERE user_id = @user_id AND name_key = @name_key;

-- name: TagsInsert :execrows
-- 名稱重複時由 idx_transaction_tags_name 擋下。用 DO NOTHING 而不是等 23505，
-- 呼叫端的交易才不會跟著作廢，匯入時可以繼續處理下一筆。
INSERT INTO transaction_tags (id, user_id, name, name_key, color, is_active, created_at, updated_at)
VALUES (@id, @user_id, @name, @name_key, @color, 1, @now_ms, @now_ms) ON CONFLICT DO NOTHING;

-- name: TagsInsertMany :exec
-- 已經有同名的就略過，見 TagsInsert。
INSERT INTO transaction_tags (id, user_id, name, name_key, color, is_active, created_at, updated_at)
SELECT unnest(@ids::text[]), @user_id::text, unnest(@names::text[]), unnest(@name_keys::text[]), @color::text, 1, @now_ms::bigint, @now_ms::bigint
ON CONFLICT DO NOTHING;

-- name: TagsByNameKeys :many
SELECT id, name_key FROM transaction_tags WHERE user_id = @user_id AND name_key = ANY(@name_keys::text[]);

-- name: TagsUpdate :one
UPDATE transaction_tags SET name = COALESCE(sqlc.narg(name), name), name_key = COALESCE(sqlc.narg(name_key), name_key),
       color = COALESCE(sqlc.narg(color), color), is_active = COALESCE(sqlc.narg(is_active), is_active), updated_at = @now_ms
WHERE id = @id AND user_id = @user_id
RETURNING id, name, color, is_active;

-- name: TagsLockForDelete :one
SELECT id FROM transaction_tags WHERE id = @id AND user_id = @user_id FOR UPDATE;

-- name: TagsDeleteLinks :execrows
DELETE FROM transaction_tag_links WHERE tag_id = @tag_id AND user_id = @user_id;

-- name: TagsDelete :exec
DELETE FROM transaction_tags WHERE id = @id AND user_id = @user_id;

-- name: TagsState :many
SELECT id, is_active FROM transaction_tags WHERE user_id = @user_id AND id = ANY(@ids::text[]);

-- name: TagsLockState :many
-- 擋住同時進行的刪除與停用，直到這次的關聯寫完。不擋其他交易使用同一個標籤。
SELECT id, is_active FROM transaction_tags WHERE user_id = @user_id AND id = ANY(@ids::text[]) ORDER BY id FOR SHARE;

-- name: TagsLockTransactions :many
SELECT id, type, is_fx_fee FROM transactions WHERE user_id = @user_id AND id = ANY(@ids::text[]) ORDER BY id FOR UPDATE;

-- name: TagsLinks :many
SELECT transaction_id, tag_id FROM transaction_tag_links
WHERE user_id = @user_id AND transaction_id = ANY(@transaction_ids::text[]);

-- name: TagsInsertLinks :exec
INSERT INTO transaction_tag_links (transaction_id, tag_id, user_id, created_at)
SELECT @transaction_id::text, unnest(@tag_ids::text[]), @user_id::text, @now_ms::bigint ON CONFLICT DO NOTHING;

-- name: TagsRemoveLinks :exec
DELETE FROM transaction_tag_links
WHERE user_id = @user_id AND transaction_id = @transaction_id AND tag_id = ANY(@tag_ids::text[]);

-- name: TagsDeleteTransactionLinks :exec
DELETE FROM transaction_tag_links WHERE user_id = @user_id AND transaction_id = ANY(@transaction_ids::text[]);

-- name: TagsForTransactions :many
SELECT l.transaction_id, g.id, g.name, g.color, g.is_active
FROM transaction_tag_links l JOIN transaction_tags g ON g.id = l.tag_id AND g.user_id = l.user_id
WHERE l.user_id = @user_id AND l.transaction_id = ANY(@transaction_ids::text[]) ORDER BY g.name_key;

-- name: TagsStatLinks :many
SELECT t.id AS tx_id, l.tag_id, t.type, COALESCE(NULLIF(t.twd_amount, 0), t.amount)::numeric AS amount,
       SUBSTR(t.date, 1, 7)::text AS month, COALESCE(t.category_id, '')::text AS category_id
FROM transaction_tag_links l JOIN transactions t ON t.id = l.transaction_id
WHERE l.user_id = @user_id AND t.user_id = l.user_id AND t.type IN ('income', 'expense')
  AND COALESCE(t.exclude_from_stats, 0) = 0 AND COALESCE(t.is_fx_fee, 0) = 0
  AND (@date_from::text = '' OR t.date >= @date_from::text) AND (@date_to::text = '' OR t.date <= @date_to::text);
