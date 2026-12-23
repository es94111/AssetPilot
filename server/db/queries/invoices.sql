-- name: InvoicesLockTransactions :exec
SELECT id FROM transactions WHERE user_id = @user_id AND id = ANY(@ids::text[]) ORDER BY id FOR UPDATE;

-- name: InvoicesLockAllTransactions :exec
SELECT id FROM transactions WHERE user_id = @user_id ORDER BY id FOR UPDATE;
