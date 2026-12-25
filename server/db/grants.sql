ALTER TABLE public.mcp_credentials ADD COLUMN IF NOT EXISTS read_tools text NOT NULL DEFAULT '*';
ALTER TABLE public.mcp_oauth_connections ADD COLUMN IF NOT EXISTS read_tools text NOT NULL DEFAULT '*',
    ADD COLUMN IF NOT EXISTS expires_at bigint NOT NULL DEFAULT 0;
