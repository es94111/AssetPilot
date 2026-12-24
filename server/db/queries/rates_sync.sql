-- name: RatesDetail :one
SELECT currency, rate_to_twd, updated_at, is_manual FROM exchange_rates WHERE user_id = $1 AND currency = $2;

-- name: RatesUpsert :exec
INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at, is_manual)
SELECT @user_id, r.currency, r.rate, @updated_at::bigint, @is_manual::bigint
FROM (SELECT unnest(@currencies::text[]) AS currency, unnest(@rates::text[]) AS rate) AS r
ON CONFLICT (user_id, currency) DO UPDATE
SET rate_to_twd = excluded.rate_to_twd, updated_at = excluded.updated_at, is_manual = excluded.is_manual;

-- name: RatesDeleteOthers :exec
DELETE FROM exchange_rates WHERE user_id = @user_id AND NOT currency = ANY (@keep::text[]);

-- name: RatesDelete :execrows
DELETE FROM exchange_rates WHERE user_id = $1 AND currency = $2;

-- name: RatesSetAutoUpdate :exec
INSERT INTO exchange_rate_settings (user_id, auto_update, last_synced_at, updated_at) VALUES (@user_id, @auto_update, 0, @updated_at)
ON CONFLICT (user_id) DO UPDATE SET auto_update = excluded.auto_update, updated_at = excluded.updated_at;

-- name: RatesMarkSynced :exec
INSERT INTO exchange_rate_settings (user_id, auto_update, last_synced_at, updated_at) VALUES (@user_id, 0, @synced_at::bigint, @synced_at::bigint)
ON CONFLICT (user_id) DO UPDATE SET last_synced_at = excluded.last_synced_at, updated_at = excluded.updated_at;
