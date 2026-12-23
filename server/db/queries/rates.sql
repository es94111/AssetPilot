-- name: RatesForUser :many
SELECT currency, rate_to_twd FROM exchange_rates WHERE user_id = $1 ORDER BY currency;

-- name: RatesOne :one
SELECT rate_to_twd FROM exchange_rates WHERE user_id = $1 AND currency = $2;

-- name: RatesSettings :one
SELECT auto_update, last_synced_at FROM exchange_rate_settings WHERE user_id = $1;
