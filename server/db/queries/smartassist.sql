-- name: SmartassistEnabled :one
SELECT ai_assist_enabled FROM user_settings WHERE user_id = $1;

-- name: SmartassistSetEnabled :exec
INSERT INTO user_settings (user_id, pinned_currencies, default_currency, dashboard_layout, dashboard_layout_updated_at,
  updated_at, language, ai_assist_enabled, push_bill_due, push_budget_exceeded, push_dividend, invoice_allocation_method)
VALUES (@user_id, '["TWD"]', 'TWD', '{}', 0, @updated_at, 'zh-TW', @enabled, 1, 1, 1, 'proportional')
ON CONFLICT (user_id) DO UPDATE SET ai_assist_enabled = EXCLUDED.ai_assist_enabled, updated_at = EXCLUDED.updated_at;

-- name: SmartassistDismiss :exec
INSERT INTO recurring_suggestion_dismissals (user_id, signature, dismissed_at) VALUES (@user_id, @signature, @dismissed_at)
ON CONFLICT (user_id, signature) DO UPDATE SET dismissed_at = EXCLUDED.dismissed_at;

-- name: SmartassistDismissed :many
SELECT signature FROM recurring_suggestion_dismissals WHERE user_id = $1;

-- name: SmartassistCategories :many
SELECT c.id, c.name, p.name AS parent_name
  FROM categories c
  LEFT JOIN categories p ON p.id = c.parent_id AND p.user_id = c.user_id
 WHERE c.user_id = @user_id AND c.type = @type AND c.parent_id IS NOT NULL AND c.parent_id != '';

-- 同一天的紀錄沒有指定先後，與 Node 相同，由 PostgreSQL 決定。以下三個查詢都是。
-- name: SmartassistNotes :many
SELECT category_id, note, date FROM transactions
 WHERE user_id = @user_id AND type = @type AND category_id IS NOT NULL AND category_id != ''
   AND COALESCE(is_fx_fee, 0) = 0 AND COALESCE(note, '') != ''
 ORDER BY date DESC LIMIT 500;

-- name: SmartassistTransactions :many
SELECT id, type, amount, twd_amount, original_amount, currency, fx_rate, date, category_id, account_id, note
  FROM transactions
 WHERE user_id = @user_id AND type IN ('income', 'expense')
   AND COALESCE(is_fx_fee, 0) = 0 AND COALESCE(exclude_from_stats, 0) = 0
   AND date <= @today
 ORDER BY date DESC LIMIT 2000;

-- 各區間不重疊，所以同一筆交易不會重複出現。
-- name: SmartassistExpenseNotes :many
SELECT t.category_id, t.note, t.date
  FROM (SELECT unnest(@starts::text[]) AS first_day, unnest(@ends::text[]) AS end_day) periods
  JOIN transactions t ON t.user_id = @user_id AND t.type = 'expense' AND t.date >= periods.first_day AND t.date < periods.end_day
 WHERE COALESCE(t.category_id, '') != '' AND COALESCE(t.note, '') != '' AND COALESCE(t.is_fx_fee, 0) = 0
 ORDER BY t.date;

-- name: SmartassistRecurring :many
SELECT type, amount, category_id, account_id, currency, fx_rate FROM recurring WHERE user_id = $1;

-- name: SmartassistCategoryNames :many
SELECT id, name FROM categories WHERE user_id = @user_id AND id = ANY(@ids::text[]);

-- name: SmartassistAccountNames :many
SELECT id, name FROM accounts WHERE user_id = @user_id AND id = ANY(@ids::text[]);

-- 對應 localeCompare(name, 'zh-Hant')。Go 的 x/text/collate 排出來的順序和 Node 不同，所以交給 ICU。
-- 先轉成 NFC，寫法不同但視為相同的名稱才會得到同一個順位。
-- name: SmartassistNameRanks :many
SELECT label::text AS name, dense_rank() OVER (ORDER BY normalize(label, NFC) COLLATE "zh-Hant-x-icu") AS rank
  FROM unnest(@names::text[]) AS names(label);
