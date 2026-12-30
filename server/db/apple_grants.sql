-- 待撤銷的密文必須在刪除使用者後仍可重試，所以這裡沒有外部鍵。
CREATE TABLE IF NOT EXISTS public.apple_grants (
    id text PRIMARY KEY,
    user_id text,
    client_id text NOT NULL,
    refresh_secret text NOT NULL,
    subject_hash text DEFAULT '' NOT NULL,
    revoke_after bigint NOT NULL DEFAULT 0,
    revoke_deadline bigint NOT NULL DEFAULT 0
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_apple_grants_user_client ON public.apple_grants (user_id, client_id);

CREATE TABLE IF NOT EXISTS public.apple_grant_flights (
    subject_hash text PRIMARY KEY,
    holder text NOT NULL,
    expires_at bigint NOT NULL
);
