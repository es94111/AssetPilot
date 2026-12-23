-- 對應 lib/mcpServer.ts。沒有指定的條件傳空字串。
-- 排序照 Node 原樣，不額外指定同分的先後，兩邊才會照同樣的順序列出。

-- name: MCPTransactions :many
SELECT t.id, t.type, t.amount, COALESCE(NULLIF(t.currency, ''), 'TWD')::text AS currency, t.date,
       COALESCE(t.category_id, '')::text AS category_id, COALESCE(c.name, '')::text AS category_name,
       COALESCE(t.account_id, '')::text AS account_id, COALESCE(a.name, '')::text AS account_name, COALESCE(t.note, '')::text AS note
  FROM transactions t
  LEFT JOIN categories c ON c.id = t.category_id AND c.user_id = t.user_id
  LEFT JOIN accounts a ON a.id = t.account_id AND a.user_id = t.user_id
 WHERE t.user_id = @user_id
   AND (@date_from::text = '' OR t.date >= @date_from) AND (@date_to::text = '' OR t.date <= @date_to)
   AND (@type::text = '' OR t.type = @type) AND (NOT @exclude_transfer::boolean OR t.type NOT IN ('transfer_in', 'transfer_out'))
   AND (@category_id::text = '' OR t.category_id = @category_id) AND (@account_id::text = '' OR t.account_id = @account_id)
   AND (@keyword::text = '' OR LOWER(t.note) LIKE LOWER('%' || @keyword || '%'))
 ORDER BY t.date DESC, t.created_at DESC, t.id DESC LIMIT @page_size::bigint OFFSET @skip::bigint;

-- name: MCPCountTransactions :one
SELECT COUNT(*) FROM transactions t
 WHERE t.user_id = @user_id
   AND (@date_from::text = '' OR t.date >= @date_from) AND (@date_to::text = '' OR t.date <= @date_to)
   AND (@type::text = '' OR t.type = @type) AND (NOT @exclude_transfer::boolean OR t.type NOT IN ('transfer_in', 'transfer_out'))
   AND (@category_id::text = '' OR t.category_id = @category_id) AND (@account_id::text = '' OR t.account_id = @account_id)
   AND (@keyword::text = '' OR LOWER(t.note) LIKE LOWER('%' || @keyword || '%'));

-- name: MCPTransaction :one
SELECT t.id, t.type, t.amount, COALESCE(NULLIF(t.currency, ''), 'TWD')::text AS currency, t.date,
       COALESCE(t.category_id, '')::text AS category_id, COALESCE(c.name, '')::text AS category_name,
       COALESCE(t.account_id, '')::text AS account_id, COALESCE(a.name, '')::text AS account_name, COALESCE(t.note, '')::text AS note
  FROM transactions t
  LEFT JOIN categories c ON c.id = t.category_id AND c.user_id = t.user_id
  LEFT JOIN accounts a ON a.id = t.account_id AND a.user_id = t.user_id
 WHERE t.id = @id AND t.user_id = @user_id;

-- name: MCPNoteTarget :one
SELECT is_fx_fee FROM transactions WHERE id = @id AND user_id = @user_id;

-- name: MCPUpdateNote :exec
-- 舊備註在同一個敘述裡保存，不先讀出來再寫回去。版本只增不減，理由見 httpapi.NextVersion。
-- 連續修改只保留前一版，這是規格 005 的決定，見 TestUpdateNote。
UPDATE transactions SET note = @note::text, pre_ai_note = COALESCE(note, ''), note_ai_modified = 1,
       updated_at = GREATEST(@now_ms::bigint, COALESCE(updated_at, 0) + 1)
 WHERE id = @id AND user_id = @user_id;

-- name: MCPAccounts :many
SELECT id, name, COALESCE(category, '')::text AS category, COALESCE(account_type, '')::text AS account_type,
       COALESCE(NULLIF(currency, ''), 'TWD')::text AS currency, COALESCE(initial_balance, 0)::numeric AS initial_balance,
       (exclude_from_total IS NOT DISTINCT FROM 1)::boolean AS exclude_from_total
  FROM accounts WHERE user_id = @user_id ORDER BY created_at, id LIMIT @page_size::bigint OFFSET @skip::bigint;

-- name: MCPCountAccounts :one
SELECT COUNT(*) FROM accounts WHERE user_id = @user_id;

-- name: MCPAccountIDs :many
-- 沒有指定帳戶時要知道是不是只有一個，兩筆就足以判斷。
SELECT id FROM accounts WHERE user_id = @user_id LIMIT 2;

-- name: MCPCategories :many
SELECT id, name, type, color, COALESCE(parent_id, '')::text AS parent_id
  FROM categories WHERE user_id = @user_id ORDER BY sort_order, id LIMIT @page_size::bigint OFFSET @skip::bigint;

-- name: MCPCountCategories :one
SELECT COUNT(*) FROM categories WHERE user_id = @user_id;

-- name: MCPBudgets :many
-- 計算範圍和預算頁（BudgetsList）相同：父分類包含子分類。Node 只算分類本身，AI 說的數字會和畫面不同。
SELECT b.id, COALESCE(b.category_id, '')::text AS category_id, b.year_month, b.amount,
       (SELECT COALESCE(SUM(COALESCE(NULLIF(t.twd_amount, 0), t.amount)), 0)
          FROM transactions t
         WHERE t.user_id = b.user_id AND t.type = 'expense' AND t.date LIKE COALESCE(b.year_month, 'null') || '%'
           AND t.exclude_from_stats = 0
           AND (COALESCE(b.category_id, '') = '' OR t.category_id = b.category_id
                OR t.category_id IN (
                     SELECT child.id FROM categories child
                      WHERE child.user_id = b.user_id AND child.parent_id = b.category_id
                        AND NOT EXISTS (SELECT 1 FROM categories own
                                         WHERE own.id = b.category_id AND own.user_id = b.user_id
                                           AND COALESCE(own.parent_id, '') <> ''))))::numeric AS used
  FROM budgets b WHERE b.user_id = @user_id AND (@year_month::text = '' OR b.year_month = @year_month)
 ORDER BY b.year_month DESC, b.id LIMIT @page_size::bigint OFFSET @skip::bigint;

-- name: MCPCountBudgets :one
SELECT COUNT(*) FROM budgets WHERE user_id = @user_id AND (@year_month::text = '' OR year_month = @year_month);

-- name: MCPRecurring :many
SELECT id, type, amount, COALESCE(NULLIF(currency, ''), 'TWD')::text AS currency, COALESCE(category_id, '')::text AS category_id,
       COALESCE(account_id, '')::text AS account_id, frequency, start_date, COALESCE(note, '')::text AS note,
       (is_active IS NOT DISTINCT FROM 1)::boolean AS is_active
  FROM recurring WHERE user_id = @user_id ORDER BY start_date DESC, id LIMIT @page_size::bigint OFFSET @skip::bigint;

-- name: MCPCountRecurring :one
SELECT COUNT(*) FROM recurring WHERE user_id = @user_id;

-- name: MCPStockTransactions :many
SELECT st.id, st.stock_id, COALESCE(NULLIF(s.market, ''), 'TW')::text AS market, COALESCE(NULLIF(s.currency, ''), 'TWD')::text AS currency,
       COALESCE(s.symbol, '')::text AS symbol, COALESCE(s.name, '')::text AS name, st.type, st.shares, st.price,
       COALESCE(st.fee, 0)::numeric AS fee, COALESCE(st.tax, 0)::numeric AS tax, (st.day_trade IS NOT DISTINCT FROM 1)::boolean AS day_trade,
       st.date, COALESCE(st.note, '')::text AS note
  FROM stock_transactions st LEFT JOIN stocks s ON st.stock_id = s.id AND s.user_id = st.user_id
 WHERE st.user_id = @user_id AND (@stock_id::text = '' OR st.stock_id = @stock_id)
   AND (@date_from::text = '' OR st.date >= @date_from) AND (@date_to::text = '' OR st.date <= @date_to)
   AND (@type::text = '' OR st.type = @type)
 ORDER BY st.date DESC, st.created_at DESC, st.id DESC LIMIT @page_size::bigint OFFSET @skip::bigint;

-- name: MCPCountStockTransactions :one
SELECT COUNT(*) FROM stock_transactions st
 WHERE st.user_id = @user_id AND (@stock_id::text = '' OR st.stock_id = @stock_id)
   AND (@date_from::text = '' OR st.date >= @date_from) AND (@date_to::text = '' OR st.date <= @date_to)
   AND (@type::text = '' OR st.type = @type);

-- name: MCPStockDividends :many
SELECT sd.id, sd.stock_id, COALESCE(NULLIF(s.market, ''), 'TW')::text AS market, COALESCE(NULLIF(s.currency, ''), 'TWD')::text AS currency,
       COALESCE(s.symbol, '')::text AS symbol, COALESCE(s.name, '')::text AS name, sd.date,
       COALESCE(sd.cash_dividend, 0)::numeric AS cash_dividend, COALESCE(sd.stock_dividend_shares, 0)::numeric AS stock_dividend_shares,
       (sd.reinvest IS NOT DISTINCT FROM 1)::boolean AS reinvest, COALESCE(sd.reinvest_shares, 0)::numeric AS reinvest_shares,
       COALESCE(sd.reinvest_price, 0)::numeric AS reinvest_price, COALESCE(sd.note, '')::text AS note
  FROM stock_dividends sd LEFT JOIN stocks s ON sd.stock_id = s.id AND s.user_id = sd.user_id
 WHERE sd.user_id = @user_id AND (@stock_id::text = '' OR sd.stock_id = @stock_id)
   AND (@date_from::text = '' OR sd.date >= @date_from) AND (@date_to::text = '' OR sd.date <= @date_to)
 ORDER BY sd.date DESC, sd.created_at DESC, sd.id DESC LIMIT @page_size::bigint OFFSET @skip::bigint;

-- name: MCPCountStockDividends :one
SELECT COUNT(*) FROM stock_dividends sd
 WHERE sd.user_id = @user_id AND (@stock_id::text = '' OR sd.stock_id = @stock_id)
   AND (@date_from::text = '' OR sd.date >= @date_from) AND (@date_to::text = '' OR sd.date <= @date_to);

-- name: MCPStockRecurring :many
SELECT sr.id, sr.stock_id, COALESCE(NULLIF(s.market, ''), 'TW')::text AS market, COALESCE(NULLIF(s.currency, ''), 'TWD')::text AS currency,
       COALESCE(s.symbol, '')::text AS symbol, COALESCE(s.name, '')::text AS name, COALESCE(sr.amount, 0)::numeric AS amount,
       sr.frequency, sr.start_date, (sr.is_active IS NOT DISTINCT FROM 1)::boolean AS is_active, COALESCE(sr.note, '')::text AS note
  FROM stock_recurring sr LEFT JOIN stocks s ON sr.stock_id = s.id AND s.user_id = sr.user_id
 WHERE sr.user_id = @user_id ORDER BY sr.start_date DESC, sr.id LIMIT @page_size::bigint OFFSET @skip::bigint;

-- name: MCPCountStockRecurring :one
SELECT COUNT(*) FROM stock_recurring WHERE user_id = @user_id;

-- name: MCPRepayments :many
SELECT id, date, from_account_id, from_account_name, from_currency, total_amount, input_mode, allocations, created_at
  FROM credit_card_repayment_summaries
 WHERE user_id = @user_id AND (@date_from::text = '' OR date >= @date_from) AND (@date_to::text = '' OR date <= @date_to)
 ORDER BY date DESC, created_at DESC, id DESC LIMIT @page_size::bigint OFFSET @skip::bigint;

-- name: MCPCountRepayments :one
SELECT COUNT(*) FROM credit_card_repayment_summaries
 WHERE user_id = @user_id AND (@date_from::text = '' OR date >= @date_from) AND (@date_to::text = '' OR date <= @date_to);

-- name: MCPStoredResponse :one
SELECT response_json, expires_at FROM mcp_transaction_idempotency
 WHERE credential_id = @credential_id AND ledger_id = @ledger_id AND idempotency_key = @idempotency_key;

-- name: MCPStoreResponse :execrows
-- 過期的紀錄不會被清掉，仍占用這個鍵，所以直接換成新的結果。還沒過期時不寫入，回傳 0 列。
INSERT INTO mcp_transaction_idempotency
  (id, credential_id, ledger_id, user_id, idempotency_key, transaction_id, linked_transaction_id, response_json, created_at, expires_at)
VALUES (@id, @credential_id, @ledger_id, @user_id, @idempotency_key, @transaction_id, @linked_transaction_id::text, @response_json, @created_at, @expires_at)
ON CONFLICT (credential_id, ledger_id, idempotency_key) DO UPDATE
   SET user_id = EXCLUDED.user_id, transaction_id = EXCLUDED.transaction_id, linked_transaction_id = EXCLUDED.linked_transaction_id,
       response_json = EXCLUDED.response_json, created_at = EXCLUDED.created_at, expires_at = EXCLUDED.expires_at
 WHERE mcp_transaction_idempotency.expires_at <= EXCLUDED.created_at;
