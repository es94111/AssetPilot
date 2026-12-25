-- 某一類花了多少，見 internal/spending。條件和報表的 ReportsTransactions 相同。

-- name: SpendingEntries :many
-- twd_amount 是 0 的舊資料改用 amount。
SELECT id, date, COALESCE(category_id, '')::text AS category_id, COALESCE(NULLIF(twd_amount, 0), amount)::text AS amount
  FROM transactions
 WHERE user_id = @user_id AND type = 'expense' AND exclude_from_stats = 0 AND date >= @from_date AND date <= @to_date;

-- name: SpendingCategories :many
SELECT id, COALESCE(parent_id, '')::text AS parent_id FROM categories WHERE user_id = @user_id;
