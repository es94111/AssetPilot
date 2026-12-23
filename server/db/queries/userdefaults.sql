-- name: UserdefaultsInsertCategories :exec
-- 各陣列長度相同，依陣列順序寫入。
INSERT INTO categories (id, user_id, name, type, color, is_default, sort_order, parent_id)
SELECT unnest(@ids::text[]), @user_id::text, unnest(@names::text[]), unnest(@types::text[]),
       unnest(@colors::text[]), 1, unnest(@sort_orders::bigint[]), unnest(@parent_ids::text[]);

-- name: UserdefaultsInsertCashAccount :exec
INSERT INTO accounts (id, user_id, name, category, initial_balance, currency, icon, exclude_from_total,
                      linked_bank_id, overseas_fee_rate, account_type, created_at, updated_at)
VALUES (@id, @user_id, '現金', 'cash', 0, 'TWD', 'fa-wallet', 0, NULL, NULL, '現金', @created_at, @updated_at);

-- name: UserdefaultsInsertUserSettings :exec
INSERT INTO user_settings (user_id, pinned_currencies, default_currency, updated_at)
VALUES (@user_id, '["TWD"]', 'TWD', @updated_at) ON CONFLICT DO NOTHING;

-- name: UserdefaultsInsertExchangeRateSettings :exec
INSERT INTO exchange_rate_settings (user_id, auto_update, last_synced_at, updated_at)
VALUES (@user_id, 0, 0, @updated_at) ON CONFLICT DO NOTHING;

-- name: UserdefaultsInsertStockSettings :exec
INSERT INTO stock_settings (user_id, fee_rate, fee_discount, fee_min_lot, fee_min_odd, sell_tax_rate_stock,
                            sell_tax_rate_etf, sell_tax_rate_warrant, sell_tax_min, updated_at)
VALUES (@user_id, 0.001425, 1, 20, 1, 0.003, 0.001, 0.001, 1, @updated_at) ON CONFLICT DO NOTHING;

-- name: UserdefaultsDeletedKeys :many
SELECT default_key FROM deleted_defaults WHERE user_id = @user_id;

-- name: UserdefaultsCategories :many
SELECT id, type, name, COALESCE(parent_id, '')::text AS parent_id, COALESCE(sort_order, 0)::bigint AS sort_order
FROM categories WHERE user_id = @user_id;
