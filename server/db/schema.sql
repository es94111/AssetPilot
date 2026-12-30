--
-- PostgreSQL database dump
--



SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: lock_invoice_before_transaction_delete(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.lock_invoice_before_transaction_delete() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
  BEGIN
    PERFORM pg_advisory_xact_lock(hashtextextended('assetpilot:expense-invoices:' || OLD.user_id, 0));
    RETURN OLD;
  END;
  $$;


--
-- Name: match_expense_invoice_after_transaction(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.match_expense_invoice_after_transaction() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
  BEGIN
    IF TG_OP = 'DELETE' THEN
      IF OLD.type = 'expense' AND OLD.currency = 'TWD' AND COALESCE(OLD.is_fx_fee, 0) = 0 AND OLD.amount > 0 THEN
        PERFORM match_expense_invoices(OLD.user_id, OLD.date, OLD.amount);
      END IF;
      RETURN NULL;
    END IF;
    IF TG_OP = 'UPDATE' AND
      (NEW.user_id, NEW.date, NEW.amount, NEW.currency, NEW.type, NEW.is_fx_fee)
        IS DISTINCT FROM (OLD.user_id, OLD.date, OLD.amount, OLD.currency, OLD.type, OLD.is_fx_fee)
    THEN
      IF OLD.type = 'expense' AND OLD.currency = 'TWD' AND COALESCE(OLD.is_fx_fee, 0) = 0 AND OLD.amount > 0 THEN
        IF NEW.user_id IS DISTINCT FROM OLD.user_id OR NEW.type <> 'expense'
          OR NEW.currency IS DISTINCT FROM 'TWD' OR COALESCE(NEW.is_fx_fee, 0) <> 0 OR NEW.amount <= 0 THEN
          PERFORM pg_advisory_xact_lock(hashtextextended('assetpilot:expense-invoices:' || OLD.user_id, 0));
          UPDATE expense_invoices
          SET transaction_id = NULL, bound_amount = NULL, auto_match_blocked = TRUE
          WHERE user_id = OLD.user_id AND transaction_id = OLD.id
            AND NOT EXISTS (
              SELECT 1 FROM transactions t WHERE t.user_id = OLD.user_id AND t.id = OLD.id
                AND t.type = 'expense' AND t.currency = 'TWD' AND COALESCE(t.is_fx_fee, 0) = 0 AND t.amount > 0
            );
        END IF;
        PERFORM match_expense_invoices(OLD.user_id, OLD.date, OLD.amount);
      END IF;
    END IF;
    IF NEW.type = 'expense' AND NEW.currency = 'TWD' AND COALESCE(NEW.is_fx_fee, 0) = 0 AND NEW.amount > 0 THEN
      PERFORM match_expense_invoices(NEW.user_id, NEW.date, NEW.amount);
    END IF;
    RETURN NULL;
  END;
  $$;


--
-- Name: match_expense_invoices(text, text, numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.match_expense_invoices(target_user text, target_date text DEFAULT NULL::text, target_amount numeric DEFAULT NULL::numeric) RETURNS integer
    LANGUAGE plpgsql
    AS $$
  DECLARE matched_count INTEGER;
  BEGIN
    PERFORM pg_advisory_xact_lock(hashtextextended('assetpilot:expense-invoices:' || target_user, 0));
    WITH unique_invoices AS (
      SELECT MIN(id) AS id, issue_date, invoice_total
      FROM expense_invoices
      WHERE user_id = target_user AND transaction_id IS NULL AND invoice_total > 0 AND NOT fully_voucher_covered
        AND (target_date IS NULL OR issue_date = target_date)
        AND (target_amount IS NULL OR invoice_total = target_amount)
      GROUP BY issue_date, invoice_total
      HAVING COUNT(*) = 1 AND NOT BOOL_OR(auto_match_blocked)
    ), unique_expenses AS (
      SELECT i.id AS invoice_id, MIN(t.id) AS transaction_id, i.invoice_total, i.issue_date
      FROM unique_invoices i
      JOIN transactions t ON t.user_id = target_user AND t.type = 'expense'
        AND t.currency = 'TWD' AND COALESCE(t.is_fx_fee, 0) = 0
        AND t.date = i.issue_date AND t.amount = i.invoice_total
      WHERE NOT EXISTS (SELECT 1 FROM expense_invoices linked WHERE linked.transaction_id = t.id)
      GROUP BY i.id, i.invoice_total, i.issue_date
      HAVING COUNT(*) = 1
    ), available_expenses AS (
      SELECT e.* FROM unique_expenses e
      JOIN transactions t ON t.id = e.transaction_id AND t.user_id = target_user
        AND t.type = 'expense' AND t.currency = 'TWD' AND COALESCE(t.is_fx_fee, 0) = 0
        AND t.date = e.issue_date AND t.amount = e.invoice_total
      FOR UPDATE OF t SKIP LOCKED
    ), match_changes AS (
      UPDATE expense_invoices invoice
      SET transaction_id = candidate.transaction_id,
          bound_amount = CASE WHEN candidate.transaction_id IS NOT NULL THEN invoice.invoice_total ELSE invoice.bound_amount END,
          auto_match_blocked = invoice.auto_match_blocked OR candidate.transaction_id IS NOT NULL,
          retry_match_at = CASE WHEN candidate.is_unique AND candidate.transaction_id IS NULL
            THEN (EXTRACT(EPOCH FROM clock_timestamp()) * 1000)::BIGINT END
      FROM (
        SELECT i.id, e.invoice_id IS NOT NULL AS is_unique, a.transaction_id
        FROM expense_invoices i
        LEFT JOIN unique_expenses e ON e.invoice_id = i.id
        LEFT JOIN available_expenses a ON a.invoice_id = i.id
        WHERE i.user_id = target_user AND i.transaction_id IS NULL
          AND (target_date IS NULL OR i.issue_date = target_date)
          AND (target_amount IS NULL OR i.invoice_total = target_amount)
          AND (e.invoice_id IS NOT NULL OR i.retry_match_at IS NOT NULL)
      ) candidate
      WHERE invoice.id = candidate.id
      RETURNING invoice.transaction_id
    )
    SELECT COUNT(transaction_id)::INTEGER INTO matched_count FROM match_changes;
    RETURN matched_count;
  END;
  $$;


--
-- Name: protect_shared_ledger_owner(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.protect_shared_ledger_owner() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
    BEGIN
      IF EXISTS (SELECT 1 FROM financial_ledgers WHERE owner_user_id = OLD.id AND is_shared = 1) THEN
        RAISE EXCEPTION 'LEDGER_OWNERSHIP_TRANSFER_REQUIRED';
      END IF;
      RETURN OLD;
    END;
  $$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: account_recovery_codes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.account_recovery_codes (
    id text NOT NULL,
    user_id text NOT NULL,
    code_hash text NOT NULL,
    hash_version bigint DEFAULT 1 NOT NULL,
    created_at bigint NOT NULL,
    used_at bigint DEFAULT 0,
    revoked_at bigint DEFAULT 0
);


--
-- Name: account_recovery_sessions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.account_recovery_sessions (
    id text NOT NULL,
    user_id text NOT NULL,
    code_id text NOT NULL,
    token_hash text NOT NULL,
    ip_address text DEFAULT ''::text,
    created_at bigint NOT NULL,
    expires_at bigint NOT NULL,
    consumed_at bigint DEFAULT 0,
    revoked_at bigint DEFAULT 0
);


--
-- Name: accounts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.accounts (
    id text NOT NULL,
    user_id text NOT NULL,
    name text NOT NULL,
    initial_balance numeric DEFAULT 0,
    currency text DEFAULT 'TWD'::text,
    icon text DEFAULT 'fa-wallet'::text,
    created_at text,
    type text DEFAULT 'checking'::text,
    balance numeric DEFAULT 0,
    color text DEFAULT '#6366f1'::text,
    sort_order bigint DEFAULT 0,
    is_active bigint DEFAULT 1,
    updated_at bigint DEFAULT 0,
    note text DEFAULT ''::text,
    category text DEFAULT ''::text,
    exclude_from_total bigint DEFAULT 0,
    linked_bank_id text DEFAULT ''::text,
    overseas_fee_rate numeric DEFAULT 0,
    account_type text DEFAULT ''::text,
    statement_closing_day bigint,
    CONSTRAINT accounts_initial_balance_check CHECK (((initial_balance)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])))
);


--
-- Name: api_tokens; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.api_tokens (
    id text NOT NULL,
    user_id text NOT NULL,
    name text NOT NULL,
    token_hash text NOT NULL,
    token_prefix text DEFAULT ''::text NOT NULL,
    scopes text DEFAULT ''::text NOT NULL,
    created_at bigint NOT NULL,
    last_used_at bigint DEFAULT 0,
    expires_at bigint DEFAULT 0,
    revoked_at bigint DEFAULT 0
);


--
-- Name: budgets; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.budgets (
    id text NOT NULL,
    user_id text NOT NULL,
    category_id text,
    amount numeric NOT NULL,
    period text DEFAULT 'monthly'::text,
    year bigint,
    month bigint,
    created_at bigint,
    updated_at bigint,
    year_month text DEFAULT ''::text,
    CONSTRAINT budgets_amount_check CHECK (((amount > (0)::numeric) AND ((amount)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text]))))
);


--
-- Name: categories; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.categories (
    id text NOT NULL,
    user_id text NOT NULL,
    name text NOT NULL,
    type text NOT NULL,
    color text DEFAULT '#6366f1'::text,
    is_default bigint DEFAULT 0,
    sort_order bigint DEFAULT 0,
    parent_id text DEFAULT ''::text,
    CONSTRAINT categories_type_check CHECK ((type = ANY (ARRAY['income'::text, 'expense'::text])))
);


--
-- Name: credit_card_repayment_summaries; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.credit_card_repayment_summaries (
    id text NOT NULL,
    user_id text NOT NULL,
    date text NOT NULL,
    from_account_id text NOT NULL,
    from_account_name text NOT NULL,
    from_currency text NOT NULL,
    total_amount numeric NOT NULL,
    input_mode text DEFAULT 'total'::text NOT NULL,
    allocations text DEFAULT '[]'::text NOT NULL,
    created_at bigint NOT NULL,
    updated_at bigint NOT NULL,
    CONSTRAINT credit_card_repayment_summaries_total_amount_check CHECK (((total_amount > (0)::numeric) AND ((total_amount)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text]))))
);


--
-- Name: data_operation_audit_log; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.data_operation_audit_log (
    id text NOT NULL,
    user_id text NOT NULL,
    role text NOT NULL,
    action text NOT NULL,
    ip_address text DEFAULT ''::text,
    user_agent text DEFAULT ''::text,
    "timestamp" text NOT NULL,
    result text NOT NULL,
    is_admin_operation bigint DEFAULT 0,
    metadata text DEFAULT '{}'::text
);


--
-- Name: deleted_defaults; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.deleted_defaults (
    user_id text NOT NULL,
    default_key text NOT NULL,
    deleted_at bigint DEFAULT 0
);


--
-- Name: exchange_rate_settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.exchange_rate_settings (
    user_id text NOT NULL,
    auto_update bigint DEFAULT 0,
    last_synced_at bigint DEFAULT 0,
    updated_at bigint
);


--
-- Name: exchange_rates; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.exchange_rates (
    user_id text NOT NULL,
    currency text NOT NULL,
    rate_to_twd text NOT NULL,
    updated_at bigint,
    is_manual bigint DEFAULT 0
);


--
-- Name: expense_invoice_items; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.expense_invoice_items (
    id text NOT NULL,
    user_id text NOT NULL,
    invoice_id text NOT NULL,
    "position" bigint NOT NULL,
    name text NOT NULL,
    quantity text,
    unit_price text,
    subtotal text NOT NULL,
    adjusted_subtotal text NOT NULL,
    category_id text,
    manual_amount bigint,
    CONSTRAINT expense_invoice_items_manual_amount_check CHECK ((manual_amount >= 0))
);


--
-- Name: expense_invoices; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.expense_invoices (
    id text NOT NULL,
    user_id text NOT NULL,
    invoice_number text NOT NULL,
    issue_date text NOT NULL,
    issued_at text NOT NULL,
    period text NOT NULL,
    seller_name text NOT NULL,
    seller_id text NOT NULL,
    invoice_total bigint NOT NULL,
    details_discount_total text DEFAULT '0'::text NOT NULL,
    transaction_id text,
    bound_amount bigint,
    auto_match_blocked boolean DEFAULT false NOT NULL,
    voucher_amount bigint,
    fully_voucher_covered boolean DEFAULT false NOT NULL,
    retry_match_at bigint,
    allocation_method text NOT NULL,
    CONSTRAINT expense_invoices_allocation_method_check CHECK ((allocation_method = ANY (ARRAY['proportional'::text, 'manual'::text]))),
    CONSTRAINT expense_invoices_bound_amount_check CHECK ((bound_amount >= 0)),
    CONSTRAINT expense_invoices_invoice_total_check CHECK ((invoice_total >= 0)),
    CONSTRAINT expense_invoices_voucher_amount_check CHECK ((voucher_amount >= 0))
);


--
-- Name: financial_ledgers; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.financial_ledgers (
    id text NOT NULL,
    name text NOT NULL,
    owner_user_id text NOT NULL,
    data_owner_id text NOT NULL,
    timezone text DEFAULT 'Asia/Taipei'::text NOT NULL,
    is_shared bigint DEFAULT 0 NOT NULL,
    created_at bigint DEFAULT 0 NOT NULL,
    updated_at bigint DEFAULT 0 NOT NULL,
    CONSTRAINT financial_ledgers_is_shared_check CHECK ((is_shared = ANY (ARRAY[(0)::bigint, (1)::bigint])))
);


--
-- Name: invos_connections; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.invos_connections (
    user_id text NOT NULL,
    token_ciphertext text NOT NULL,
    revision text NOT NULL
);


--
-- Name: keyring_control; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keyring_control (
    id bigint NOT NULL,
    enabled bigint DEFAULT 0 NOT NULL,
    created_at bigint DEFAULT 0 NOT NULL,
    updated_at bigint DEFAULT 0 NOT NULL,
    root_kek_provider text DEFAULT 'env'::text NOT NULL,
    root_kek_wrapped text DEFAULT ''::text NOT NULL,
    root_kek_updated_at bigint DEFAULT 0 NOT NULL,
    CONSTRAINT keyring_control_id_check CHECK ((id = 1))
);


--
-- Name: keyring_keys; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keyring_keys (
    kid text NOT NULL,
    purpose text NOT NULL,
    wrapped_key text NOT NULL,
    wrap_iv text NOT NULL,
    wrap_tag text NOT NULL,
    status text NOT NULL,
    accept_legacy bigint DEFAULT 0 NOT NULL,
    created_at bigint NOT NULL,
    retired_at bigint DEFAULT 0 NOT NULL,
    CONSTRAINT keyring_keys_accept_legacy_check CHECK ((accept_legacy = ANY (ARRAY[(0)::bigint, (1)::bigint]))),
    CONSTRAINT keyring_keys_purpose_check CHECK ((purpose = ANY (ARRAY['jwt'::text, 'api-token'::text, 'photo'::text]))),
    CONSTRAINT keyring_keys_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'active'::text, 'previous'::text, 'retired'::text])))
);


--
-- Name: keyring_rotation_instances; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keyring_rotation_instances (
    instance_id text NOT NULL,
    started_at bigint NOT NULL,
    last_seen_at bigint NOT NULL,
    keyring_enabled bigint DEFAULT 0 NOT NULL,
    protocol_version bigint DEFAULT 1 NOT NULL,
    CONSTRAINT keyring_rotation_instances_keyring_enabled_check CHECK ((keyring_enabled = ANY (ARRAY[(0)::bigint, (1)::bigint])))
);


--
-- Name: keyring_rotation_readiness; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keyring_rotation_readiness (
    instance_id text NOT NULL,
    purpose text NOT NULL,
    kid text NOT NULL,
    ready bigint NOT NULL,
    checked_at bigint NOT NULL,
    error_code text DEFAULT ''::text NOT NULL,
    CONSTRAINT keyring_rotation_readiness_purpose_check CHECK ((purpose = ANY (ARRAY['jwt'::text, 'api-token'::text, 'photo'::text]))),
    CONSTRAINT keyring_rotation_readiness_ready_check CHECK ((ready = ANY (ARRAY[(0)::bigint, (1)::bigint])))
);


--
-- Name: keyring_rotation_schedules; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keyring_rotation_schedules (
    purpose text NOT NULL,
    enabled bigint DEFAULT 0 NOT NULL,
    paused bigint DEFAULT 0 NOT NULL,
    interval_days bigint DEFAULT 365 NOT NULL,
    next_run_at bigint DEFAULT 0 NOT NULL,
    last_started_at bigint DEFAULT 0 NOT NULL,
    last_completed_at bigint DEFAULT 0 NOT NULL,
    last_rotation_id text DEFAULT ''::text NOT NULL,
    retry_count bigint DEFAULT 0 NOT NULL,
    retry_after bigint DEFAULT 0 NOT NULL,
    last_error_code text DEFAULT ''::text NOT NULL,
    last_error_at bigint DEFAULT 0 NOT NULL,
    updated_at bigint DEFAULT 0 NOT NULL,
    updated_by text DEFAULT ''::text NOT NULL,
    CONSTRAINT keyring_rotation_schedules_enabled_check CHECK ((enabled = ANY (ARRAY[(0)::bigint, (1)::bigint]))),
    CONSTRAINT keyring_rotation_schedules_paused_check CHECK ((paused = ANY (ARRAY[(0)::bigint, (1)::bigint]))),
    CONSTRAINT keyring_rotation_schedules_purpose_check CHECK ((purpose = ANY (ARRAY['jwt'::text, 'api-token'::text, 'photo'::text])))
);


--
-- Name: keyring_rotation_settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keyring_rotation_settings (
    id bigint NOT NULL,
    expected_instance_count bigint DEFAULT 1 NOT NULL,
    backup_confirmed_at bigint DEFAULT 0 NOT NULL,
    backup_confirmed_by text DEFAULT ''::text NOT NULL,
    updated_at bigint DEFAULT 0 NOT NULL,
    updated_by text DEFAULT ''::text NOT NULL,
    CONSTRAINT keyring_rotation_settings_id_check CHECK ((id = 1))
);


--
-- Name: keyring_rotations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keyring_rotations (
    id text NOT NULL,
    purpose text NOT NULL,
    from_kid text NOT NULL,
    to_kid text NOT NULL,
    status text NOT NULL,
    cursor_id text DEFAULT ''::text NOT NULL,
    scanned_count bigint DEFAULT 0 NOT NULL,
    reencrypted_count bigint DEFAULT 0 NOT NULL,
    created_at bigint NOT NULL,
    updated_at bigint NOT NULL,
    completed_at bigint DEFAULT 0 NOT NULL,
    last_error_code text DEFAULT ''::text NOT NULL,
    CONSTRAINT keyring_rotations_purpose_check CHECK ((purpose = ANY (ARRAY['jwt'::text, 'api-token'::text, 'photo'::text]))),
    CONSTRAINT keyring_rotations_status_check CHECK ((status = ANY (ARRAY['prepared'::text, 'running'::text, 'paused'::text, 'completed'::text, 'rolled_back'::text])))
);


--
-- Name: ledger_audit_log; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ledger_audit_log (
    id text NOT NULL,
    ledger_id text NOT NULL,
    actor_user_id text NOT NULL,
    actor_email text DEFAULT ''::text NOT NULL,
    actor_role text NOT NULL,
    action text NOT NULL,
    resource_type text DEFAULT ''::text NOT NULL,
    resource_id text DEFAULT ''::text NOT NULL,
    result text NOT NULL,
    ip_address text DEFAULT ''::text NOT NULL,
    user_agent text DEFAULT ''::text NOT NULL,
    metadata text DEFAULT '{}'::text NOT NULL,
    created_at bigint NOT NULL
);


--
-- Name: ledger_invitations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ledger_invitations (
    id text NOT NULL,
    ledger_id text NOT NULL,
    email text NOT NULL,
    role text NOT NULL,
    token_hash text NOT NULL,
    invited_by text,
    created_at bigint NOT NULL,
    expires_at bigint NOT NULL,
    accepted_at bigint DEFAULT 0 NOT NULL,
    revoked_at bigint DEFAULT 0 NOT NULL,
    notified_at bigint DEFAULT 0 NOT NULL,
    reminded_at bigint DEFAULT 0 NOT NULL,
    declined_at bigint DEFAULT 0 NOT NULL,
    reminder_failed_at bigint DEFAULT 0 NOT NULL,
    CONSTRAINT ledger_invitations_role_check CHECK ((role = ANY (ARRAY['editor'::text, 'viewer'::text])))
);


--
-- Name: ledger_members; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ledger_members (
    ledger_id text NOT NULL,
    user_id text NOT NULL,
    role text NOT NULL,
    joined_at bigint DEFAULT 0 NOT NULL,
    CONSTRAINT ledger_members_role_check CHECK ((role = ANY (ARRAY['owner'::text, 'editor'::text, 'viewer'::text])))
);


--
-- Name: line_bot_states; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.line_bot_states (
    line_user_id text NOT NULL,
    user_id text NOT NULL,
    action text NOT NULL,
    tx_type text DEFAULT ''::text,
    payload text DEFAULT '{}'::text,
    ledger_id text DEFAULT ''::text NOT NULL,
    updated_at bigint NOT NULL
);


--
-- Name: line_expense_reminders; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.line_expense_reminders (
    id text NOT NULL,
    user_id text NOT NULL,
    freq text NOT NULL,
    hour bigint DEFAULT 21 NOT NULL,
    minute bigint DEFAULT 0 NOT NULL,
    weekday bigint DEFAULT 0 NOT NULL,
    day_of_month bigint DEFAULT 1 NOT NULL,
    enabled bigint DEFAULT 1 NOT NULL,
    last_run bigint DEFAULT 0 NOT NULL,
    last_summary text DEFAULT ''::text NOT NULL,
    created_at bigint DEFAULT 0 NOT NULL,
    updated_at bigint DEFAULT 0 NOT NULL,
    ledger_id text DEFAULT ''::text NOT NULL
);


--
-- Name: login_attempt_logs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.login_attempt_logs (
    id text NOT NULL,
    user_id text DEFAULT ''::text,
    email text NOT NULL,
    login_at bigint NOT NULL,
    ip_address text NOT NULL,
    login_method text DEFAULT 'password'::text,
    is_admin_login bigint DEFAULT 0,
    is_success bigint DEFAULT 0,
    failure_reason text DEFAULT ''::text,
    user_agent text DEFAULT ''::text,
    country text DEFAULT ''::text,
    device_id text DEFAULT ''::text
);


--
-- Name: login_audit_logs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.login_audit_logs (
    id text NOT NULL,
    user_id text NOT NULL,
    email text NOT NULL,
    login_at bigint NOT NULL,
    ip_address text NOT NULL,
    login_method text DEFAULT 'password'::text,
    is_admin_login bigint DEFAULT 0,
    user_agent text DEFAULT ''::text,
    country text DEFAULT ''::text,
    device_id text DEFAULT ''::text
);


--
-- Name: login_sessions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.login_sessions (
    id text NOT NULL,
    user_id text NOT NULL,
    token_hash text NOT NULL,
    device_name text NOT NULL,
    ip_address text NOT NULL,
    user_agent text DEFAULT ''::text,
    login_at bigint NOT NULL,
    last_seen_at bigint DEFAULT 0,
    expires_at bigint DEFAULT 0,
    revoked_at bigint DEFAULT 0,
    device_id text DEFAULT ''::text
);


--
-- Name: mcp_credentials; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mcp_credentials (
    id text NOT NULL,
    user_id text NOT NULL,
    name text NOT NULL,
    token_hash text NOT NULL,
    created_at bigint NOT NULL,
    last_used_at bigint DEFAULT 0,
    expires_at bigint DEFAULT 0,
    revoked_at bigint DEFAULT 0,
    allow_create bigint DEFAULT 0 NOT NULL,
    allow_update_note bigint DEFAULT 0 NOT NULL,
    read_tools text DEFAULT '*'::text NOT NULL
);


--
-- Name: mcp_oauth_authorization_codes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mcp_oauth_authorization_codes (
    code_hash text NOT NULL,
    user_id text NOT NULL,
    client_id text NOT NULL,
    client_name text NOT NULL,
    redirect_uri text NOT NULL,
    code_challenge text NOT NULL,
    resource text NOT NULL,
    scope text NOT NULL,
    created_at bigint NOT NULL,
    expires_at bigint NOT NULL,
    consumed_at bigint DEFAULT 0
);


--
-- Name: mcp_oauth_client_assertions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mcp_oauth_client_assertions (
    client_id text NOT NULL,
    jti text NOT NULL,
    expires_at bigint NOT NULL,
    created_at bigint NOT NULL
);


--
-- Name: mcp_oauth_clients; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mcp_oauth_clients (
    client_id text NOT NULL,
    client_id_issued_at bigint NOT NULL,
    redirect_uris text NOT NULL,
    token_endpoint_auth_method text DEFAULT 'none'::text NOT NULL,
    client_secret_hash text DEFAULT ''::text,
    client_secret_expires_at bigint DEFAULT 0,
    jwks_uri text DEFAULT ''::text,
    token_endpoint_auth_signing_alg text DEFAULT ''::text,
    grant_types text DEFAULT '["authorization_code","refresh_token"]'::text NOT NULL,
    response_types text DEFAULT '["code"]'::text NOT NULL,
    client_name text NOT NULL,
    client_uri text DEFAULT ''::text,
    logo_uri text DEFAULT ''::text,
    scope text DEFAULT 'mcp:read'::text NOT NULL,
    created_at bigint NOT NULL
);


--
-- Name: mcp_oauth_connections; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mcp_oauth_connections (
    user_id text NOT NULL,
    client_id text NOT NULL,
    client_name text NOT NULL,
    allow_create bigint DEFAULT 0 NOT NULL,
    allow_update_note bigint DEFAULT 0 NOT NULL,
    first_connected_at bigint NOT NULL,
    last_used_at bigint NOT NULL,
    read_tools text DEFAULT '*'::text NOT NULL,
    expires_at bigint DEFAULT 0 NOT NULL
);


--
-- Name: mcp_oauth_tokens; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mcp_oauth_tokens (
    token_hash text NOT NULL,
    token_type text NOT NULL,
    family_id text NOT NULL,
    user_id text NOT NULL,
    client_id text NOT NULL,
    client_name text NOT NULL,
    resource text NOT NULL,
    scope text NOT NULL,
    issued_at bigint NOT NULL,
    expires_at bigint NOT NULL,
    revoked_at bigint DEFAULT 0,
    replaced_by_hash text DEFAULT ''::text,
    last_used_at bigint DEFAULT 0
);


--
-- Name: mcp_transaction_idempotency; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mcp_transaction_idempotency (
    id text NOT NULL,
    credential_id text NOT NULL,
    ledger_id text DEFAULT ''::text NOT NULL,
    user_id text NOT NULL,
    idempotency_key text NOT NULL,
    transaction_id text NOT NULL,
    linked_transaction_id text DEFAULT ''::text,
    response_json text NOT NULL,
    created_at bigint NOT NULL,
    expires_at bigint NOT NULL
);


--
-- Name: monthly_report_send_log; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.monthly_report_send_log (
    id text NOT NULL,
    user_id text NOT NULL,
    year_month text NOT NULL,
    schedule_id text DEFAULT ''::text NOT NULL,
    sent_at_utc text NOT NULL,
    send_status text DEFAULT 'success'::text NOT NULL,
    error_message text DEFAULT ''::text NOT NULL,
    ledger_id text DEFAULT ''::text NOT NULL,
    CONSTRAINT monthly_report_send_log_send_status_check CHECK ((send_status = ANY (ARRAY['success'::text, 'failed'::text])))
);


--
-- Name: notification_ai_settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.notification_ai_settings (
    id bigint NOT NULL,
    endpoint text NOT NULL,
    model text NOT NULL,
    key_encrypted text DEFAULT ''::text NOT NULL,
    enabled bigint DEFAULT 0 NOT NULL,
    revision text NOT NULL,
    version bigint DEFAULT 1 NOT NULL,
    CONSTRAINT notification_ai_settings_id_check CHECK ((id = 1))
);


--
-- Name: notification_capture_grants; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.notification_capture_grants (
    session_id text NOT NULL,
    token_hash text NOT NULL,
    token_version bigint NOT NULL,
    revision text NOT NULL
);


--
-- Name: passkey_credentials; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.passkey_credentials (
    credential_id text NOT NULL,
    user_id text NOT NULL,
    public_key text NOT NULL,
    algorithm text NOT NULL,
    transports text DEFAULT '[]'::text,
    counter bigint DEFAULT 0,
    device_name text DEFAULT 'Passkey'::text,
    created_at text
);


--
-- Name: push_devices; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.push_devices (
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
    CONSTRAINT push_devices_platform_check CHECK ((platform = ANY (ARRAY['android'::text, 'ios'::text])))
);


--
-- Name: reconciliation_import_profiles; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.reconciliation_import_profiles (
    id text NOT NULL,
    user_id text NOT NULL,
    name text NOT NULL,
    source text DEFAULT 'csv'::text NOT NULL,
    config text DEFAULT '{}'::text NOT NULL,
    created_at bigint NOT NULL,
    updated_at bigint NOT NULL
);


--
-- Name: reconciliation_items; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.reconciliation_items (
    id text NOT NULL,
    session_id text NOT NULL,
    user_id text NOT NULL,
    kind text NOT NULL,
    confidence text DEFAULT 'exact'::text NOT NULL,
    ledger_id text DEFAULT ''::text NOT NULL,
    statement_line bigint DEFAULT 0 NOT NULL,
    date text DEFAULT ''::text NOT NULL,
    direction text DEFAULT 'debit'::text NOT NULL,
    ledger_amount numeric DEFAULT 0 NOT NULL,
    statement_amount numeric DEFAULT 0 NOT NULL,
    difference numeric DEFAULT 0 NOT NULL,
    ledger_description text DEFAULT ''::text NOT NULL,
    statement_description text DEFAULT ''::text NOT NULL,
    created_at bigint NOT NULL
);


--
-- Name: reconciliation_sessions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.reconciliation_sessions (
    id text NOT NULL,
    user_id text NOT NULL,
    ledger_id text DEFAULT ''::text NOT NULL,
    account_id text DEFAULT ''::text NOT NULL,
    source_kind text NOT NULL,
    source_format text NOT NULL,
    filename text DEFAULT ''::text NOT NULL,
    profile_id text DEFAULT ''::text NOT NULL,
    currency text DEFAULT 'TWD'::text NOT NULL,
    period_start text DEFAULT ''::text NOT NULL,
    period_end text DEFAULT ''::text NOT NULL,
    statement_total bigint DEFAULT 0 NOT NULL,
    ledger_total bigint DEFAULT 0 NOT NULL,
    matched_count bigint DEFAULT 0 NOT NULL,
    ledger_only_count bigint DEFAULT 0 NOT NULL,
    statement_only_count bigint DEFAULT 0 NOT NULL,
    amount_mismatch_count bigint DEFAULT 0 NOT NULL,
    skipped_types text DEFAULT '{}'::text NOT NULL,
    created_at bigint NOT NULL
);


--
-- Name: recurring; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.recurring (
    id text NOT NULL,
    user_id text NOT NULL,
    type text NOT NULL,
    amount numeric NOT NULL,
    currency text DEFAULT 'TWD'::text,
    fx_rate text DEFAULT '1'::text,
    category_id text,
    account_id text,
    frequency text NOT NULL,
    start_date text,
    note text DEFAULT ''::text,
    is_active bigint DEFAULT 1,
    last_generated text,
    needs_attention bigint DEFAULT 0,
    updated_at bigint DEFAULT 0,
    created_at bigint,
    fx_fee numeric DEFAULT 0,
    exclude_from_stats bigint DEFAULT 0,
    CONSTRAINT recurring_amount_check CHECK (((amount > (0)::numeric) AND ((amount)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])))),
    CONSTRAINT recurring_frequency_check CHECK ((frequency = ANY (ARRAY['daily'::text, 'weekly'::text, 'monthly'::text, 'yearly'::text]))),
    CONSTRAINT recurring_is_active_check CHECK ((is_active = ANY (ARRAY[(0)::bigint, (1)::bigint]))),
    CONSTRAINT recurring_needs_attention_check CHECK ((needs_attention = ANY (ARRAY[(0)::bigint, (1)::bigint]))),
    CONSTRAINT recurring_type_check CHECK ((type = ANY (ARRAY['income'::text, 'expense'::text])))
);


--
-- Name: recurring_suggestion_dismissals; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.recurring_suggestion_dismissals (
    user_id text NOT NULL,
    signature text NOT NULL,
    dismissed_at bigint DEFAULT 0 NOT NULL
);


--
-- Name: repayment_plans; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.repayment_plans (
    id text NOT NULL,
    user_id text NOT NULL,
    name text NOT NULL,
    principal numeric NOT NULL,
    annual_rate numeric DEFAULT 0 NOT NULL,
    periods bigint NOT NULL,
    start_date text NOT NULL,
    account_id text DEFAULT ''::text,
    created_at bigint NOT NULL,
    updated_at bigint NOT NULL,
    CONSTRAINT repayment_plans_annual_rate_check CHECK (((annual_rate >= (0)::numeric) AND ((annual_rate)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])))),
    CONSTRAINT repayment_plans_periods_check CHECK ((periods > 0)),
    CONSTRAINT repayment_plans_principal_check CHECK (((principal > (0)::numeric) AND ((principal)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text]))))
);


--
-- Name: report_schedules; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.report_schedules (
    id text NOT NULL,
    user_id text NOT NULL,
    freq text NOT NULL,
    hour bigint DEFAULT 9 NOT NULL,
    minute bigint DEFAULT 0 NOT NULL,
    weekday bigint DEFAULT 1 NOT NULL,
    day_of_month bigint DEFAULT 1 NOT NULL,
    notify_email bigint DEFAULT 1 NOT NULL,
    notify_line bigint DEFAULT 0 NOT NULL,
    enabled bigint DEFAULT 1 NOT NULL,
    last_run bigint DEFAULT 0 NOT NULL,
    last_summary text DEFAULT ''::text NOT NULL,
    created_at bigint DEFAULT 0 NOT NULL,
    updated_at bigint DEFAULT 0 NOT NULL,
    ledger_id text DEFAULT ''::text NOT NULL
);


--
-- Name: restic_backup_runs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.restic_backup_runs (
    id text NOT NULL,
    source text NOT NULL,
    scheduled_for bigint,
    status text NOT NULL,
    requested_at bigint NOT NULL,
    started_at bigint,
    finished_at bigint,
    snapshot_id text,
    known_gaps bigint DEFAULT 0 NOT NULL,
    error_code text,
    maintenance_error boolean DEFAULT false NOT NULL,
    CONSTRAINT restic_backup_runs_source_check CHECK ((source = ANY (ARRAY['manual'::text, 'scheduled'::text]))),
    CONSTRAINT restic_backup_runs_status_check CHECK ((status = ANY (ARRAY['queued'::text, 'running'::text, 'success'::text, 'failed'::text])))
);


--
-- Name: restic_backup_settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.restic_backup_settings (
    id bigint NOT NULL,
    enabled boolean DEFAULT false NOT NULL,
    interval_hours bigint DEFAULT 6 NOT NULL,
    retention_days bigint DEFAULT 14 NOT NULL,
    minimum_snapshots bigint DEFAULT 8 NOT NULL,
    schedule_started_at bigint DEFAULT 0 NOT NULL,
    last_pruned_at bigint DEFAULT 0 NOT NULL,
    CONSTRAINT restic_backup_settings_id_check CHECK ((id = 1)),
    CONSTRAINT restic_backup_settings_interval_hours_check CHECK ((interval_hours = ANY (ARRAY[(1)::bigint, (2)::bigint, (3)::bigint, (4)::bigint, (6)::bigint, (8)::bigint, (12)::bigint, (24)::bigint]))),
    CONSTRAINT restic_backup_settings_minimum_snapshots_check CHECK (((minimum_snapshots >= 8) AND (minimum_snapshots <= 10000))),
    CONSTRAINT restic_backup_settings_retention_days_check CHECK (((retention_days >= 1) AND (retention_days <= 3650)))
);


--
-- Name: savings_goals; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.savings_goals (
    id text NOT NULL,
    user_id text NOT NULL,
    name text NOT NULL,
    target_amount numeric NOT NULL,
    target_date text NOT NULL,
    start_date text NOT NULL,
    account_id text DEFAULT ''::text,
    category_id text DEFAULT ''::text,
    created_at bigint NOT NULL,
    updated_at bigint NOT NULL,
    CONSTRAINT savings_goals_target_amount_check CHECK (((target_amount > (0)::numeric) AND ((target_amount)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text]))))
);


--
-- Name: stock_dividends; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.stock_dividends (
    id text NOT NULL,
    user_id text NOT NULL,
    stock_id text NOT NULL,
    amount numeric DEFAULT 0 NOT NULL,
    shares numeric DEFAULT 0,
    date text NOT NULL,
    note text DEFAULT ''::text,
    created_at bigint,
    reinvest bigint DEFAULT 0,
    reinvest_shares numeric DEFAULT 0,
    reinvest_price numeric DEFAULT 0,
    cash_dividend numeric DEFAULT 0,
    stock_dividend_shares numeric DEFAULT 0,
    account_id text DEFAULT ''::text,
    CONSTRAINT stock_dividends_amount_check CHECK (((amount >= (0)::numeric) AND ((amount)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])))),
    CONSTRAINT stock_dividends_reinvest_check CHECK ((reinvest = ANY (ARRAY[(0)::bigint, (1)::bigint]))),
    CONSTRAINT stock_dividends_reinvest_price_check CHECK (((reinvest_price >= (0)::numeric) AND ((reinvest_price)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])))),
    CONSTRAINT stock_dividends_reinvest_shares_check CHECK (((reinvest_shares >= (0)::numeric) AND ((reinvest_shares)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])))),
    CONSTRAINT stock_dividends_shares_check CHECK (((shares >= (0)::numeric) AND ((shares)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text]))))
);


--
-- Name: stock_month_close_prices; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.stock_month_close_prices (
    symbol text NOT NULL,
    year_month text NOT NULL,
    close_price numeric NOT NULL,
    close_date text DEFAULT ''::text,
    updated_at bigint DEFAULT 0,
    CONSTRAINT stock_month_close_prices_close_price_check CHECK (((close_price >= (0)::numeric) AND ((close_price)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text]))))
);


--
-- Name: stock_recurring; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.stock_recurring (
    id text NOT NULL,
    user_id text NOT NULL,
    stock_id text NOT NULL,
    amount numeric DEFAULT 0,
    frequency text DEFAULT 'monthly'::text NOT NULL,
    start_date text,
    account_id text DEFAULT ''::text,
    note text DEFAULT ''::text,
    is_active bigint DEFAULT 1,
    last_generated text,
    created_at bigint,
    updated_at bigint DEFAULT 0,
    freq text DEFAULT ''::text,
    shares numeric DEFAULT 0,
    price numeric DEFAULT 0,
    next_date text,
    CONSTRAINT stock_recurring_amount_check CHECK (((amount >= (0)::numeric) AND ((amount)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])))),
    CONSTRAINT stock_recurring_frequency_check CHECK ((frequency = ANY (ARRAY['daily'::text, 'weekly'::text, 'monthly'::text, 'yearly'::text]))),
    CONSTRAINT stock_recurring_is_active_check CHECK ((is_active = ANY (ARRAY[(0)::bigint, (1)::bigint]))),
    CONSTRAINT stock_recurring_price_check CHECK (((price >= (0)::numeric) AND ((price)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])))),
    CONSTRAINT stock_recurring_shares_check CHECK (((shares >= (0)::numeric) AND ((shares)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text]))))
);


--
-- Name: stock_settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.stock_settings (
    user_id text NOT NULL,
    fee_rate numeric DEFAULT 0.001425,
    fee_discount numeric DEFAULT 1,
    fee_min_lot bigint DEFAULT 20,
    fee_min_odd bigint DEFAULT 1,
    sell_tax_rate_stock numeric DEFAULT 0.003,
    sell_tax_rate_etf numeric DEFAULT 0.001,
    sell_tax_rate_warrant numeric DEFAULT 0.001,
    sell_tax_min bigint DEFAULT 1,
    updated_at bigint DEFAULT 0
);


--
-- Name: stock_transactions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.stock_transactions (
    id text NOT NULL,
    user_id text NOT NULL,
    stock_id text NOT NULL,
    type text NOT NULL,
    shares numeric NOT NULL,
    price numeric NOT NULL,
    fee numeric DEFAULT 0,
    tax numeric DEFAULT 0,
    date text NOT NULL,
    note text DEFAULT ''::text,
    created_at bigint,
    day_trade bigint DEFAULT 0,
    linked_dividend_id text DEFAULT ''::text,
    account_id text DEFAULT ''::text,
    realized_pl numeric DEFAULT 0,
    tax_auto_calculated bigint DEFAULT 1,
    recurring_plan_id text DEFAULT ''::text,
    period_start_date text DEFAULT ''::text,
    CONSTRAINT stock_transactions_day_trade_check CHECK ((day_trade = ANY (ARRAY[(0)::bigint, (1)::bigint]))),
    CONSTRAINT stock_transactions_fee_check CHECK (((fee >= (0)::numeric) AND ((fee)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])))),
    CONSTRAINT stock_transactions_price_check CHECK (((price >= (0)::numeric) AND ((price)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])))),
    CONSTRAINT stock_transactions_shares_check CHECK (((shares > (0)::numeric) AND ((shares)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])))),
    CONSTRAINT stock_transactions_tax_check CHECK (((tax >= (0)::numeric) AND ((tax)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])))),
    CONSTRAINT stock_transactions_type_check CHECK ((type = ANY (ARRAY['buy'::text, 'sell'::text])))
);


--
-- Name: stocks; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.stocks (
    id text NOT NULL,
    user_id text NOT NULL,
    symbol text NOT NULL,
    market text DEFAULT 'TW'::text,
    name text NOT NULL,
    shares numeric DEFAULT 0,
    avg_cost numeric DEFAULT 0,
    currency text DEFAULT 'TWD'::text,
    account_id text DEFAULT ''::text,
    created_at bigint,
    updated_at bigint,
    current_price numeric DEFAULT 0,
    stock_type text DEFAULT 'stock'::text,
    delisted bigint DEFAULT 0,
    CONSTRAINT stocks_avg_cost_check CHECK (((avg_cost >= (0)::numeric) AND ((avg_cost)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])))),
    CONSTRAINT stocks_shares_check CHECK (((shares >= (0)::numeric) AND ((shares)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text]))))
);


--
-- Name: system_bootstrap; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.system_bootstrap (
    id bigint NOT NULL,
    token_hash text DEFAULT ''::text NOT NULL,
    created_at bigint DEFAULT 0 NOT NULL,
    expires_at bigint DEFAULT 0 NOT NULL,
    consumed_at bigint DEFAULT 0 NOT NULL,
    completed_at bigint DEFAULT 0 NOT NULL,
    CONSTRAINT system_bootstrap_id_check CHECK ((id = 1))
);


--
-- Name: system_settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.system_settings (
    id bigint NOT NULL,
    public_registration bigint DEFAULT 1,
    allowed_registration_emails text DEFAULT ''::text,
    admin_ip_allowlist text DEFAULT ''::text,
    updated_at bigint DEFAULT 0,
    updated_by text DEFAULT ''::text,
    report_schedule_freq text DEFAULT 'off'::text,
    report_schedule_hour bigint DEFAULT 9,
    report_schedule_weekday bigint DEFAULT 1,
    report_schedule_day_of_month bigint DEFAULT 1,
    report_schedule_last_run bigint DEFAULT 0,
    report_schedule_last_summary text DEFAULT ''::text,
    report_schedule_user_ids text DEFAULT ''::text,
    server_time_offset bigint DEFAULT 0,
    audit_log_retention_days text DEFAULT '90'::text,
    route_audit_mode text DEFAULT 'security'::text,
    line_login_enabled bigint DEFAULT 0,
    transaction_photo_storage text DEFAULT ''::text,
    transaction_photo_max_bytes bigint DEFAULT 0,
    stock_auto_update_enabled bigint DEFAULT 1,
    stock_auto_update_interval_min bigint DEFAULT 10,
    stock_auto_update_last_run bigint DEFAULT 0,
    stock_auto_update_last_summary text DEFAULT ''::text,
    CONSTRAINT system_settings_id_check CHECK ((id = 1))
);


--
-- Name: transaction_attachments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.transaction_attachments (
    id text NOT NULL,
    user_id text NOT NULL,
    transaction_id text NOT NULL,
    storage text NOT NULL,
    local_path text DEFAULT ''::text,
    object_key text DEFAULT ''::text,
    bucket text DEFAULT ''::text,
    endpoint text DEFAULT ''::text,
    filename text NOT NULL,
    mime_type text NOT NULL,
    byte_size bigint DEFAULT 0,
    created_at bigint NOT NULL
);


--
-- Name: transaction_tag_links; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.transaction_tag_links (
    transaction_id text NOT NULL,
    tag_id text NOT NULL,
    user_id text NOT NULL,
    created_at bigint NOT NULL
);


--
-- Name: transaction_tags; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.transaction_tags (
    id text NOT NULL,
    user_id text NOT NULL,
    name text NOT NULL,
    name_key text NOT NULL,
    color text DEFAULT '#94a3b8'::text NOT NULL,
    is_active bigint DEFAULT 1 NOT NULL,
    created_at bigint NOT NULL,
    updated_at bigint NOT NULL
);


--
-- Name: transactions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.transactions (
    id text NOT NULL,
    user_id text NOT NULL,
    type text NOT NULL,
    amount numeric NOT NULL,
    currency text DEFAULT 'TWD'::text,
    original_amount numeric DEFAULT 0,
    fx_rate text DEFAULT '1'::text,
    date text NOT NULL,
    category_id text,
    account_id text,
    note text DEFAULT ''::text,
    linked_id text DEFAULT ''::text,
    created_at bigint,
    updated_at bigint,
    transfer_to_account_id text DEFAULT ''::text,
    tags text DEFAULT '[]'::text,
    fx_fee numeric DEFAULT 0,
    twd_amount numeric DEFAULT 0,
    exclude_from_stats bigint DEFAULT 0,
    source_recurring_id text DEFAULT ''::text,
    scheduled_date text DEFAULT ''::text,
    is_fx_fee bigint DEFAULT 0,
    ai_created bigint DEFAULT 0 NOT NULL,
    note_ai_modified bigint DEFAULT 0 NOT NULL,
    pre_ai_note text DEFAULT ''::text NOT NULL,
    repayment_summary_id text DEFAULT ''::text,
    client_ref text DEFAULT ''::text NOT NULL,
    CONSTRAINT transactions_amount_check CHECK (((amount >= (0)::numeric) AND ((amount)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])))),
    CONSTRAINT transactions_original_amount_check CHECK (((original_amount >= (0)::numeric) AND ((original_amount)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text]))))
);


--
-- Name: user_photo_keys; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.user_photo_keys (
    user_id text NOT NULL,
    wrapped_dek text NOT NULL,
    iv text NOT NULL,
    tag text NOT NULL,
    key_id text DEFAULT ''::text NOT NULL,
    created_at bigint NOT NULL
);


--
-- Name: user_settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.user_settings (
    user_id text NOT NULL,
    pinned_currencies text DEFAULT '[]'::text,
    default_currency text DEFAULT 'TWD'::text,
    dashboard_layout text DEFAULT '{}'::text,
    dashboard_layout_updated_at bigint DEFAULT 0,
    updated_at bigint,
    language text DEFAULT 'zh-TW'::text,
    ai_assist_enabled bigint DEFAULT 1 NOT NULL,
    push_bill_due bigint DEFAULT 1 NOT NULL,
    push_budget_exceeded bigint DEFAULT 1 NOT NULL,
    push_dividend bigint DEFAULT 1 NOT NULL,
    invoice_allocation_method text DEFAULT 'proportional'::text NOT NULL,
    push_ledger bigint DEFAULT 1 NOT NULL
);


--
-- Name: users; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.users (
    id text NOT NULL,
    email text NOT NULL,
    password_hash text NOT NULL,
    display_name text NOT NULL,
    created_at text,
    role text DEFAULT 'user'::text,
    is_admin bigint DEFAULT 0,
    timezone text DEFAULT 'Asia/Taipei'::text,
    theme_mode text DEFAULT 'system'::text,
    google_id text DEFAULT ''::text,
    google_sub text DEFAULT ''::text,
    line_id text DEFAULT ''::text,
    apple_id text DEFAULT ''::text,
    has_password bigint DEFAULT 0,
    avatar_url text DEFAULT ''::text,
    token_version bigint DEFAULT 0,
    passkey_credentials text DEFAULT '[]'::text,
    updated_at bigint DEFAULT 0,
    is_active bigint DEFAULT 1,
    admin_role text DEFAULT 'super'::text,
    email_verified_at bigint DEFAULT 0 NOT NULL
);


--
-- Name: web_push_scheduler_locks; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.web_push_scheduler_locks (
    lock_name text NOT NULL,
    lock_owner text DEFAULT ''::text NOT NULL,
    lock_until bigint DEFAULT 0 NOT NULL
);


--
-- Name: web_push_send_log; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.web_push_send_log (
    id text NOT NULL,
    user_id text NOT NULL,
    category text NOT NULL,
    event_key text NOT NULL,
    sent_at_utc text NOT NULL,
    send_status text DEFAULT 'success'::text NOT NULL,
    delivered bigint DEFAULT 0 NOT NULL,
    error_message text DEFAULT ''::text NOT NULL,
    CONSTRAINT web_push_send_log_category_check CHECK ((category = ANY (ARRAY['bill_due'::text, 'budget_exceeded'::text, 'dividend'::text]))),
    CONSTRAINT web_push_send_log_send_status_check CHECK ((send_status = ANY (ARRAY['success'::text, 'failed'::text])))
);


--
-- Name: web_push_subscriptions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.web_push_subscriptions (
    id text NOT NULL,
    user_id text NOT NULL,
    endpoint text NOT NULL,
    p256dh text NOT NULL,
    auth text NOT NULL,
    user_agent text DEFAULT ''::text NOT NULL,
    created_at bigint NOT NULL,
    updated_at bigint NOT NULL,
    last_success_at bigint DEFAULT 0,
    failure_count bigint DEFAULT 0 NOT NULL,
    disabled_at bigint DEFAULT 0
);


--
-- Name: web_push_vapid_config; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.web_push_vapid_config (
    id bigint NOT NULL,
    public_key text NOT NULL,
    created_at bigint NOT NULL,
    CONSTRAINT web_push_vapid_config_id_check CHECK ((id = 1))
);


--
-- Name: webhook_deliveries; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.webhook_deliveries (
    id text NOT NULL,
    subscription_id text NOT NULL,
    user_id text NOT NULL,
    event_type text NOT NULL,
    payload text NOT NULL,
    status text NOT NULL,
    attempts bigint DEFAULT 0 NOT NULL,
    last_status_code bigint DEFAULT 0,
    last_error text DEFAULT ''::text,
    response_body text DEFAULT ''::text,
    created_at bigint NOT NULL,
    updated_at bigint NOT NULL,
    next_retry_at bigint DEFAULT 0,
    delivered_at bigint DEFAULT 0
);


--
-- Name: webhook_subscriptions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.webhook_subscriptions (
    id text NOT NULL,
    user_id text NOT NULL,
    url text NOT NULL,
    secret_encrypted text NOT NULL,
    secret_prefix text DEFAULT ''::text NOT NULL,
    events text DEFAULT ''::text NOT NULL,
    active bigint DEFAULT 1 NOT NULL,
    created_at bigint NOT NULL,
    updated_at bigint NOT NULL,
    last_success_at bigint DEFAULT 0,
    last_failure_at bigint DEFAULT 0
);


--
-- Name: account_recovery_codes account_recovery_codes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.account_recovery_codes
    ADD CONSTRAINT account_recovery_codes_pkey PRIMARY KEY (id);


--
-- Name: account_recovery_sessions account_recovery_sessions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.account_recovery_sessions
    ADD CONSTRAINT account_recovery_sessions_pkey PRIMARY KEY (id);


--
-- Name: accounts accounts_initial_balance_finite; Type: CHECK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE public.accounts
    ADD CONSTRAINT accounts_initial_balance_finite CHECK (((initial_balance)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text]))) NOT VALID;


--
-- Name: accounts accounts_overseas_fee_rate_valid; Type: CHECK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE public.accounts
    ADD CONSTRAINT accounts_overseas_fee_rate_valid CHECK (((overseas_fee_rate IS NULL) OR ((overseas_fee_rate >= (0)::numeric) AND (overseas_fee_rate <= (100)::numeric) AND ((overseas_fee_rate)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text]))))) NOT VALID;


--
-- Name: accounts accounts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.accounts
    ADD CONSTRAINT accounts_pkey PRIMARY KEY (id);


--
-- Name: api_tokens api_tokens_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.api_tokens
    ADD CONSTRAINT api_tokens_pkey PRIMARY KEY (id);


--
-- Name: budgets budgets_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.budgets
    ADD CONSTRAINT budgets_pkey PRIMARY KEY (id);


--
-- Name: categories categories_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.categories
    ADD CONSTRAINT categories_pkey PRIMARY KEY (id);


--
-- Name: credit_card_repayment_summaries credit_card_repayment_summaries_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.credit_card_repayment_summaries
    ADD CONSTRAINT credit_card_repayment_summaries_pkey PRIMARY KEY (id);


--
-- Name: data_operation_audit_log data_operation_audit_log_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.data_operation_audit_log
    ADD CONSTRAINT data_operation_audit_log_pkey PRIMARY KEY (id);


--
-- Name: deleted_defaults deleted_defaults_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.deleted_defaults
    ADD CONSTRAINT deleted_defaults_pkey PRIMARY KEY (user_id, default_key);


--
-- Name: exchange_rate_settings exchange_rate_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.exchange_rate_settings
    ADD CONSTRAINT exchange_rate_settings_pkey PRIMARY KEY (user_id);


--
-- Name: exchange_rates exchange_rates_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.exchange_rates
    ADD CONSTRAINT exchange_rates_pkey PRIMARY KEY (user_id, currency);


--
-- Name: expense_invoice_items expense_invoice_items_invoice_id_position_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expense_invoice_items
    ADD CONSTRAINT expense_invoice_items_invoice_id_position_key UNIQUE (invoice_id, "position");


--
-- Name: expense_invoice_items expense_invoice_items_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expense_invoice_items
    ADD CONSTRAINT expense_invoice_items_pkey PRIMARY KEY (id);


--
-- Name: expense_invoices expense_invoices_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expense_invoices
    ADD CONSTRAINT expense_invoices_pkey PRIMARY KEY (id);


--
-- Name: expense_invoices expense_invoices_transaction_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expense_invoices
    ADD CONSTRAINT expense_invoices_transaction_id_key UNIQUE (transaction_id);


--
-- Name: expense_invoices expense_invoices_user_id_invoice_number_issue_date_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expense_invoices
    ADD CONSTRAINT expense_invoices_user_id_invoice_number_issue_date_key UNIQUE (user_id, invoice_number, issue_date);


--
-- Name: financial_ledgers financial_ledgers_data_owner_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.financial_ledgers
    ADD CONSTRAINT financial_ledgers_data_owner_id_key UNIQUE (data_owner_id);


--
-- Name: financial_ledgers financial_ledgers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.financial_ledgers
    ADD CONSTRAINT financial_ledgers_pkey PRIMARY KEY (id);


--
-- Name: invos_connections invos_connections_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invos_connections
    ADD CONSTRAINT invos_connections_pkey PRIMARY KEY (user_id);


--
-- Name: keyring_control keyring_control_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keyring_control
    ADD CONSTRAINT keyring_control_pkey PRIMARY KEY (id);


--
-- Name: keyring_keys keyring_keys_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keyring_keys
    ADD CONSTRAINT keyring_keys_pkey PRIMARY KEY (kid);


--
-- Name: keyring_keys keyring_keys_purpose_kid_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keyring_keys
    ADD CONSTRAINT keyring_keys_purpose_kid_key UNIQUE (purpose, kid);


--
-- Name: keyring_rotation_instances keyring_rotation_instances_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keyring_rotation_instances
    ADD CONSTRAINT keyring_rotation_instances_pkey PRIMARY KEY (instance_id);


--
-- Name: keyring_rotation_readiness keyring_rotation_readiness_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keyring_rotation_readiness
    ADD CONSTRAINT keyring_rotation_readiness_pkey PRIMARY KEY (instance_id, purpose, kid);


--
-- Name: keyring_rotation_schedules keyring_rotation_schedules_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keyring_rotation_schedules
    ADD CONSTRAINT keyring_rotation_schedules_pkey PRIMARY KEY (purpose);


--
-- Name: keyring_rotation_settings keyring_rotation_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keyring_rotation_settings
    ADD CONSTRAINT keyring_rotation_settings_pkey PRIMARY KEY (id);


--
-- Name: keyring_rotations keyring_rotations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keyring_rotations
    ADD CONSTRAINT keyring_rotations_pkey PRIMARY KEY (id);


--
-- Name: ledger_audit_log ledger_audit_log_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ledger_audit_log
    ADD CONSTRAINT ledger_audit_log_pkey PRIMARY KEY (id);


--
-- Name: ledger_invitations ledger_invitations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ledger_invitations
    ADD CONSTRAINT ledger_invitations_pkey PRIMARY KEY (id);


--
-- Name: ledger_invitations ledger_invitations_token_hash_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ledger_invitations
    ADD CONSTRAINT ledger_invitations_token_hash_key UNIQUE (token_hash);


--
-- Name: ledger_members ledger_members_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ledger_members
    ADD CONSTRAINT ledger_members_pkey PRIMARY KEY (ledger_id, user_id);


--
-- Name: line_bot_states line_bot_states_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.line_bot_states
    ADD CONSTRAINT line_bot_states_pkey PRIMARY KEY (line_user_id, ledger_id);


--
-- Name: line_expense_reminders line_expense_reminders_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.line_expense_reminders
    ADD CONSTRAINT line_expense_reminders_pkey PRIMARY KEY (id);


--
-- Name: login_attempt_logs login_attempt_logs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.login_attempt_logs
    ADD CONSTRAINT login_attempt_logs_pkey PRIMARY KEY (id);


--
-- Name: login_audit_logs login_audit_logs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.login_audit_logs
    ADD CONSTRAINT login_audit_logs_pkey PRIMARY KEY (id);


--
-- Name: login_sessions login_sessions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.login_sessions
    ADD CONSTRAINT login_sessions_pkey PRIMARY KEY (id);


--
-- Name: mcp_credentials mcp_credentials_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mcp_credentials
    ADD CONSTRAINT mcp_credentials_pkey PRIMARY KEY (id);


--
-- Name: mcp_oauth_authorization_codes mcp_oauth_authorization_codes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mcp_oauth_authorization_codes
    ADD CONSTRAINT mcp_oauth_authorization_codes_pkey PRIMARY KEY (code_hash);


--
-- Name: mcp_oauth_client_assertions mcp_oauth_client_assertions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mcp_oauth_client_assertions
    ADD CONSTRAINT mcp_oauth_client_assertions_pkey PRIMARY KEY (client_id, jti);


--
-- Name: mcp_oauth_clients mcp_oauth_clients_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mcp_oauth_clients
    ADD CONSTRAINT mcp_oauth_clients_pkey PRIMARY KEY (client_id);


--
-- Name: mcp_oauth_connections mcp_oauth_connections_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mcp_oauth_connections
    ADD CONSTRAINT mcp_oauth_connections_pkey PRIMARY KEY (user_id, client_id);


--
-- Name: mcp_oauth_tokens mcp_oauth_tokens_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mcp_oauth_tokens
    ADD CONSTRAINT mcp_oauth_tokens_pkey PRIMARY KEY (token_hash);


--
-- Name: mcp_transaction_idempotency mcp_transaction_idempotency_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mcp_transaction_idempotency
    ADD CONSTRAINT mcp_transaction_idempotency_pkey PRIMARY KEY (id);


--
-- Name: monthly_report_send_log monthly_report_send_log_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.monthly_report_send_log
    ADD CONSTRAINT monthly_report_send_log_pkey PRIMARY KEY (id);


--
-- Name: notification_ai_settings notification_ai_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notification_ai_settings
    ADD CONSTRAINT notification_ai_settings_pkey PRIMARY KEY (id);


--
-- Name: notification_capture_grants notification_capture_grants_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notification_capture_grants
    ADD CONSTRAINT notification_capture_grants_pkey PRIMARY KEY (session_id);


--
-- Name: notification_capture_grants notification_capture_grants_token_hash_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notification_capture_grants
    ADD CONSTRAINT notification_capture_grants_token_hash_key UNIQUE (token_hash);


--
-- Name: passkey_credentials passkey_credentials_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.passkey_credentials
    ADD CONSTRAINT passkey_credentials_pkey PRIMARY KEY (credential_id);


--
-- Name: push_devices push_devices_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.push_devices
    ADD CONSTRAINT push_devices_pkey PRIMARY KEY (id);


--
-- Name: reconciliation_import_profiles reconciliation_import_profiles_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.reconciliation_import_profiles
    ADD CONSTRAINT reconciliation_import_profiles_pkey PRIMARY KEY (id);


--
-- Name: reconciliation_items reconciliation_items_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.reconciliation_items
    ADD CONSTRAINT reconciliation_items_pkey PRIMARY KEY (id);


--
-- Name: reconciliation_sessions reconciliation_sessions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.reconciliation_sessions
    ADD CONSTRAINT reconciliation_sessions_pkey PRIMARY KEY (id);


--
-- Name: recurring recurring_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.recurring
    ADD CONSTRAINT recurring_pkey PRIMARY KEY (id);


--
-- Name: recurring_suggestion_dismissals recurring_suggestion_dismissals_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.recurring_suggestion_dismissals
    ADD CONSTRAINT recurring_suggestion_dismissals_pkey PRIMARY KEY (user_id, signature);


--
-- Name: repayment_plans repayment_plans_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.repayment_plans
    ADD CONSTRAINT repayment_plans_pkey PRIMARY KEY (id);


--
-- Name: report_schedules report_schedules_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.report_schedules
    ADD CONSTRAINT report_schedules_pkey PRIMARY KEY (id);


--
-- Name: restic_backup_runs restic_backup_runs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.restic_backup_runs
    ADD CONSTRAINT restic_backup_runs_pkey PRIMARY KEY (id);


--
-- Name: restic_backup_runs restic_backup_runs_scheduled_for_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.restic_backup_runs
    ADD CONSTRAINT restic_backup_runs_scheduled_for_key UNIQUE (scheduled_for);


--
-- Name: restic_backup_settings restic_backup_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.restic_backup_settings
    ADD CONSTRAINT restic_backup_settings_pkey PRIMARY KEY (id);


--
-- Name: savings_goals savings_goals_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.savings_goals
    ADD CONSTRAINT savings_goals_pkey PRIMARY KEY (id);


--
-- Name: stock_dividends stock_dividends_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stock_dividends
    ADD CONSTRAINT stock_dividends_pkey PRIMARY KEY (id);


--
-- Name: stock_dividends stock_dividends_values_nonnegative; Type: CHECK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE public.stock_dividends
    ADD CONSTRAINT stock_dividends_values_nonnegative CHECK (((amount >= (0)::numeric) AND (shares >= (0)::numeric) AND (cash_dividend >= (0)::numeric) AND (stock_dividend_shares >= (0)::numeric) AND ((amount)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])) AND ((shares)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])) AND ((cash_dividend)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])) AND ((stock_dividend_shares)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])))) NOT VALID;


--
-- Name: stock_month_close_prices stock_month_close_prices_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stock_month_close_prices
    ADD CONSTRAINT stock_month_close_prices_pkey PRIMARY KEY (symbol, year_month);


--
-- Name: stock_recurring stock_recurring_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stock_recurring
    ADD CONSTRAINT stock_recurring_pkey PRIMARY KEY (id);


--
-- Name: stock_recurring stock_recurring_values_nonnegative; Type: CHECK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE public.stock_recurring
    ADD CONSTRAINT stock_recurring_values_nonnegative CHECK (((amount >= (0)::numeric) AND (shares >= (0)::numeric) AND (price >= (0)::numeric) AND ((amount)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])) AND ((shares)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])) AND ((price)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])))) NOT VALID;


--
-- Name: stock_settings stock_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stock_settings
    ADD CONSTRAINT stock_settings_pkey PRIMARY KEY (user_id);


--
-- Name: stock_transactions stock_transactions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stock_transactions
    ADD CONSTRAINT stock_transactions_pkey PRIMARY KEY (id);


--
-- Name: stock_transactions stock_transactions_values_nonnegative; Type: CHECK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE public.stock_transactions
    ADD CONSTRAINT stock_transactions_values_nonnegative CHECK (((shares > (0)::numeric) AND (price >= (0)::numeric) AND (fee >= (0)::numeric) AND (tax >= (0)::numeric) AND ((shares)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])) AND ((price)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])) AND ((fee)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])) AND ((tax)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])))) NOT VALID;


--
-- Name: stocks stocks_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stocks
    ADD CONSTRAINT stocks_pkey PRIMARY KEY (id);


--
-- Name: system_bootstrap system_bootstrap_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.system_bootstrap
    ADD CONSTRAINT system_bootstrap_pkey PRIMARY KEY (id);


--
-- Name: system_settings system_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.system_settings
    ADD CONSTRAINT system_settings_pkey PRIMARY KEY (id);


--
-- Name: transaction_attachments transaction_attachments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transaction_attachments
    ADD CONSTRAINT transaction_attachments_pkey PRIMARY KEY (id);


--
-- Name: transaction_tag_links transaction_tag_links_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transaction_tag_links
    ADD CONSTRAINT transaction_tag_links_pkey PRIMARY KEY (transaction_id, tag_id);


--
-- Name: transaction_tags transaction_tags_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transaction_tags
    ADD CONSTRAINT transaction_tags_pkey PRIMARY KEY (id);


--
-- Name: transactions transactions_amount_nonnegative; Type: CHECK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE public.transactions
    ADD CONSTRAINT transactions_amount_nonnegative CHECK (((amount >= (0)::numeric) AND ((amount)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])))) NOT VALID;


--
-- Name: transactions transactions_fx_fee_nonnegative; Type: CHECK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE public.transactions
    ADD CONSTRAINT transactions_fx_fee_nonnegative CHECK (((fx_fee >= (0)::numeric) AND ((fx_fee)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])))) NOT VALID;


--
-- Name: transactions transactions_original_amount_nonnegative; Type: CHECK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE public.transactions
    ADD CONSTRAINT transactions_original_amount_nonnegative CHECK (((original_amount >= (0)::numeric) AND ((original_amount)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])))) NOT VALID;


--
-- Name: transactions transactions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transactions
    ADD CONSTRAINT transactions_pkey PRIMARY KEY (id);


--
-- Name: transactions transactions_twd_amount_nonnegative; Type: CHECK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE public.transactions
    ADD CONSTRAINT transactions_twd_amount_nonnegative CHECK (((twd_amount >= (0)::numeric) AND ((twd_amount)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])))) NOT VALID;


--
-- Name: transactions transactions_type_valid; Type: CHECK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE public.transactions
    ADD CONSTRAINT transactions_type_valid CHECK ((type = ANY (ARRAY['income'::text, 'expense'::text, 'transfer_in'::text, 'transfer_out'::text]))) NOT VALID;


--
-- Name: user_photo_keys user_photo_keys_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_photo_keys
    ADD CONSTRAINT user_photo_keys_pkey PRIMARY KEY (user_id);


--
-- Name: user_settings user_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_settings
    ADD CONSTRAINT user_settings_pkey PRIMARY KEY (user_id);


--
-- Name: users users_email_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_email_key UNIQUE (email);


--
-- Name: users users_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (id);


--
-- Name: web_push_scheduler_locks web_push_scheduler_locks_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.web_push_scheduler_locks
    ADD CONSTRAINT web_push_scheduler_locks_pkey PRIMARY KEY (lock_name);


--
-- Name: web_push_send_log web_push_send_log_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.web_push_send_log
    ADD CONSTRAINT web_push_send_log_pkey PRIMARY KEY (id);


--
-- Name: web_push_send_log web_push_send_log_user_id_category_event_key_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.web_push_send_log
    ADD CONSTRAINT web_push_send_log_user_id_category_event_key_key UNIQUE (user_id, category, event_key);


--
-- Name: web_push_subscriptions web_push_subscriptions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.web_push_subscriptions
    ADD CONSTRAINT web_push_subscriptions_pkey PRIMARY KEY (id);


--
-- Name: web_push_vapid_config web_push_vapid_config_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.web_push_vapid_config
    ADD CONSTRAINT web_push_vapid_config_pkey PRIMARY KEY (id);


--
-- Name: webhook_deliveries webhook_deliveries_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.webhook_deliveries
    ADD CONSTRAINT webhook_deliveries_pkey PRIMARY KEY (id);


--
-- Name: webhook_subscriptions webhook_subscriptions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.webhook_subscriptions
    ADD CONSTRAINT webhook_subscriptions_pkey PRIMARY KEY (id);


--
-- Name: idx_account_recovery_codes_hash; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_account_recovery_codes_hash ON public.account_recovery_codes USING btree (code_hash);


--
-- Name: idx_account_recovery_codes_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_account_recovery_codes_user ON public.account_recovery_codes USING btree (user_id, revoked_at, used_at);


--
-- Name: idx_account_recovery_sessions_token; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_account_recovery_sessions_token ON public.account_recovery_sessions USING btree (token_hash);


--
-- Name: idx_account_recovery_sessions_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_account_recovery_sessions_user ON public.account_recovery_sessions USING btree (user_id);


--
-- Name: idx_accounts_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_accounts_user ON public.accounts USING btree (user_id);


--
-- Name: idx_api_tokens_hash; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_api_tokens_hash ON public.api_tokens USING btree (token_hash);


--
-- Name: idx_api_tokens_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_api_tokens_user ON public.api_tokens USING btree (user_id, revoked_at);


--
-- Name: idx_budgets_user_period; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_budgets_user_period ON public.budgets USING btree (user_id, year_month);


--
-- Name: idx_cat_user_parent_sort; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_cat_user_parent_sort ON public.categories USING btree (user_id, parent_id, sort_order);


--
-- Name: idx_cat_user_type; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_cat_user_type ON public.categories USING btree (user_id, type);


--
-- Name: idx_ccr_summaries_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_ccr_summaries_user ON public.credit_card_repayment_summaries USING btree (user_id);


--
-- Name: idx_data_audit_action; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_data_audit_action ON public.data_operation_audit_log USING btree (action);


--
-- Name: idx_data_audit_time; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_data_audit_time ON public.data_operation_audit_log USING btree ("timestamp" DESC);


--
-- Name: idx_data_audit_user_time; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_data_audit_user_time ON public.data_operation_audit_log USING btree (user_id, "timestamp" DESC);


--
-- Name: idx_expense_invoices_retry; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_expense_invoices_retry ON public.expense_invoices USING btree (retry_match_at, user_id) WHERE (retry_match_at IS NOT NULL);


--
-- Name: idx_expense_invoices_unlinked; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_expense_invoices_unlinked ON public.expense_invoices USING btree (user_id, issue_date, invoice_total) WHERE (transaction_id IS NULL);


--
-- Name: idx_expense_invoices_user_date; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_expense_invoices_user_date ON public.expense_invoices USING btree (user_id, issue_date DESC, id DESC);


--
-- Name: idx_keyring_one_active; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_keyring_one_active ON public.keyring_keys USING btree (purpose) WHERE (status = 'active'::text);


--
-- Name: idx_keyring_one_legacy_non_photo; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_keyring_one_legacy_non_photo ON public.keyring_keys USING btree (purpose) WHERE ((purpose <> 'photo'::text) AND (accept_legacy = 1) AND (status = ANY (ARRAY['active'::text, 'previous'::text])));


--
-- Name: idx_keyring_one_pending; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_keyring_one_pending ON public.keyring_keys USING btree (purpose) WHERE (status = 'pending'::text);


--
-- Name: idx_keyring_rotation_instances_seen; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_keyring_rotation_instances_seen ON public.keyring_rotation_instances USING btree (last_seen_at);


--
-- Name: idx_keyring_rotation_one_inflight; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_keyring_rotation_one_inflight ON public.keyring_rotations USING btree (purpose) WHERE (status = ANY (ARRAY['prepared'::text, 'running'::text, 'paused'::text]));


--
-- Name: idx_keyring_rotation_readiness_target; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_keyring_rotation_readiness_target ON public.keyring_rotation_readiness USING btree (purpose, kid, checked_at);


--
-- Name: idx_keyring_rotations_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_keyring_rotations_status ON public.keyring_rotations USING btree (status, updated_at);


--
-- Name: idx_ledger_audit_log_actor_time; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_ledger_audit_log_actor_time ON public.ledger_audit_log USING btree (actor_user_id, created_at DESC);


--
-- Name: idx_ledger_audit_log_ledger_time; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_ledger_audit_log_ledger_time ON public.ledger_audit_log USING btree (ledger_id, created_at DESC);


--
-- Name: idx_ledger_invitations_pending; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_ledger_invitations_pending ON public.ledger_invitations USING btree (ledger_id, expires_at) WHERE ((accepted_at = 0) AND (revoked_at = 0));


--
-- Name: idx_ledger_members_owner; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_ledger_members_owner ON public.ledger_members USING btree (ledger_id) WHERE (role = 'owner'::text);


--
-- Name: idx_ledger_members_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_ledger_members_user ON public.ledger_members USING btree (user_id, ledger_id);


--
-- Name: idx_line_expense_reminders_enabled_freq; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_line_expense_reminders_enabled_freq ON public.line_expense_reminders USING btree (enabled, freq);


--
-- Name: idx_line_expense_reminders_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_line_expense_reminders_user ON public.line_expense_reminders USING btree (user_id);


--
-- Name: idx_login_attempt_email_time; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_login_attempt_email_time ON public.login_attempt_logs USING btree (email, login_at DESC);


--
-- Name: idx_login_attempt_time; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_login_attempt_time ON public.login_attempt_logs USING btree (login_at DESC);


--
-- Name: idx_login_audit_time; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_login_audit_time ON public.login_audit_logs USING btree (login_at DESC);


--
-- Name: idx_login_audit_user_time; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_login_audit_user_time ON public.login_audit_logs USING btree (user_id, login_at DESC);


--
-- Name: idx_login_sessions_token; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_login_sessions_token ON public.login_sessions USING btree (token_hash);


--
-- Name: idx_login_sessions_user_active; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_login_sessions_user_active ON public.login_sessions USING btree (user_id, revoked_at, login_at DESC);


--
-- Name: idx_mcp_credentials_hash; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_mcp_credentials_hash ON public.mcp_credentials USING btree (token_hash);


--
-- Name: idx_mcp_credentials_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_mcp_credentials_user ON public.mcp_credentials USING btree (user_id, revoked_at);


--
-- Name: idx_mcp_idempotency_expires; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_mcp_idempotency_expires ON public.mcp_transaction_idempotency USING btree (expires_at);


--
-- Name: idx_mcp_idempotency_key; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_mcp_idempotency_key ON public.mcp_transaction_idempotency USING btree (credential_id, ledger_id, idempotency_key);


--
-- Name: idx_mcp_oauth_assertions_expires; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_mcp_oauth_assertions_expires ON public.mcp_oauth_client_assertions USING btree (expires_at);


--
-- Name: idx_mcp_oauth_clients_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_mcp_oauth_clients_created ON public.mcp_oauth_clients USING btree (created_at);


--
-- Name: idx_mcp_oauth_codes_client; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_mcp_oauth_codes_client ON public.mcp_oauth_authorization_codes USING btree (client_id, expires_at);


--
-- Name: idx_mcp_oauth_codes_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_mcp_oauth_codes_user ON public.mcp_oauth_authorization_codes USING btree (user_id, expires_at);


--
-- Name: idx_mcp_oauth_connections_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_mcp_oauth_connections_user ON public.mcp_oauth_connections USING btree (user_id);


--
-- Name: idx_mcp_oauth_tokens_client; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_mcp_oauth_tokens_client ON public.mcp_oauth_tokens USING btree (client_id, expires_at);


--
-- Name: idx_mcp_oauth_tokens_family; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_mcp_oauth_tokens_family ON public.mcp_oauth_tokens USING btree (family_id, revoked_at);


--
-- Name: idx_mcp_oauth_tokens_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_mcp_oauth_tokens_user ON public.mcp_oauth_tokens USING btree (user_id, revoked_at, expires_at);


--
-- Name: idx_monthly_report_send_log_schedule; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_monthly_report_send_log_schedule ON public.monthly_report_send_log USING btree (schedule_id, year_month DESC);


--
-- Name: idx_monthly_report_send_log_user_ledger_month; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_monthly_report_send_log_user_ledger_month ON public.monthly_report_send_log USING btree (user_id, ledger_id, year_month);


--
-- Name: idx_passkey_credentials_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_passkey_credentials_user ON public.passkey_credentials USING btree (user_id);


--
-- Name: idx_push_devices_token; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_push_devices_token ON public.push_devices USING btree (platform, token);


--
-- Name: idx_push_devices_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_push_devices_user ON public.push_devices USING btree (user_id);


--
-- Name: idx_reconciliation_items_session; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_reconciliation_items_session ON public.reconciliation_items USING btree (session_id, kind, date);


--
-- Name: idx_reconciliation_profiles_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_reconciliation_profiles_user ON public.reconciliation_import_profiles USING btree (user_id, updated_at DESC);


--
-- Name: idx_reconciliation_sessions_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_reconciliation_sessions_user ON public.reconciliation_sessions USING btree (user_id, created_at DESC);


--
-- Name: idx_recurring_suggestion_dismissals_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_recurring_suggestion_dismissals_user ON public.recurring_suggestion_dismissals USING btree (user_id);


--
-- Name: idx_recurring_user_active; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_recurring_user_active ON public.recurring USING btree (user_id, is_active);


--
-- Name: idx_repayment_plans_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_repayment_plans_user ON public.repayment_plans USING btree (user_id, start_date);


--
-- Name: idx_report_schedules_enabled_freq; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_report_schedules_enabled_freq ON public.report_schedules USING btree (enabled, freq);


--
-- Name: idx_report_schedules_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_report_schedules_user ON public.report_schedules USING btree (user_id);


--
-- Name: idx_restic_backup_one_active; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_restic_backup_one_active ON public.restic_backup_runs USING btree ((1)) WHERE (status = ANY (ARRAY['queued'::text, 'running'::text]));


--
-- Name: idx_savings_goals_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_savings_goals_user ON public.savings_goals USING btree (user_id, created_at);


--
-- Name: idx_stock_dividends_user_stock; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_stock_dividends_user_stock ON public.stock_dividends USING btree (user_id, stock_id);


--
-- Name: idx_stock_tx_recurring_period; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_stock_tx_recurring_period ON public.stock_transactions USING btree (user_id, recurring_plan_id, period_start_date) WHERE ((recurring_plan_id <> ''::text) AND (period_start_date <> ''::text));


--
-- Name: idx_stock_tx_user_date; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_stock_tx_user_date ON public.stock_transactions USING btree (user_id, date DESC);


--
-- Name: idx_stock_tx_user_stock; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_stock_tx_user_stock ON public.stock_transactions USING btree (user_id, stock_id);


--
-- Name: idx_stocks_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_stocks_user ON public.stocks USING btree (user_id);


--
-- Name: idx_transaction_tag_links_tag; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_transaction_tag_links_tag ON public.transaction_tag_links USING btree (user_id, tag_id);


--
-- Name: idx_transaction_tags_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_transaction_tags_name ON public.transaction_tags USING btree (user_id, name_key);


--
-- Name: idx_transactions_client_ref; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_transactions_client_ref ON public.transactions USING btree (user_id, client_ref) WHERE (client_ref <> ''::text);


--
-- Name: idx_transactions_repayment_summary; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_transactions_repayment_summary ON public.transactions USING btree (repayment_summary_id) WHERE (repayment_summary_id <> ''::text);


--
-- Name: idx_transactions_user_account; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_transactions_user_account ON public.transactions USING btree (user_id, account_id);


--
-- Name: idx_transactions_user_category; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_transactions_user_category ON public.transactions USING btree (user_id, category_id);


--
-- Name: idx_transactions_user_date; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_transactions_user_date ON public.transactions USING btree (user_id, date DESC);


--
-- Name: idx_transactions_user_date_stats; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_transactions_user_date_stats ON public.transactions USING btree (user_id, date DESC, exclude_from_stats);


--
-- Name: idx_transactions_user_type_date; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_transactions_user_type_date ON public.transactions USING btree (user_id, type, date DESC);


--
-- Name: idx_tx_attachments_tx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tx_attachments_tx ON public.transaction_attachments USING btree (user_id, transaction_id, created_at);


--
-- Name: idx_web_push_send_log_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_web_push_send_log_user ON public.web_push_send_log USING btree (user_id, category, sent_at_utc DESC);


--
-- Name: idx_web_push_subscriptions_endpoint; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_web_push_subscriptions_endpoint ON public.web_push_subscriptions USING btree (endpoint);


--
-- Name: idx_web_push_subscriptions_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_web_push_subscriptions_user ON public.web_push_subscriptions USING btree (user_id, disabled_at);


--
-- Name: idx_webhook_deliveries_pending; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_webhook_deliveries_pending ON public.webhook_deliveries USING btree (status, next_retry_at);


--
-- Name: idx_webhook_deliveries_sub; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_webhook_deliveries_sub ON public.webhook_deliveries USING btree (subscription_id, created_at);


--
-- Name: idx_webhook_deliveries_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_webhook_deliveries_user ON public.webhook_deliveries USING btree (user_id, created_at);


--
-- Name: idx_webhook_subs_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_webhook_subs_user ON public.webhook_subscriptions USING btree (user_id, active);


--
-- Name: transactions lock_invoice_before_transaction_delete; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER lock_invoice_before_transaction_delete BEFORE DELETE ON public.transactions FOR EACH ROW EXECUTE FUNCTION public.lock_invoice_before_transaction_delete();


--
-- Name: transactions match_expense_invoice_after_transaction; Type: TRIGGER; Schema: public; Owner: -
--

CREATE CONSTRAINT TRIGGER match_expense_invoice_after_transaction AFTER INSERT OR DELETE OR UPDATE ON public.transactions DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION public.match_expense_invoice_after_transaction();


--
-- Name: users protect_shared_ledger_owner; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER protect_shared_ledger_owner BEFORE DELETE ON public.users FOR EACH ROW EXECUTE FUNCTION public.protect_shared_ledger_owner();


--
-- Name: expense_invoice_items expense_invoice_items_category_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expense_invoice_items
    ADD CONSTRAINT expense_invoice_items_category_id_fkey FOREIGN KEY (category_id) REFERENCES public.categories(id) ON DELETE SET NULL;


--
-- Name: expense_invoice_items expense_invoice_items_invoice_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expense_invoice_items
    ADD CONSTRAINT expense_invoice_items_invoice_id_fkey FOREIGN KEY (invoice_id) REFERENCES public.expense_invoices(id) ON DELETE CASCADE;


--
-- Name: expense_invoice_items expense_invoice_items_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expense_invoice_items
    ADD CONSTRAINT expense_invoice_items_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: expense_invoices expense_invoices_transaction_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expense_invoices
    ADD CONSTRAINT expense_invoices_transaction_id_fkey FOREIGN KEY (transaction_id) REFERENCES public.transactions(id) ON DELETE SET NULL;


--
-- Name: expense_invoices expense_invoices_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expense_invoices
    ADD CONSTRAINT expense_invoices_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: financial_ledgers financial_ledgers_owner_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.financial_ledgers
    ADD CONSTRAINT financial_ledgers_owner_user_id_fkey FOREIGN KEY (owner_user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: invos_connections invos_connections_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invos_connections
    ADD CONSTRAINT invos_connections_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: ledger_audit_log ledger_audit_log_ledger_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ledger_audit_log
    ADD CONSTRAINT ledger_audit_log_ledger_id_fkey FOREIGN KEY (ledger_id) REFERENCES public.financial_ledgers(id) ON DELETE CASCADE;


--
-- Name: ledger_invitations ledger_invitations_invited_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ledger_invitations
    ADD CONSTRAINT ledger_invitations_invited_by_fkey FOREIGN KEY (invited_by) REFERENCES public.users(id) ON DELETE SET NULL;


--
-- Name: ledger_invitations ledger_invitations_ledger_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ledger_invitations
    ADD CONSTRAINT ledger_invitations_ledger_id_fkey FOREIGN KEY (ledger_id) REFERENCES public.financial_ledgers(id) ON DELETE CASCADE;


--
-- Name: ledger_members ledger_members_ledger_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ledger_members
    ADD CONSTRAINT ledger_members_ledger_id_fkey FOREIGN KEY (ledger_id) REFERENCES public.financial_ledgers(id) ON DELETE CASCADE;


--
-- Name: ledger_members ledger_members_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ledger_members
    ADD CONSTRAINT ledger_members_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: monthly_report_send_log monthly_report_send_log_user_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.monthly_report_send_log
    ADD CONSTRAINT monthly_report_send_log_user_fk FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: notification_capture_grants notification_capture_grants_session_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notification_capture_grants
    ADD CONSTRAINT notification_capture_grants_session_id_fkey FOREIGN KEY (session_id) REFERENCES public.login_sessions(id) ON DELETE CASCADE;


--
-- Name: reconciliation_items reconciliation_items_session_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.reconciliation_items
    ADD CONSTRAINT reconciliation_items_session_id_fkey FOREIGN KEY (session_id) REFERENCES public.reconciliation_sessions(id) ON DELETE CASCADE;


--
-- Name: stock_dividends stock_dividends_stock_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stock_dividends
    ADD CONSTRAINT stock_dividends_stock_fk FOREIGN KEY (stock_id) REFERENCES public.stocks(id) ON DELETE CASCADE;


--
-- Name: stock_recurring stock_recurring_stock_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stock_recurring
    ADD CONSTRAINT stock_recurring_stock_fk FOREIGN KEY (stock_id) REFERENCES public.stocks(id) ON DELETE CASCADE;


--
-- Name: stock_transactions stock_transactions_stock_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stock_transactions
    ADD CONSTRAINT stock_transactions_stock_fk FOREIGN KEY (stock_id) REFERENCES public.stocks(id) ON DELETE CASCADE;


--
-- Name: web_push_send_log web_push_send_log_user_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.web_push_send_log
    ADD CONSTRAINT web_push_send_log_user_fk FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: web_push_subscriptions web_push_subscriptions_user_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.web_push_subscriptions
    ADD CONSTRAINT web_push_subscriptions_user_fk FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- PostgreSQL database dump complete
--

CREATE TABLE public.apple_grants (
    id text NOT NULL,
    user_id text,
    client_id text NOT NULL,
    refresh_secret text NOT NULL,
    subject_hash text DEFAULT '' NOT NULL,
    revoke_after bigint DEFAULT 0 NOT NULL,
    revoke_deadline bigint DEFAULT 0 NOT NULL
);

ALTER TABLE ONLY public.apple_grants
    ADD CONSTRAINT apple_grants_pkey PRIMARY KEY (id);

CREATE UNIQUE INDEX idx_apple_grants_user_client ON public.apple_grants USING btree (user_id, client_id);

CREATE TABLE public.apple_grant_flights (
    subject_hash text NOT NULL,
    holder text NOT NULL,
    expires_at bigint NOT NULL
);
ALTER TABLE ONLY public.apple_grant_flights
    ADD CONSTRAINT apple_grant_flights_pkey PRIMARY KEY (subject_hash);
