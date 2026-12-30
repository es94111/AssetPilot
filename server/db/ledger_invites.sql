-- 只加欄位。上一版啟動時接受多出來的欄位，但不接受改過的限制，所以 web_push_send_log 的種類限制不動，
-- 邀請通知過沒有記在自己的 notified_at。時間都是毫秒，0 代表還沒有。
ALTER TABLE public.users ADD COLUMN IF NOT EXISTS email_verified_at bigint NOT NULL DEFAULT 0;
ALTER TABLE public.user_settings ADD COLUMN IF NOT EXISTS push_ledger bigint NOT NULL DEFAULT 1;
ALTER TABLE public.ledger_invitations ADD COLUMN IF NOT EXISTS notified_at bigint NOT NULL DEFAULT 0;
ALTER TABLE public.ledger_invitations ADD COLUMN IF NOT EXISTS reminded_at bigint NOT NULL DEFAULT 0;
ALTER TABLE public.ledger_invitations ADD COLUMN IF NOT EXISTS declined_at bigint NOT NULL DEFAULT 0;
ALTER TABLE public.ledger_invitations ADD COLUMN IF NOT EXISTS reminder_failed_at bigint NOT NULL DEFAULT 0;

-- 既有帳號的信箱多半沒有留下證明，下次用 Google 或 Apple 登入時補上。只有這一種現在就能確定：
-- 帳號是用 Google 登入建立的（disabled: 開頭），信箱是 Gmail，那個信箱一定屬於登入的人。
-- LINE 登入在 v6.0.0（2026-11-26）移除，以前用它也能建立帳號，信箱沒有驗證過，解除綁定後就看不出來是哪一種。
-- 所以那天以前建立的都不算，之後才更新的站台再看登入紀錄。
UPDATE public.users SET email_verified_at = 1
 WHERE email_verified_at = 0 AND password_hash LIKE 'disabled:%' AND google_id <> '' AND COALESCE(line_id, '') = ''
   AND LOWER(email) LIKE '%@gmail.com' AND created_at >= '2026-11-28'
   AND NOT EXISTS (SELECT 1 FROM public.login_audit_logs a WHERE a.user_id = users.id AND a.login_method = 'line');
