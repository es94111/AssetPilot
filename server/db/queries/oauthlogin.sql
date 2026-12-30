-- name: OauthloginUserByGoogle :one
SELECT * FROM users WHERE google_id = sqlc.arg(google_id)::text LIMIT 1 FOR UPDATE;

-- name: OauthloginUserByEmail :one
SELECT * FROM users WHERE email = $1 FOR UPDATE;

-- name: OauthloginInsertUser :one
-- 舊版升級的資料庫預設值不同，所以每一欄都明確填值。
INSERT INTO users (id, email, password_hash, display_name, created_at, role, is_admin, admin_role, timezone, theme_mode,
                   google_id, google_sub, line_id, apple_id, has_password, avatar_url, token_version, passkey_credentials, updated_at, is_active, email_verified_at)
VALUES (@id, @email, @password_hash, @display_name, @created_at, 'user', @is_admin, @admin_role, 'Asia/Taipei', 'system',
        sqlc.arg(google_id)::text, '', '', '', 0, sqlc.arg(avatar_url)::text, 0, '[]', 0, 1, @email_verified_at)
RETURNING *;

-- name: OauthloginUpdateGoogleUser :exec
UPDATE users SET google_id = $1, has_password = $2, avatar_url = $3, display_name = $4 WHERE id = $5;

-- name: OauthloginGoogleTaken :one
SELECT EXISTS (SELECT FROM users WHERE google_id = sqlc.arg(google_id)::text AND id <> sqlc.arg(user_id));

-- name: OauthloginLinkGoogle :execrows
-- 已經綁定另一個 Google 帳號時更新 0 筆。同時綁定時，後到的會等前一個提交再重新檢查。
UPDATE users SET google_id = sqlc.arg(google_id)::text, avatar_url = sqlc.arg(avatar_url)::text
WHERE id = sqlc.arg(user_id) AND COALESCE(google_id, '') IN ('', sqlc.arg(google_id)::text);
