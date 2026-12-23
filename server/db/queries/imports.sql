-- 以下讀取刻意不加 ORDER BY。同名資料要取第一筆或最後一筆時，Node 依資料庫回傳的順序決定，這裡保持相同。

-- name: ImportsAccounts :many
SELECT id, name FROM accounts WHERE user_id = @user_id;

-- name: ImportsCategories :many
SELECT id, name, type, COALESCE(parent_id, '')::text AS parent_id FROM categories WHERE user_id = @user_id;

-- name: ImportsCategoryMaxOrder :one
SELECT COALESCE(MAX(sort_order), 0)::bigint FROM categories WHERE user_id = @user_id;

-- name: ImportsTransactionKeys :many
-- 判斷重複交易用的欄位。
SELECT date, type, COALESCE(category_id, '')::text AS category_id, amount,
       COALESCE(account_id, '')::text AS account_id, COALESCE(note, '')::text AS note,
       COALESCE(transfer_to_account_id, '')::text AS transfer_to_account_id
FROM transactions WHERE user_id = @user_id;

-- name: ImportsInsertAccounts :exec
-- 各陣列長度相同，依陣列順序寫入。金額用文字傳入，和 Node 一樣由 PostgreSQL 轉成 NUMERIC；空字串是 NULL。
INSERT INTO accounts (id, user_id, name, category, account_type, initial_balance, currency, icon, exclude_from_total,
                      linked_bank_id, overseas_fee_rate, note, created_at, updated_at,
                      type, balance, color, sort_order, is_active, statement_closing_day)
SELECT unnest(@ids::text[]), @user_id::text, unnest(@names::text[]), unnest(@categories::text[]),
       unnest(@account_types::text[]), unnest(@initial_balances::text[])::numeric, unnest(@currencies::text[]),
       unnest(@icons::text[]), unnest(@excluded::bigint[]), unnest(@linked_bank_ids::text[]),
       NULLIF(unnest(@overseas_fee_rates::text[]), '')::numeric, unnest(@notes::text[]),
       @created_at::text, @updated_at::bigint, 'checking', 0, '#6366f1', 0,
       unnest(@active::bigint[]), NULLIF(unnest(@closing_days::text[]), '')::bigint;

-- name: ImportsAutoCreateAccounts :exec
-- 匯入交易時自動建立的帳戶。Node 只填名稱、餘額、圖示與幣別，其餘照資料表預設值，
-- 所以類別與帳戶類型是空白，也沒有建立日期。
INSERT INTO accounts (id, user_id, name, initial_balance, icon, currency, category, account_type, exclude_from_total,
                      linked_bank_id, overseas_fee_rate, note, created_at, updated_at,
                      type, balance, color, sort_order, is_active, statement_closing_day)
SELECT unnest(@ids::text[]), @user_id::text, unnest(@names::text[]), 0, 'fa-wallet', 'TWD', '', '', 0,
       '', 0, '', NULL, 0, 'checking', 0, '#6366f1', 0, 1, NULL;

-- name: ImportsInsertCategories :exec
INSERT INTO categories (id, user_id, name, type, color, parent_id, is_default, sort_order)
SELECT unnest(@ids::text[]), @user_id::text, unnest(@names::text[]), unnest(@types::text[]),
       unnest(@colors::text[]), unnest(@parent_ids::text[]), 0, unnest(@sort_orders::bigint[]);

-- name: ImportsInsertTransactions :exec
INSERT INTO transactions (id, user_id, type, amount, currency, original_amount, fx_rate, fx_fee, twd_amount, date,
                          category_id, account_id, note, linked_id, transfer_to_account_id, tags, exclude_from_stats,
                          created_at, updated_at,
                          source_recurring_id, scheduled_date, is_fx_fee, ai_created, note_ai_modified, pre_ai_note,
                          repayment_summary_id, client_ref)
SELECT unnest(@ids::text[]), @user_id::text, unnest(@types::text[]), unnest(@amounts::text[])::numeric,
       unnest(@currencies::text[]), unnest(@original_amounts::text[])::numeric, unnest(@fx_rates::text[]),
       unnest(@fx_fees::text[])::numeric, unnest(@twd_amounts::text[])::numeric, unnest(@dates::text[]),
       unnest(@category_ids::text[]), unnest(@account_ids::text[]), unnest(@notes::text[]),
       unnest(@linked_ids::text[]), unnest(@transfer_to_account_ids::text[]), unnest(@tags::text[]),
       unnest(@excluded::bigint[]), @now_ms::bigint, @now_ms::bigint, '', '', unnest(@is_fee::bigint[]), 0, 0, '', '', '';

-- name: ImportsInsertTagLinks :exec
INSERT INTO transaction_tag_links (transaction_id, tag_id, user_id, created_at)
SELECT unnest(@transaction_ids::text[]), unnest(@tag_ids::text[]), @user_id::text, @now_ms::bigint ON CONFLICT DO NOTHING;

-- name: ImportsUnlinked :many
-- 帳本裡還沒有連結的轉帳，另一半可能在這次的檔案裡。同時匯入的建立時間相同，用內容排序，結果才不會隨識別碼改變。
SELECT t.id, t.type, t.date, t.amount, COALESCE(t.account_id, '')::text AS account_id, COALESCE(t.transfer_to_account_id, '')::text AS transfer_to_account_id,
       COALESCE(t.note, '')::text AS note
FROM transactions t
LEFT JOIN accounts a ON a.id = t.account_id AND a.user_id = t.user_id
LEFT JOIN accounts b ON b.id = t.transfer_to_account_id AND b.user_id = t.user_id
WHERE t.user_id = @user_id AND t.date = ANY(@dates::text[]) AND COALESCE(t.linked_id, '') = '' AND t.type IN ('transfer_out', 'transfer_in')
ORDER BY t.created_at, t.note COLLATE "C", a.name COLLATE "C", b.name COLLATE "C", t.id;

-- name: ImportsPurchases :many
-- 帳本裡還沒有手續費的支出，這次的檔案可能只有它的手續費是新的。
SELECT id, date, COALESCE(account_id, '')::text AS account_id, COALESCE(currency, 'TWD')::text AS currency,
       COALESCE(NULLIF(original_amount, 0), amount)::numeric AS original_amount, COALESCE(fx_fee, 0)::numeric AS fx_fee
FROM transactions
WHERE user_id = @user_id AND date = ANY(@dates::text[]) AND COALESCE(linked_id, '') = '' AND type = 'expense' AND COALESCE(is_fx_fee, 0) = 0
ORDER BY created_at, note COLLATE "C", id;

-- name: ImportsFees :many
-- 帳本裡的手續費，加上原交易的幣別與原幣金額。
SELECT f.date, COALESCE(f.category_id, '')::text AS category_id, f.amount, COALESCE(f.account_id, '')::text AS account_id, COALESCE(f.note, '')::text AS note,
       COALESCE(m.currency, 'TWD')::text AS currency, COALESCE(NULLIF(m.original_amount, 0), m.amount)::numeric AS original_amount
FROM transactions f JOIN transactions m ON m.id = f.linked_id AND m.user_id = f.user_id
WHERE f.user_id = @user_id AND f.is_fx_fee = 1 AND f.type = 'expense';

-- name: ImportsLink :exec
UPDATE transactions t SET linked_id = v.linked_id, updated_at = @now_ms::bigint
FROM (SELECT unnest(@ids::text[]) AS id, unnest(@linked_ids::text[]) AS linked_id) v
WHERE t.user_id = @user_id AND t.id = v.id;
