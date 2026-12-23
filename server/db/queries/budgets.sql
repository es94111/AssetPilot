-- name: BudgetsList :many
-- 對應 lib/budgetQuery.ts。沒有綁定分類時計算全部支出，綁定父分類（或已刪除的分類）時包含子分類。
-- Node 沒有指定排序，這裡也不指定，兩邊才會照同樣的順序列出。
SELECT b.id, b.category_id, b.year_month, b.amount, b.created_at, b.updated_at,
       (SELECT COALESCE(SUM(COALESCE(NULLIF(t.twd_amount, 0), t.amount)), 0)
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

-- name: BudgetsGet :one
SELECT id, category_id, year_month, amount, created_at, updated_at FROM budgets WHERE id = @id AND user_id = @user_id;

-- name: BudgetsCategoryExists :one
-- kind 是空字串時不限類型。
SELECT EXISTS (SELECT 1 FROM categories WHERE id = @id AND user_id = @user_id AND (@kind::text = '' OR type = @kind::text));

-- name: BudgetsTaken :one
-- 同月份、同分類是否已有預算。except_id 是正在修改的預算，新增時是空字串。
SELECT EXISTS (SELECT 1 FROM budgets
                WHERE user_id = @user_id AND year_month = @year_month::text
                  AND category_id IS NOT DISTINCT FROM sqlc.narg(category_id)::text AND id <> @except_id::text);

-- name: BudgetsInsert :exec
INSERT INTO budgets (id, user_id, category_id, amount, year_month, period, created_at, updated_at)
VALUES (@id, @user_id, @category_id, @amount, @year_month::text, 'monthly', @now_ms::bigint, @now_ms::bigint);

-- name: BudgetsUpdate :exec
UPDATE budgets SET category_id = @category_id, amount = @amount, year_month = @year_month::text, updated_at = @now_ms::bigint
 WHERE id = @id AND user_id = @user_id;

-- name: BudgetsDelete :execrows
DELETE FROM budgets WHERE id = @id AND user_id = @user_id;
