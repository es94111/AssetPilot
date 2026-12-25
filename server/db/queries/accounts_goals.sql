-- name: AccountsGoalList :many
SELECT * FROM savings_goals WHERE user_id = @user_id ORDER BY created_at ASC, id ASC;

-- name: AccountsGoalGet :one
SELECT * FROM savings_goals WHERE id = @id AND user_id = @user_id;

-- name: AccountsGoalAccount :one
SELECT initial_balance, currency FROM accounts WHERE id = @id AND user_id = @user_id;

-- name: AccountsGoalAccountEntries :many
SELECT type, amount, COALESCE(currency, '')::text AS currency, COALESCE(original_amount, 0)::numeric AS original_amount
  FROM transactions WHERE account_id = @account_id::text AND user_id = @user_id AND date <= @today;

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
