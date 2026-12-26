-- 不加外部鍵：v8.1 不認得這張表，有外部鍵時會拒絕還原升級前的備份。
-- 使用者刪除後留下的由 PushDeviceClean 清掉，登入不在了也不會再送。
CREATE TABLE IF NOT EXISTS public.push_devices (
    id text NOT NULL,
    user_id text NOT NULL,
    session_id text NOT NULL,
    platform text NOT NULL,
    token text NOT NULL,
    sandbox bigint DEFAULT 0 NOT NULL,
    created_at bigint NOT NULL,
    updated_at bigint NOT NULL,
    last_success_at bigint DEFAULT 0 NOT NULL,
    failure_count bigint DEFAULT 0 NOT NULL,
    CONSTRAINT push_devices_pkey PRIMARY KEY (id),
    CONSTRAINT push_devices_platform_check CHECK ((platform = ANY (ARRAY['android'::text, 'ios'::text])))
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_push_devices_token ON public.push_devices USING btree (platform, token);
CREATE INDEX IF NOT EXISTS idx_push_devices_user ON public.push_devices USING btree (user_id);
