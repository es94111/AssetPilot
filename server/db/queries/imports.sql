-- 以下讀取刻意不加 ORDER BY。同名資料要取第一筆或最後一筆時，Node 依資料庫回傳的順序決定，這裡保持相同。

-- name: ImportsAccounts :many
SELECT id, name FROM accounts WHERE user_id = @user_id;

-- name: ImportsCategories :many
SELECT id, name, type, COALESCE(parent_id, '')::text AS parent_id FROM categories WHERE user_id = @user_id;

-- name: ImportsCategoryMaxOrder :one
SELECT COALESCE(MAX(sort_order), 0)::bigint FROM categories WHERE user_id = @user_id;

-- name: ImportsLedger :many
-- 和檔案同一天的交易，用來判斷重複與配對。同時匯入的建立時間相同，再用備註排序，結果才不會每次不同。
-- mutual 代表連結的另一筆也指著它。v6 用 API 修改轉帳時只清掉其中一邊，對方也可能已經刪除。
SELECT id, type, date, amount, COALESCE(category_id, '')::text AS category_id, COALESCE(account_id, '')::text AS account_id,
       COALESCE(transfer_to_account_id, '')::text AS transfer_to_account_id, COALESCE(note, '')::text AS note,
       COALESCE(linked_id, '')::text AS linked_id,
       EXISTS (SELECT 1 FROM transactions o WHERE o.id = t.linked_id AND o.user_id = t.user_id AND o.linked_id = t.id) AS mutual,
       COALESCE(is_fx_fee, 0)::bigint AS is_fx_fee, COALESCE(currency, '')::text AS currency,
       COALESCE(NULLIF(original_amount, 0), amount)::numeric AS original_amount, COALESCE(fx_fee, 0)::numeric AS fx_fee
FROM transactions t WHERE t.user_id = @user_id AND t.date = ANY(@dates::text[]) ORDER BY t.created_at, t.note COLLATE "C", t.id;

-- name: ImportsUnlinkOthers :exec
-- 剛接好的交易只能有一個對象，其他還指著它的是舊版留下的單向連結。
UPDATE transactions t SET linked_id = ''
 WHERE t.user_id = @user_id AND t.linked_id = ANY(@ids::text[])
   AND NOT EXISTS (SELECT 1 FROM transactions o WHERE o.id = t.linked_id AND o.linked_id = t.id);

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

-- name: ImportsLink :exec
UPDATE transactions t SET linked_id = v.linked_id, updated_at = @now_ms::bigint
FROM (SELECT unnest(@ids::text[]) AS id, unnest(@linked_ids::text[]) AS linked_id) v
WHERE t.user_id = @user_id AND t.id = v.id;
