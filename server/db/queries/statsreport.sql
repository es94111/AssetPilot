-- name: StatsReportSchedule :one
SELECT * FROM report_schedules WHERE id = @id;

-- name: StatsReportSchedules :many
SELECT * FROM report_schedules ORDER BY created_at DESC;

-- name: StatsReportSchedulesOfUser :many
SELECT * FROM report_schedules WHERE user_id = @user_id ORDER BY created_at DESC;

-- name: StatsReportEnabledSchedules :many
SELECT * FROM report_schedules WHERE enabled = 1 AND notify_email <> 0 AND user_id = @user_id;

-- name: StatsReportInsertSchedule :one
INSERT INTO report_schedules
  (id, user_id, ledger_id, freq, hour, minute, weekday, day_of_month, notify_email, notify_line, enabled,
   last_run, last_summary, created_at, updated_at)
VALUES (@id, @user_id, @ledger_id, @freq, @hour, @minute, @weekday, @day_of_month, 1, 0, @enabled, 0, '', @now_ms, @now_ms)
RETURNING *;

-- 沒有提供的欄位是 NULL，保留原值，才不會蓋掉同時由批次設定改過的欄位。
-- name: StatsReportUpdateSchedule :one
UPDATE report_schedules SET
  freq = COALESCE(sqlc.narg(freq)::text, freq), hour = COALESCE(sqlc.narg(hour)::bigint, hour),
  minute = COALESCE(sqlc.narg(minute)::bigint, minute), weekday = COALESCE(sqlc.narg(weekday)::bigint, weekday),
  day_of_month = COALESCE(sqlc.narg(day_of_month)::bigint, day_of_month), enabled = COALESCE(sqlc.narg(enabled)::bigint, enabled),
  notify_email = COALESCE(sqlc.narg(notify_email)::bigint, notify_email), ledger_id = COALESCE(sqlc.narg(ledger_id)::text, ledger_id),
  updated_at = @now_ms
 WHERE id = @id
RETURNING *;

-- name: StatsReportDeleteSchedule :execrows
DELETE FROM report_schedules WHERE id = @id;

-- name: StatsReportSetSummary :exec
UPDATE report_schedules SET last_summary = @summary::text, updated_at = @now_ms::bigint WHERE id = @id;

-- name: StatsReportSetRun :exec
UPDATE report_schedules SET last_run = @now_ms::bigint, last_summary = @summary::text, updated_at = @now_ms::bigint WHERE id = @id;

-- name: StatsReportClaimMonth :execrows
-- 上次寄送失敗的月份可以重新領取，否則那個月就再也寄不出去。
INSERT INTO monthly_report_send_log (id, user_id, ledger_id, year_month, schedule_id, sent_at_utc, send_status, error_message)
VALUES (@id, @user_id, @ledger_id, @year_month, @schedule_id, @sent_at, 'success', '')
ON CONFLICT (user_id, ledger_id, year_month) DO UPDATE
   SET id = EXCLUDED.id, schedule_id = EXCLUDED.schedule_id, sent_at_utc = EXCLUDED.sent_at_utc, send_status = 'success', error_message = ''
 WHERE monthly_report_send_log.send_status = 'failed';

-- name: StatsReportMonthFailed :exec
UPDATE monthly_report_send_log SET send_status = 'failed', error_message = @message::text WHERE id = @id;

-- name: StatsReportUser :one
SELECT id, email, display_name, COALESCE(is_active, 1)::bigint AS is_active, COALESCE(timezone, '')::text AS timezone
  FROM users WHERE id = @user_id;

-- 建立排程期間不讓帳號被刪除，才不會留下沒有主人的排程。
-- name: StatsReportHoldUser :one
SELECT id FROM users WHERE id = @user_id FOR KEY SHARE;

-- name: StatsReportHoldUsers :many
SELECT id FROM users WHERE id = ANY(@user_ids::text[]) ORDER BY id FOR KEY SHARE;

-- name: StatsReportLegacySettings :exec
UPDATE system_settings SET
  report_schedule_freq = @freq::text, report_schedule_hour = @hour::bigint, report_schedule_weekday = @weekday::bigint,
  report_schedule_day_of_month = @day_of_month::bigint, report_schedule_user_ids = @user_ids::text,
  updated_at = @now_ms::bigint, updated_by = @updated_by::text
 WHERE id = 1;

-- name: StatsReportLegacyExisting :one
SELECT id FROM report_schedules WHERE user_id = @user_id AND freq = @freq ORDER BY notify_email DESC, id LIMIT 1;

-- 使用者關掉 Email 的排程不可由批次設定重新啟用。
-- name: StatsReportLegacyEnable :exec
UPDATE report_schedules SET hour = @hour, weekday = @weekday, day_of_month = @day_of_month, enabled = 1, updated_at = @now_ms
 WHERE id = @id AND notify_email <> 0;

-- name: StatsReportLegacyTimes :exec
UPDATE report_schedules SET hour = @hour, weekday = @weekday, day_of_month = @day_of_month, updated_at = @now_ms
 WHERE user_id = ANY(@user_ids::text[]) AND freq = @freq;

-- name: StatsReportLegacyDisableOthers :exec
UPDATE report_schedules SET enabled = 0, updated_at = @now_ms
 WHERE freq = @freq AND NOT (user_id = ANY(@user_ids::text[]));

-- name: StatsReportTotals :one
SELECT
  COALESCE(SUM(amount) FILTER (WHERE type = 'income' AND date LIKE @month_pattern::text), 0)::numeric AS month_income,
  COALESCE(SUM(amount) FILTER (WHERE type = 'expense' AND date LIKE @month_pattern::text), 0)::numeric AS month_expense,
  COALESCE(SUM(amount) FILTER (WHERE type = 'income' AND date >= @compare_start::text AND date <= @compare_end::text), 0)::numeric AS compare_income,
  COALESCE(SUM(amount) FILTER (WHERE type = 'expense' AND date >= @compare_start::text AND date <= @compare_end::text), 0)::numeric AS compare_expense,
  COALESCE(SUM(amount) FILTER (WHERE type = 'income' AND date >= @period_start::text AND date <= @period_end::text), 0)::numeric AS period_income,
  COALESCE(SUM(amount) FILTER (WHERE type = 'expense' AND date >= @period_start::text AND date <= @period_end::text), 0)::numeric AS period_expense
  FROM transactions WHERE user_id = @user_id AND exclude_from_stats = 0;

-- name: StatsReportAccounts :many
SELECT id, COALESCE(initial_balance, 0)::numeric AS initial_balance, COALESCE(currency, '')::text AS currency,
       COALESCE(exclude_from_total, 0)::bigint AS exclude_from_total
  FROM accounts WHERE user_id = @user_id;

-- name: StatsReportAccountTotals :many
SELECT COALESCE(account_id, '')::text AS account_id,
       COALESCE(SUM(CASE WHEN type = 'income' THEN amount ELSE -amount END), 0)::numeric AS total
  FROM transactions WHERE user_id = @user_id GROUP BY account_id;

-- 日報與週報列出本月（只看 pattern），月報列出上個月（只看頭尾日期）。
-- name: StatsReportTopCategories :many
SELECT COALESCE(pc.name, c.name, '未分類')::text AS name,
       COALESCE(pc.color, c.color, '#94a3b8')::text AS color,
       COALESCE(SUM(t.amount), 0)::numeric AS total
  FROM transactions t
  LEFT JOIN categories c ON t.category_id = c.id AND c.user_id = t.user_id
  LEFT JOIN categories pc ON c.parent_id = pc.id AND pc.user_id = t.user_id
 WHERE t.user_id = @user_id AND t.type = 'expense' AND t.exclude_from_stats = 0
   AND CASE WHEN @month_pattern::text <> '' THEN t.date LIKE @month_pattern::text
            ELSE t.date >= @period_start::text AND t.date <= @period_end::text END
 GROUP BY COALESCE(pc.name, c.name, '未分類'), COALESCE(pc.color, c.color, '#94a3b8')
 ORDER BY total DESC
 LIMIT 5;

-- name: StatsReportRecent :many
SELECT t.type, t.amount, t.date, COALESCE(t.note, '')::text AS note, COALESCE(c.name, '')::text AS category
  FROM transactions t
  LEFT JOIN categories c ON t.category_id = c.id AND c.user_id = t.user_id
 WHERE t.user_id = @user_id AND t.date >= @period_start::text AND t.date <= @period_end::text AND t.exclude_from_stats = 0
 ORDER BY t.date DESC, t.created_at DESC
 LIMIT 8;

-- name: StatsReportDaily :many
SELECT date,
       COALESCE(SUM(CASE WHEN type = 'income' THEN amount ELSE 0 END), 0)::numeric AS income,
       COALESCE(SUM(CASE WHEN type = 'expense' THEN amount ELSE 0 END), 0)::numeric AS expense
  FROM transactions
 WHERE user_id = @user_id AND date >= @period_start::text AND date <= @period_end::text AND exclude_from_stats = 0
 GROUP BY date ORDER BY date;

-- name: StatsReportStocks :many
SELECT id, COALESCE(market, '')::text AS market, COALESCE(current_price, 0)::numeric AS current_price FROM stocks WHERE user_id = @user_id;

-- name: StatsReportStockTrades :many
SELECT stock_id, date, type, shares, price, COALESCE(fee, 0)::numeric AS fee, COALESCE(tax, 0)::numeric AS tax
  FROM stock_transactions WHERE user_id = @user_id ORDER BY date, created_at, id;
