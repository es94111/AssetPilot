-- name: AccountsGet :one
SELECT * FROM accounts WHERE id = @id AND user_id = @user_id;

-- name: AccountsExists :one
SELECT EXISTS (SELECT FROM accounts WHERE id = @id AND user_id = @user_id);

-- name: AccountsIsBank :one
SELECT EXISTS (SELECT FROM accounts WHERE id = @id AND user_id = @user_id AND (category = 'bank' OR account_type = '銀行'));

-- name: AccountsCount :one
SELECT COUNT(*) FROM accounts WHERE user_id = @user_id;

-- name: AccountsReferences :one
SELECT COUNT(*) FROM transactions
 WHERE (account_id = @id::text OR transfer_to_account_id = @id::text) AND user_id = @user_id;

-- name: AccountsHasDayTrade :one
SELECT EXISTS (SELECT FROM stock_transactions WHERE user_id = @user_id AND account_id = @id::text AND day_trade = 1);

-- name: AccountsInsert :exec
INSERT INTO accounts (id, user_id, name, category, account_type, initial_balance, currency, icon, exclude_from_total,
                      linked_bank_id, overseas_fee_rate, statement_closing_day, is_active, created_at, updated_at,
                      type, balance, color, sort_order, note)
VALUES (@id, @user_id, @name, @category, @account_type, @initial_balance, @currency, @icon, @exclude_from_total,
        @linked_bank_id, @overseas_fee_rate, @statement_closing_day, @is_active, @created_at, @updated_at,
        'checking', 0, '#6366f1', 0, '');

-- name: AccountsUpdate :one
UPDATE accounts
   SET name = @name, category = @category, account_type = @account_type, initial_balance = @initial_balance,
       currency = @currency, icon = @icon, exclude_from_total = @exclude_from_total, linked_bank_id = @linked_bank_id,
       overseas_fee_rate = @overseas_fee_rate, statement_closing_day = @statement_closing_day,
       is_active = @is_active, updated_at = @updated_at
 WHERE id = @id AND user_id = @user_id
RETURNING *;

-- name: AccountsUnlinkBank :exec
UPDATE accounts SET linked_bank_id = NULL WHERE linked_bank_id = @id::text AND user_id = @user_id;

-- name: AccountsDelete :exec
DELETE FROM accounts WHERE id = @id AND user_id = @user_id;

-- name: AccountsEntries :many
SELECT type, amount, COALESCE(currency, '')::text AS currency, COALESCE(original_amount, 0)::numeric AS original_amount
  FROM transactions WHERE account_id = @account_id::text AND user_id = @user_id;

-- name: AccountsOwnerEntries :many
SELECT account_id::text AS account_id, type, amount, COALESCE(currency, '')::text AS currency,
       COALESCE(original_amount, 0)::numeric AS original_amount
  FROM transactions WHERE user_id = @user_id AND account_id IS NOT NULL;

-- name: AccountsSpanTotals :many
-- 每個區間各算一種交易類型的合計，依陣列順序回傳。原幣金額為 0 的舊資料改用 amount。
WITH spans AS (
  SELECT unnest(@types::text[]) AS type, unnest(@starts::text[]) AS from_date, unnest(@ends::text[]) AS to_date,
         generate_subscripts(@types::text[], 1) AS n
)
SELECT COALESCE((
         SELECT SUM(CASE WHEN t.original_amount > 0 THEN t.original_amount ELSE t.amount END)
           FROM transactions t
          WHERE t.user_id = @user_id AND t.account_id = @account_id::text AND t.type = spans.type
            AND t.date >= spans.from_date AND t.date <= spans.to_date
       ), 0)::numeric AS total
  FROM spans ORDER BY spans.n;

-- name: AccountsPayableCards :many
SELECT card.id, card.name, card.currency, card.initial_balance, card.created_at
  FROM accounts card
  JOIN accounts payer ON payer.id = card.linked_bank_id AND payer.user_id = card.user_id
 WHERE card.user_id = @user_id AND card.account_type = '信用卡' AND card.linked_bank_id = @payer_id::text
   AND (payer.category = 'bank' OR payer.account_type = '銀行');

-- name: AccountsInsertRepaymentEntry :exec
INSERT INTO transactions (id, user_id, type, amount, currency, original_amount, fx_rate, fx_fee, twd_amount, date,
                          category_id, account_id, transfer_to_account_id, note, linked_id, repayment_summary_id,
                          ai_created, created_at, updated_at,
                          tags, exclude_from_stats, source_recurring_id, scheduled_date, is_fx_fee,
                          note_ai_modified, pre_ai_note, client_ref)
VALUES (@id, @user_id, @type, @twd_amount::numeric, @currency, @original_amount, @fx_rate, 0, @twd_amount::numeric, @date,
        '', @account_id, @transfer_to_account_id, '信用卡還款', @linked_id, @repayment_summary_id,
        @ai_created, @now_ms::bigint, @now_ms::bigint,
        '[]', 0, '', '', 0, 0, '', '');

-- name: AccountsInsertRepaymentSummary :exec
INSERT INTO credit_card_repayment_summaries (id, user_id, date, from_account_id, from_account_name, from_currency,
                                             total_amount, input_mode, allocations, created_at, updated_at)
VALUES (@id, @user_id, @date, @from_account_id, @from_account_name, @from_currency,
        @total_amount, @input_mode, @allocations, @now_ms::bigint, @now_ms::bigint);

-- name: AccountsRepaymentSummary :one
SELECT * FROM credit_card_repayment_summaries WHERE id = @id AND user_id = @user_id;

-- name: AccountsRepaymentEntries :many
SELECT id, date, COALESCE(account_id, '')::text AS account_id,
       COALESCE(transfer_to_account_id, '')::text AS transfer_to_account_id,
       COALESCE(original_amount, 0)::numeric AS original_amount
  FROM transactions WHERE id = ANY(@ids::text[]) AND user_id = @user_id;

-- name: AccountsFee :one
SELECT category, account_type, overseas_fee_rate FROM accounts WHERE id = @id AND user_id = @user_id;

-- name: AccountsList :many
SELECT * FROM accounts WHERE user_id = @user_id;
