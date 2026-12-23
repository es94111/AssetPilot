-- name: ServerTimeOffset :one
SELECT COALESCE(server_time_offset, 0)::bigint FROM system_settings WHERE id = 1;

-- name: ServerTimeSetOffset :exec
UPDATE system_settings SET server_time_offset = @offset_ms::bigint, updated_at = @now_ms::bigint, updated_by = @updated_by::text WHERE id = 1;
