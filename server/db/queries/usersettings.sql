-- name: UsersettingsCurrency :one
SELECT pinned_currencies, default_currency, updated_at FROM user_settings WHERE user_id = $1;

-- name: UsersettingsInsertCurrency :exec
INSERT INTO user_settings (user_id, pinned_currencies, default_currency, updated_at)
VALUES (@user_id, '["TWD"]', 'TWD', @updated_at) ON CONFLICT DO NOTHING;

-- name: UsersettingsRepairDefaultCurrency :exec
UPDATE user_settings SET default_currency = @default_currency, updated_at = @updated_at WHERE user_id = @user_id;

-- name: UsersettingsDashboard :one
SELECT dashboard_layout, dashboard_layout_updated_at FROM user_settings WHERE user_id = $1;

-- name: UsersettingsLockCurrency :one
SELECT pinned_currencies, default_currency, updated_at FROM user_settings WHERE user_id = $1 FOR UPDATE;

-- name: UsersettingsCreateCurrency :execrows
INSERT INTO user_settings (user_id, pinned_currencies, default_currency, updated_at)
VALUES (@user_id, @pinned_currencies, @default_currency, @updated_at) ON CONFLICT DO NOTHING;

-- name: UsersettingsSetDefaultCurrency :exec
UPDATE user_settings SET default_currency = @default_currency, updated_at = @updated_at WHERE user_id = @user_id;

-- name: UsersettingsSetPinned :exec
UPDATE user_settings SET pinned_currencies = @pinned_currencies, default_currency = @default_currency, updated_at = @updated_at WHERE user_id = @user_id;

-- name: UsersettingsProfile :one
SELECT id, email, display_name, google_id, avatar_url, theme_mode, is_admin, is_active, created_at, timezone
FROM users WHERE id = $1;

-- name: UsersettingsLockTimezone :one
SELECT timezone FROM users WHERE id = $1 FOR NO KEY UPDATE;

-- name: UsersettingsSetTimezone :exec
UPDATE users SET timezone = @timezone WHERE id = @id;
