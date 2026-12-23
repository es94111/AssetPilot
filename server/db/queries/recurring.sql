-- name: RecurringList :many
SELECT * FROM recurring WHERE user_id = @user_id ORDER BY start_date DESC;
