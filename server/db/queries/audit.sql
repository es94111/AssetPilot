-- name: AuditInsertOperation :exec
INSERT INTO data_operation_audit_log
  (id, user_id, role, action, ip_address, user_agent, "timestamp", result, is_admin_operation, metadata)
VALUES (@id, @user_id, @role, @action, @ip_address::text, @user_agent::text, @at, @result, @is_admin_operation::bigint, @metadata::text);
