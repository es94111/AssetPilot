-- name: AppleUsersBySubject :many
SELECT * FROM users WHERE apple_id = sqlc.arg(subject)::text LIMIT 2 FOR UPDATE;

-- name: AppleSubjectTaken :one
SELECT EXISTS (SELECT FROM users WHERE apple_id = sqlc.arg(subject)::text AND id <> sqlc.arg(user_id)::text);

-- name: AppleSubject :one
SELECT apple_id FROM users WHERE id = $1;

-- name: AppleBind :execrows
UPDATE users SET apple_id = sqlc.arg(subject)::text
WHERE id = sqlc.arg(user_id)::text AND COALESCE(apple_id, '') IN ('', sqlc.arg(subject)::text);

-- name: AppleSaveGrant :exec
INSERT INTO apple_grants (id, user_id, client_id, refresh_secret, subject_hash)
VALUES (sqlc.arg(id)::text, sqlc.arg(user_id)::text, sqlc.arg(client_id)::text, sqlc.arg(refresh_secret)::text, sqlc.arg(subject_hash)::text)
ON CONFLICT (user_id, client_id) DO UPDATE SET refresh_secret = EXCLUDED.refresh_secret, subject_hash = EXCLUDED.subject_hash;

-- name: AppleQueueRevocation :exec
UPDATE apple_grants SET user_id = NULL, revoke_deadline = sqlc.arg(revoke_deadline)::bigint WHERE user_id = sqlc.arg(user_id)::text;

-- name: AppleDueRevocations :many
SELECT id, subject_hash FROM apple_grants
WHERE user_id IS NULL AND revoke_after <= $1
ORDER BY revoke_after, id LIMIT 10;

-- name: ApplePendingRevocation :one
SELECT id, client_id, refresh_secret FROM apple_grants
WHERE id = sqlc.arg(id)::text AND user_id IS NULL AND revoke_after <= sqlc.arg(now_ms)::bigint;

-- name: AppleClearSubjectRevocations :exec
DELETE FROM apple_grants WHERE subject_hash = $1 AND user_id IS NULL;

-- name: AppleHoldSubject :execrows
INSERT INTO apple_grant_flights (subject_hash, holder, expires_at)
VALUES (sqlc.arg(subject_hash)::text, sqlc.arg(holder)::text, sqlc.arg(expires_at)::bigint)
ON CONFLICT (subject_hash) DO UPDATE SET holder = EXCLUDED.holder, expires_at = EXCLUDED.expires_at
WHERE apple_grant_flights.expires_at <= sqlc.arg(now_ms)::bigint;

-- name: AppleReleaseSubject :exec
DELETE FROM apple_grant_flights WHERE subject_hash = $1 AND holder = $2;

-- name: AppleExpireFlights :exec
DELETE FROM apple_grant_flights WHERE expires_at <= $1;

-- name: AppleRemoveRevocation :exec
DELETE FROM apple_grants WHERE id = $1 AND user_id IS NULL;

-- name: AppleDeferRevocation :exec
UPDATE apple_grants SET revoke_after = $2 WHERE id = $1 AND user_id IS NULL;

-- name: AppleExpireRevocations :exec
DELETE FROM apple_grants WHERE user_id IS NULL AND revoke_deadline > 0 AND revoke_deadline <= $1;
