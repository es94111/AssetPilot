-- 只給 TEST_SCHEMA=legacy 的測試使用，接在 legacy.sql 後面。
--
-- 測試自己放資料時只寫需要的欄位，其他靠預設值。這裡把舊結構的預設值與 NOT NULL 放寬成和全新的結構相同，
-- 型別、缺少的欄位與限制維持原樣。NOT NULL 由 testdb.NewLegacy 的測試與雙站比對檢查，兩者都不放寬。
ALTER TABLE public.accounts
  ALTER COLUMN account_type SET DEFAULT ''::text,
  ALTER COLUMN category DROP NOT NULL,
  ALTER COLUMN category SET DEFAULT ''::text,
  ALTER COLUMN currency DROP NOT NULL,
  ALTER COLUMN exclude_from_total DROP NOT NULL,
  ALTER COLUMN icon DROP NOT NULL,
  ALTER COLUMN initial_balance DROP NOT NULL,
  ALTER COLUMN linked_bank_id SET DEFAULT ''::text,
  ALTER COLUMN overseas_fee_rate SET DEFAULT 0,
  ALTER COLUMN updated_at DROP NOT NULL;
ALTER TABLE public.budgets
  ALTER COLUMN created_at DROP DEFAULT,
  ALTER COLUMN updated_at DROP DEFAULT,
  ALTER COLUMN year_month DROP NOT NULL,
  ALTER COLUMN year_month SET DEFAULT ''::text;
ALTER TABLE public.monthly_report_send_log
  ALTER COLUMN schedule_id SET DEFAULT ''::text;
ALTER TABLE public.passkey_credentials
  ALTER COLUMN device_name SET DEFAULT 'Passkey'::text;
ALTER TABLE public.recurring
  ALTER COLUMN currency DROP NOT NULL,
  ALTER COLUMN fx_rate DROP NOT NULL,
  ALTER COLUMN is_active DROP NOT NULL,
  ALTER COLUMN needs_attention DROP NOT NULL,
  ALTER COLUMN note DROP NOT NULL,
  ALTER COLUMN start_date DROP NOT NULL,
  ALTER COLUMN updated_at DROP NOT NULL;
ALTER TABLE public.stock_dividends
  ALTER COLUMN account_id SET DEFAULT ''::text;
ALTER TABLE public.stock_recurring
  ALTER COLUMN account_id SET DEFAULT ''::text,
  ALTER COLUMN amount DROP NOT NULL,
  ALTER COLUMN amount SET DEFAULT 0,
  ALTER COLUMN next_date DROP DEFAULT,
  ALTER COLUMN start_date DROP NOT NULL;
ALTER TABLE public.stock_settings
  ALTER COLUMN updated_at SET DEFAULT 0;
ALTER TABLE public.stock_transactions
  ALTER COLUMN account_id SET DEFAULT ''::text,
  ALTER COLUMN period_start_date SET DEFAULT ''::text,
  ALTER COLUMN recurring_plan_id SET DEFAULT ''::text;
ALTER TABLE public.transactions
  ALTER COLUMN account_id DROP NOT NULL,
  ALTER COLUMN currency DROP NOT NULL,
  ALTER COLUMN exclude_from_stats DROP NOT NULL,
  ALTER COLUMN fx_fee DROP NOT NULL,
  ALTER COLUMN fx_rate DROP NOT NULL,
  ALTER COLUMN linked_id DROP NOT NULL,
  ALTER COLUMN note DROP NOT NULL,
  ALTER COLUMN scheduled_date SET DEFAULT ''::text,
  ALTER COLUMN source_recurring_id SET DEFAULT ''::text,
  ALTER COLUMN twd_amount DROP NOT NULL,
  ALTER COLUMN updated_at DROP NOT NULL;
ALTER TABLE public.user_settings
  ALTER COLUMN pinned_currencies DROP NOT NULL,
  ALTER COLUMN pinned_currencies SET DEFAULT '[]'::text,
  ALTER COLUMN updated_at DROP NOT NULL;
ALTER TABLE public.users
  ALTER COLUMN timezone DROP NOT NULL;
