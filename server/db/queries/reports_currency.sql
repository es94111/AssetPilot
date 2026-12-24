-- name: ReportsExchangeRates :many
SELECT currency, rate_to_twd, updated_at, is_manual FROM exchange_rates WHERE user_id = @user_id;
