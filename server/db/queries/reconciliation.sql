-- name: ReconciliationProfiles :many
SELECT * FROM reconciliation_import_profiles WHERE user_id = @user_id ORDER BY updated_at DESC;

-- name: ReconciliationProfileConfig :one
SELECT config FROM reconciliation_import_profiles WHERE id = @id AND user_id = @user_id;

-- name: ReconciliationProfileByName :one
SELECT id FROM reconciliation_import_profiles WHERE user_id = @user_id AND name = @name LIMIT 1;

-- name: ReconciliationUpdateProfile :one
UPDATE reconciliation_import_profiles SET config = @config, updated_at = @now_ms
WHERE id = @id AND user_id = @user_id RETURNING *;

-- name: ReconciliationInsertProfile :one
INSERT INTO reconciliation_import_profiles (id, user_id, name, source, config, created_at, updated_at)
VALUES (@id, @user_id, @name, 'csv', @config, @now_ms, @now_ms) RETURNING *;

-- name: ReconciliationDeleteProfile :execrows
DELETE FROM reconciliation_import_profiles WHERE id = @id AND user_id = @user_id;

-- name: ReconciliationAccountExists :one
SELECT EXISTS (SELECT 1 FROM accounts WHERE id = @id AND user_id = @user_id);

-- name: ReconciliationLedger :many
-- 對應 loadLedgerEntries。外幣手續費在對帳單上和主交易合併成一筆，所以排除。
SELECT t.id, t.date, t.type, t.twd_amount, t.amount, t.note, c.name AS category
FROM transactions t LEFT JOIN categories c ON t.category_id = c.id AND c.user_id = t.user_id
WHERE t.user_id = @user_id AND t.is_fx_fee = 0 AND t.date >= @date_from AND t.date <= @date_to
  AND (@account_id::text = '' OR t.account_id = @account_id::text);

-- name: ReconciliationInsertSession :exec
INSERT INTO reconciliation_sessions
  (id, user_id, ledger_id, account_id, source_kind, source_format, filename, profile_id, currency,
   period_start, period_end, statement_total, ledger_total, matched_count,
   ledger_only_count, statement_only_count, amount_mismatch_count, skipped_types, created_at)
VALUES (@id, @user_id, @ledger_id, @account_id, @source_kind, @source_format, @filename, @profile_id, @currency,
   @period_start, @period_end, @statement_total, @ledger_total, @matched_count,
   @ledger_only_count, @statement_only_count, @amount_mismatch_count, @skipped_types, @created_at);

-- name: ReconciliationInsertItems :exec
-- 各陣列長度相同。金額用文字傳入，和 Node 一樣由 PostgreSQL 轉成 NUMERIC。
INSERT INTO reconciliation_items
  (id, session_id, user_id, kind, confidence, ledger_id, statement_line, date, direction,
   ledger_amount, statement_amount, difference, ledger_description, statement_description, created_at)
SELECT unnest(@ids::text[]), @session_id::text, @user_id::text, unnest(@kinds::text[]), unnest(@confidences::text[]),
       unnest(@ledger_ids::text[]), unnest(@statement_lines::bigint[]), unnest(@dates::text[]), unnest(@directions::text[]),
       unnest(@ledger_amounts::text[])::numeric, unnest(@statement_amounts::text[])::numeric, unnest(@differences::text[])::numeric,
       unnest(@ledger_descriptions::text[]), unnest(@statement_descriptions::text[]), @created_at::bigint;

-- name: ReconciliationSessions :many
-- 建立時間相同時不另外排序，和 Node 一樣由資料庫決定。
SELECT * FROM reconciliation_sessions WHERE user_id = @user_id AND ledger_id = @ledger_id
ORDER BY created_at DESC LIMIT @max_rows;

-- name: ReconciliationSession :one
SELECT * FROM reconciliation_sessions WHERE id = @id AND user_id = @user_id AND ledger_id = @ledger_id;

-- name: ReconciliationItems :many
SELECT * FROM reconciliation_items WHERE session_id = @session_id AND user_id = @user_id
ORDER BY CASE kind WHEN 'amount_mismatch' THEN 0 WHEN 'statement_only' THEN 1 ELSE 2 END,
  date ASC, statement_line ASC, id ASC;
