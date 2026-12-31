-- 只加欄位。上一版啟動時接受多出來的欄位，但不接受改過的限制，所以 web_push_send_log 的種類限制不動，
-- 邀請通知過沒有記在自己的 notified_at。時間都是毫秒，0 代表還沒有。
ALTER TABLE public.users ADD COLUMN IF NOT EXISTS email_verified_at bigint NOT NULL DEFAULT 0;
ALTER TABLE public.user_settings ADD COLUMN IF NOT EXISTS push_ledger bigint NOT NULL DEFAULT 1;
ALTER TABLE public.ledger_invitations ADD COLUMN IF NOT EXISTS notified_at bigint NOT NULL DEFAULT 0;
ALTER TABLE public.ledger_invitations ADD COLUMN IF NOT EXISTS reminded_at bigint NOT NULL DEFAULT 0;
ALTER TABLE public.ledger_invitations ADD COLUMN IF NOT EXISTS declined_at bigint NOT NULL DEFAULT 0;
ALTER TABLE public.ledger_invitations ADD COLUMN IF NOT EXISTS reminder_failed_at bigint NOT NULL DEFAULT 0;

-- 既有帳號的信箱沒有留下證明，一律等下次用 Google 或 Apple 登入、或點信裡的連結時才記下。
-- 不要在這裡用條件猜：以前的 LINE 登入和第一次設定的管理員，信箱都是自己打的，看起來卻和用 Google 建立的一樣。
