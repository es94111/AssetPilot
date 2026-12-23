-- name: BudgetsList :many
-- 對應 lib/budgetQuery.ts。沒有綁定分類時計算全部支出，綁定父分類（或已刪除的分類）時包含子分類。
-- Node 沒有指定排序，這裡也不指定，兩邊才會照同樣的順序列出。
SELECT b.id, b.category_id, b.year_month, b.amount, b.created_at, b.updated_at,
       (SELECT COALESCE(SUM(t.twd_amount), 0)
          FROM transactions t
         WHERE t.user_id = b.user_id AND t.type = 'expense' AND t.exclude_from_stats = 0
           AND t.date LIKE COALESCE(b.year_month, 'null') || '%'
           AND (COALESCE(b.category_id, '') = '' OR t.category_id = b.category_id
                OR t.category_id IN (
                     SELECT child.id FROM categories child
                      WHERE child.user_id = b.user_id AND child.parent_id = b.category_id
                        AND NOT EXISTS (SELECT 1 FROM categories own
                                         WHERE own.id = b.category_id AND own.user_id = b.user_id
                                           AND COALESCE(own.parent_id, '') <> '')))
       )::numeric AS used
  FROM budgets b
 WHERE b.user_id = @user_id AND (@year_month::text = '' OR b.year_month = @year_month::text);
