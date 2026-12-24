-- 對應 lib/transactionAttachments.ts 與 lib/photoCrypto.ts。

-- name: AttachmentsForTransaction :many
SELECT * FROM transaction_attachments WHERE user_id = $1 AND transaction_id = $2 ORDER BY created_at ASC;

-- name: AttachmentsForUser :many
SELECT * FROM transaction_attachments WHERE user_id = $1;

-- name: AttachmentsAll :many
SELECT * FROM transaction_attachments ORDER BY created_at ASC;

-- name: AttachmentsInS3 :many
SELECT * FROM transaction_attachments WHERE storage = 's3' ORDER BY created_at ASC;

-- name: AttachmentsGet :one
SELECT * FROM transaction_attachments WHERE id = $1 AND transaction_id = $2 AND user_id = $3;

-- name: AttachmentsByID :one
SELECT * FROM transaction_attachments WHERE id = $1;

-- name: AttachmentsInsert :exec
INSERT INTO transaction_attachments
  (id, user_id, transaction_id, storage, local_path, object_key, bucket, endpoint, filename, mime_type, byte_size, created_at)
VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12);

-- name: AttachmentsDelete :many
DELETE FROM transaction_attachments WHERE id = $1 AND transaction_id = $2 AND user_id = $3 RETURNING *;

-- name: AttachmentsDeleteForTransactions :many
DELETE FROM transaction_attachments
WHERE user_id = $1 AND transaction_id = ANY(sqlc.arg(transaction_ids)::text[]) RETURNING *;

-- name: AttachmentsSetCompressed :execrows
-- 途中被刪除，或另一次壓縮已經換過位置時不更新。
UPDATE transaction_attachments SET byte_size = @byte_size, mime_type = @mime_type, object_key = @new_key::text
WHERE id = @id AND object_key = @old_key::text;

-- name: AttachmentsTransactionExists :one
SELECT EXISTS (SELECT 1 FROM transactions WHERE id = $1 AND user_id = $2);

-- name: AttachmentsSettings :one
SELECT transaction_photo_storage, transaction_photo_max_bytes FROM system_settings WHERE id = 1;

-- name: AttachmentsPhotoKey :one
SELECT * FROM user_photo_keys WHERE user_id = $1;

-- name: AttachmentsInsertPhotoKey :execrows
INSERT INTO user_photo_keys (user_id, wrapped_dek, iv, tag, key_id, created_at)
VALUES ($1, $2, $3, $4, $5, $6) ON CONFLICT (user_id) DO NOTHING;

-- 輪替金鑰時也用這一把鎖，名稱必須和 Node 的 KEYRING_ROTATION_LOCK_NAME 相同。
-- name: AttachmentsLockKeyRotation :exec
SELECT pg_advisory_xact_lock(hashtext('assetpilot:keyring:rotation-operations'));
