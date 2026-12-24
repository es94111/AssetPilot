-- name: BudgetsGoalInsert :one
INSERT INTO savings_goals (id, user_id, name, target_amount, target_date, start_date, account_id, category_id, created_at, updated_at)
VALUES (@id, @user_id, @name, @target_amount, @target_date, @start_date, @account_id::text, @category_id::text, @now_ms::bigint, @now_ms::bigint)
RETURNING *;

-- name: BudgetsGoalUpdate :one
-- 不改 start_date：它是「已存」金額的計算起點，改了會讓歷史進度失真。
UPDATE savings_goals
   SET name = @name, target_amount = @target_amount, target_date = @target_date,
       account_id = @account_id::text, category_id = @category_id::text, updated_at = @now_ms::bigint
 WHERE id = @id AND user_id = @user_id
RETURNING *;

-- name: BudgetsGoalDelete :execrows
DELETE FROM savings_goals WHERE id = @id AND user_id = @user_id;
