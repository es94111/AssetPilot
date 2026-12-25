-- name: InvoicesLockTransactions :exec
SELECT id FROM transactions WHERE user_id = @user_id AND id = ANY(@ids::text[]) ORDER BY id FOR UPDATE;

-- name: InvoicesLockAllTransactions :exec
SELECT id FROM transactions WHERE user_id = @user_id ORDER BY id FOR UPDATE;

-- InvoicesOne 與 InvoicesPage 的欄位必須相同，service.go 會互相轉型。
-- name: InvoicesOne :one
SELECT i.*, t.amount AS paid_amount,
  (CASE WHEN i.transaction_id IS NULL AND NOT i.auto_match_blocked AND NOT i.fully_voucher_covered THEN (
    SELECT COUNT(*) FROM transactions e
    WHERE e.user_id = i.user_id AND e.type = 'expense' AND e.currency = 'TWD'
      AND COALESCE(e.is_fx_fee, 0) = 0 AND e.amount > 0
      AND e.date = i.issue_date AND e.amount = i.invoice_total
      AND NOT EXISTS (SELECT 1 FROM expense_invoices used WHERE used.transaction_id = e.id)
  ) ELSE 0 END)::bigint AS expense_count,
  (CASE WHEN i.transaction_id IS NULL AND NOT i.auto_match_blocked AND NOT i.fully_voucher_covered THEN (
    SELECT COUNT(*) FROM expense_invoices peer
    WHERE peer.user_id = i.user_id AND peer.transaction_id IS NULL
      AND NOT peer.fully_voucher_covered AND peer.issue_date = i.issue_date AND peer.invoice_total = i.invoice_total
  ) ELSE 0 END)::bigint AS invoice_count
FROM expense_invoices i
LEFT JOIN transactions t ON t.id = i.transaction_id AND t.user_id = i.user_id
  AND t.type = 'expense' AND t.currency = 'TWD' AND COALESCE(t.is_fx_fee, 0) = 0
WHERE i.user_id = @user_id AND i.id = @invoice_id;

-- name: InvoicesPage :many
SELECT i.*, t.amount AS paid_amount,
  (CASE WHEN i.transaction_id IS NULL AND NOT i.auto_match_blocked AND NOT i.fully_voucher_covered THEN (
    SELECT COUNT(*) FROM transactions e
    WHERE e.user_id = i.user_id AND e.type = 'expense' AND e.currency = 'TWD'
      AND COALESCE(e.is_fx_fee, 0) = 0 AND e.amount > 0
      AND e.date = i.issue_date AND e.amount = i.invoice_total
      AND NOT EXISTS (SELECT 1 FROM expense_invoices used WHERE used.transaction_id = e.id)
  ) ELSE 0 END)::bigint AS expense_count,
  (CASE WHEN i.transaction_id IS NULL AND NOT i.auto_match_blocked AND NOT i.fully_voucher_covered THEN (
    SELECT COUNT(*) FROM expense_invoices peer
    WHERE peer.user_id = i.user_id AND peer.transaction_id IS NULL
      AND NOT peer.fully_voucher_covered AND peer.issue_date = i.issue_date AND peer.invoice_total = i.invoice_total
  ) ELSE 0 END)::bigint AS invoice_count
FROM expense_invoices i
LEFT JOIN transactions t ON t.id = i.transaction_id AND t.user_id = i.user_id
  AND t.type = 'expense' AND t.currency = 'TWD' AND COALESCE(t.is_fx_fee, 0) = 0
WHERE i.user_id = @user_id
  AND (@status::text = '' OR (i.transaction_id IS NOT NULL) = (@status::text = 'linked'))
ORDER BY i.issue_date DESC, i.issued_at DESC, i.id DESC LIMIT @page_limit OFFSET @page_offset;

-- name: InvoicesCounts :one
SELECT COUNT(*) AS total, COUNT(*) FILTER (WHERE transaction_id IS NULL) AS unlinked,
  COUNT(*) FILTER (WHERE transaction_id IS NULL AND NOT fully_voucher_covered
    AND (auto_match_blocked AND bound_amount = 0) IS NOT TRUE) AS pending
FROM expense_invoices WHERE user_id = @user_id;

-- name: InvoicesItems :many
SELECT * FROM expense_invoice_items WHERE user_id = @user_id AND invoice_id = @invoice_id ORDER BY position;

-- name: InvoicesCandidates :many
SELECT t.id, t.date, t.amount, t.note, a.name AS account_name
FROM transactions t
LEFT JOIN accounts a ON a.id = t.account_id AND a.user_id = t.user_id
WHERE t.user_id = @user_id AND t.type = 'expense' AND t.currency = 'TWD'
  AND COALESCE(t.is_fx_fee, 0) = 0 AND t.date = @date
  AND t.amount > 0 AND t.amount <= 9007199254740991 AND t.amount = TRUNC(t.amount)
  AND NOT EXISTS (SELECT 1 FROM expense_invoices linked WHERE linked.transaction_id = t.id AND linked.id <> @invoice_id)
ORDER BY (t.amount = @invoice_total::bigint) DESC, t.created_at DESC, t.id DESC;

-- InvoicesPayment 跳過正被別人修改的交易，不等待，所以不會和先鎖交易、再拿發票鎖的寫入互等。
-- name: InvoicesPayment :one
SELECT amount FROM transactions
WHERE user_id = @user_id AND id = @transaction_id AND type = 'expense' AND currency = 'TWD' AND COALESCE(is_fx_fee, 0) = 0
FOR UPDATE SKIP LOCKED;

-- name: InvoicesLinkedElsewhere :one
SELECT EXISTS (SELECT 1 FROM expense_invoices WHERE transaction_id = @transaction_id::text AND id <> @invoice_id);

-- name: InvoicesBind :exec
UPDATE expense_invoices SET transaction_id = @transaction_id, bound_amount = @bound_amount, auto_match_blocked = TRUE, retry_match_at = NULL
WHERE id = @invoice_id AND user_id = @user_id;

-- InvoicesSetIgnored 的存法說明在 invoices.ignored。
-- name: InvoicesSetIgnored :exec
UPDATE expense_invoices SET auto_match_blocked = TRUE, retry_match_at = NULL, bound_amount = CASE WHEN @ignored::boolean THEN 0 END
WHERE id = @invoice_id AND user_id = @user_id AND transaction_id IS NULL;

-- name: InvoicesMatch :one
SELECT match_expense_invoices(@user_id)::integer AS matched;

-- name: InvoicesMatchDay :one
SELECT match_expense_invoices(@user_id, @issue_date, @invoice_total::bigint)::integer AS matched;

-- name: InvoicesExpenseCategories :one
SELECT COUNT(*) FROM categories WHERE user_id = @user_id AND type = 'expense' AND id = ANY(@ids::text[]);

-- name: InvoicesUpdateItem :exec
UPDATE expense_invoice_items SET category_id = @category_id, manual_amount = @manual_amount
WHERE id = @item_id AND user_id = @user_id AND invoice_id = @invoice_id;

-- name: InvoicesUpdateItemCategory :exec
UPDATE expense_invoice_items SET category_id = @category_id
WHERE id = @item_id AND user_id = @user_id AND invoice_id = @invoice_id;

-- name: InvoicesUpdateAllocation :exec
UPDATE expense_invoices SET allocation_method = @allocation_method, voucher_amount = @voucher_amount,
  bound_amount = @bound_amount, fully_voucher_covered = @fully_voucher_covered
WHERE id = @invoice_id AND user_id = @user_id;

-- name: InvoicesCategoryShares :many
SELECT i.transaction_id::text AS transaction_id, i.bound_amount, i.allocation_method, i.invoice_total, i.details_discount_total,
  t.amount AS paid_amount, item.subtotal, item.adjusted_subtotal, item.manual_amount, c.id AS category_id
FROM expense_invoices i
JOIN transactions t ON t.id = i.transaction_id AND t.user_id = i.user_id
JOIN expense_invoice_items item ON item.invoice_id = i.id AND item.user_id = i.user_id
LEFT JOIN categories c ON c.id = item.category_id AND c.user_id = i.user_id AND c.type = 'expense'
WHERE i.user_id = @user_id AND t.type = 'expense' AND t.currency = 'TWD'
  AND COALESCE(t.is_fx_fee, 0) = 0 AND t.exclude_from_stats = 0
  AND (@from_date::text = '' OR t.date >= @from_date::text) AND (@to_date::text = '' OR t.date <= @to_date::text)
  AND i.bound_amount = t.amount
ORDER BY i.id, item.position;

-- name: InvoicesAllocationMethod :one
SELECT invoice_allocation_method FROM user_settings WHERE user_id = @user_id;

-- name: InvoicesSetAllocationMethod :exec
INSERT INTO user_settings (user_id, invoice_allocation_method, updated_at) VALUES (@user_id, @method, @updated_at)
ON CONFLICT (user_id) DO UPDATE SET invoice_allocation_method = EXCLUDED.invoice_allocation_method, updated_at = EXCLUDED.updated_at;

-- name: InvoicesConnection :one
SELECT token_ciphertext, revision FROM invos_connections WHERE user_id = @user_id;

-- name: InvoicesSaveConnection :exec
INSERT INTO invos_connections (user_id, token_ciphertext, revision) VALUES (@user_id, @token_ciphertext, @revision)
ON CONFLICT (user_id) DO UPDATE SET token_ciphertext = EXCLUDED.token_ciphertext, revision = EXCLUDED.revision;

-- name: InvoicesDeleteConnection :exec
DELETE FROM invos_connections WHERE user_id = @user_id;

-- name: InvoicesInsert :execrows
INSERT INTO expense_invoices
  (id, user_id, invoice_number, issue_date, issued_at, period, seller_name, seller_id, invoice_total, allocation_method,
   details_discount_total, auto_match_blocked, fully_voucher_covered)
VALUES (@id, @user_id, @invoice_number, @issue_date, @issued_at, @period, @seller_name, @seller_id, @invoice_total, @allocation_method,
   '0', FALSE, FALSE)
ON CONFLICT (user_id, invoice_number, issue_date) DO NOTHING;

-- name: InvoicesImported :one
SELECT id, details_discount_total FROM expense_invoices
WHERE user_id = @user_id AND invoice_number = @invoice_number AND issue_date = @issue_date AND invoice_total = @invoice_total;

-- name: InvoicesSetDiscount :exec
UPDATE expense_invoices SET details_discount_total = @details_discount_total WHERE user_id = @user_id AND id = @invoice_id;

-- name: InvoicesInsertItem :exec
INSERT INTO expense_invoice_items
  (id, user_id, invoice_id, position, name, quantity, unit_price, subtotal, adjusted_subtotal)
VALUES (@id, @user_id, @invoice_id, @position, @name, @quantity, @unit_price, @subtotal, @adjusted_subtotal);

-- name: InvoicesFillItem :exec
UPDATE expense_invoice_items SET quantity = @quantity, unit_price = @unit_price, subtotal = @subtotal, adjusted_subtotal = @adjusted_subtotal
WHERE user_id = @user_id AND id = @item_id;

-- InvoicesRetryOwners 列出有配對待補做的帳本。資料庫略過被鎖住的交易時會記下 retry_match_at。
-- name: InvoicesRetryOwners :many
SELECT user_id FROM expense_invoices WHERE retry_match_at IS NOT NULL AND transaction_id IS NULL
GROUP BY user_id ORDER BY MIN(retry_match_at), user_id LIMIT 25;

-- name: InvoicesTryLock :one
SELECT pg_try_advisory_xact_lock(hashtextextended('assetpilot:expense-invoices:' || @user_id::text, 0));
