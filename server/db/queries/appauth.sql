-- name: AppauthUser :one
SELECT * FROM users WHERE id = $1;
