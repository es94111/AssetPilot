-- name: PublicLoginSettings :one
SELECT public_registration, allowed_registration_emails FROM system_settings WHERE id = 1;

-- name: PublicUserCount :one
SELECT COUNT(*) FROM users;
