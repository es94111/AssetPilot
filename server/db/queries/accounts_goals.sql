-- name: AccountsGoalList :many
SELECT * FROM savings_goals WHERE user_id = @user_id ORDER BY created_at ASC, id ASC;

-- name: AccountsGoalGet :one
SELECT * FROM savings_goals WHERE id = @id AND user_id = @user_id;

-- name: AccountsGoalAccount :one
SELECT initial_balance, currency FROM accounts WHERE id = @id AND user_id = @user_id;

-- name: AccountsGoalAccountEntries :many
SELECT type, amount, COALESCE(currency, '')::text AS currency, COALESCE(original_amount, 0)::numeric AS original_amount
  FROM transactions WHERE account_id = @account_id::text AND user_id = @user_id AND date <= @today;

-- name: AccountsGoalCategorySpent :one
-- 分類不存在時為 0。綁定父分類時包含子分類。
SELECT COALESCE(SUM(COALESCE(NULLIF(t.twd_amount, 0), t.amount)), 0)::numeric AS total
  FROM transactions t
  JOIN categories c ON c.id = t.category_id AND c.user_id = t.user_id
  JOIN categories bound ON bound.id = @category_id AND bound.user_id = t.user_id
 WHERE t.user_id = @user_id AND t.type = 'expense' AND t.exclude_from_stats = 0
   AND t.date >= @start_date AND t.date <= @today
   AND (c.id = bound.id OR (c.parent_id = bound.id AND COALESCE(bound.parent_id, '') = ''));

-- name: AccountsPlanList :many
SELECT * FROM repayment_plans WHERE user_id = @user_id ORDER BY created_at ASC, id ASC;

-- name: AccountsPlanGet :one
SELECT * FROM repayment_plans WHERE id = @id AND user_id = @user_id;

-- name: AccountsPlanInsert :exec
INSERT INTO repayment_plans (id, user_id, name, principal, annual_rate, periods, start_date, account_id, created_at, updated_at)
VALUES (@id, @user_id, @name, @principal, @annual_rate, @periods, @start_date, @account_id, @now_ms::bigint, @now_ms::bigint);

-- name: AccountsPlanUpdate :one
UPDATE repayment_plans
   SET name = @name, principal = @principal, annual_rate = @annual_rate, periods = @periods,
       start_date = @start_date, account_id = @account_id, updated_at = @updated_at
 WHERE id = @id AND user_id = @user_id
RETURNING *;

-- name: AccountsPlanDelete :execrows
DELETE FROM repayment_plans WHERE id = @id AND user_id = @user_id;
