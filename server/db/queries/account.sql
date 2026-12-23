-- name: AccountMe :one
SELECT id, email, display_name, google_id, avatar_url, theme_mode, is_admin, admin_role FROM users WHERE id = $1;

-- name: AccountSetDisplayName :exec
UPDATE users SET display_name = $1 WHERE id = $2;

-- name: AccountSetTheme :exec
UPDATE users SET theme_mode = sqlc.arg(theme_mode)::text WHERE id = sqlc.arg(id);

-- name: AccountSetLanguage :exec
UPDATE user_settings SET language = sqlc.arg(language)::text, updated_at = sqlc.arg(now)::bigint WHERE user_id = sqlc.arg(user_id);
