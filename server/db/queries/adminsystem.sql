-- 沒有提供的欄位是 NULL，保留原值。
-- name: AdminSystemUpdateSettings :exec
UPDATE system_settings SET
  public_registration = COALESCE(sqlc.narg(public_registration)::bigint, public_registration),
  allowed_registration_emails = COALESCE(sqlc.narg(allowed_registration_emails)::text, allowed_registration_emails),
  admin_ip_allowlist = COALESCE(sqlc.narg(admin_ip_allowlist)::text, admin_ip_allowlist),
  route_audit_mode = COALESCE(sqlc.narg(route_audit_mode)::text, route_audit_mode),
  transaction_photo_storage = COALESCE(sqlc.narg(transaction_photo_storage)::text, transaction_photo_storage),
  transaction_photo_max_bytes = COALESCE(sqlc.narg(transaction_photo_max_bytes)::bigint, transaction_photo_max_bytes),
  stock_auto_update_enabled = COALESCE(sqlc.narg(stock_auto_update_enabled)::bigint, stock_auto_update_enabled),
  stock_auto_update_interval_min = COALESCE(sqlc.narg(stock_auto_update_interval_min)::bigint, stock_auto_update_interval_min),
  updated_at = @now_ms::bigint, updated_by = @updated_by::text
 WHERE id = 1;

-- name: AdminSystemUserEmail :one
SELECT email FROM users WHERE id = @user_id;
