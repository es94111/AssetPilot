-- name: UsersettingsCurrency :one
SELECT pinned_currencies, default_currency, updated_at FROM user_settings WHERE user_id = $1;

-- name: UsersettingsInsertCurrency :exec
INSERT INTO user_settings (user_id, pinned_currencies, default_currency, updated_at)
VALUES (@user_id, '["TWD"]', 'TWD', @updated_at) ON CONFLICT DO NOTHING;

-- name: UsersettingsRepairDefaultCurrency :exec
UPDATE user_settings SET default_currency = @default_currency, updated_at = @updated_at WHERE user_id = @user_id;
