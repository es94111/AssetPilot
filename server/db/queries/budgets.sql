-- name: BudgetsList :many
-- 對應 lib/budgetQuery.ts。已用金額由 spending 計算。
-- Node 沒有指定排序，這裡也不指定，兩邊才會照同樣的順序列出。
SELECT id, category_id, year_month, amount, created_at, updated_at FROM budgets
 WHERE user_id = @user_id AND (@year_month::text = '' OR year_month = @year_month::text);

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
INSERT INTO budgets (id, user_id, category_id, amount, year_month, created_at, updated_at)
VALUES (@id, @user_id, @category_id, @amount, @year_month::text, @now_ms::bigint, @now_ms::bigint);

-- name: BudgetsUpdate :exec
UPDATE budgets SET category_id = @category_id, amount = @amount, year_month = @year_month::text, updated_at = @now_ms::bigint
 WHERE id = @id AND user_id = @user_id;

-- name: BudgetsDelete :execrows
DELETE FROM budgets WHERE id = @id AND user_id = @user_id;
