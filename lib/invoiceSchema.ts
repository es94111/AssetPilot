import type { DatabaseLike } from './db';

export const INVOICE_TABLES = ['expense_invoice_items', 'expense_invoices', 'invos_connections'] as const;

export function ensureInvoiceSchema(db: DatabaseLike): void {
  db.run(`ALTER TABLE user_settings ADD COLUMN IF NOT EXISTS invoice_allocation_method
    TEXT NOT NULL DEFAULT 'proportional'`);
  db.run(`CREATE TABLE IF NOT EXISTS invos_connections (
    user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    token_ciphertext TEXT NOT NULL,
    revision TEXT NOT NULL
  )`);
  db.run(`CREATE TABLE IF NOT EXISTS expense_invoices (
    id TEXT PRIMARY KEY,
    user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    invoice_number TEXT NOT NULL,
    issue_date TEXT NOT NULL,
    issued_at TEXT NOT NULL,
    period TEXT NOT NULL,
    seller_name TEXT NOT NULL,
    seller_id TEXT NOT NULL,
    invoice_total BIGINT NOT NULL CHECK (invoice_total >= 0),
    details_discount_total TEXT NOT NULL DEFAULT '0',
    transaction_id TEXT UNIQUE REFERENCES transactions(id) ON DELETE SET NULL,
    bound_amount BIGINT CHECK (bound_amount >= 0),
    auto_match_blocked BOOLEAN NOT NULL DEFAULT FALSE,
    voucher_amount BIGINT CHECK (voucher_amount >= 0),
    fully_voucher_covered BOOLEAN NOT NULL DEFAULT FALSE,
    retry_match_at BIGINT,
    allocation_method TEXT NOT NULL CHECK (allocation_method IN ('proportional', 'manual')),
    UNIQUE (user_id, invoice_number, issue_date)
  )`);
  db.run(`ALTER TABLE expense_invoices
    ADD COLUMN IF NOT EXISTS details_discount_total TEXT NOT NULL DEFAULT '0',
    ADD COLUMN IF NOT EXISTS fully_voucher_covered BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS retry_match_at BIGINT`);
  db.run(`CREATE INDEX IF NOT EXISTS idx_expense_invoices_user_date
    ON expense_invoices(user_id, issue_date DESC, id DESC)`);
  db.run(`CREATE INDEX IF NOT EXISTS idx_expense_invoices_unlinked
    ON expense_invoices(user_id, issue_date, invoice_total) WHERE transaction_id IS NULL`);
  db.run(`CREATE INDEX IF NOT EXISTS idx_expense_invoices_retry
    ON expense_invoices(retry_match_at, user_id) WHERE retry_match_at IS NOT NULL`);
  db.run(`CREATE TABLE IF NOT EXISTS expense_invoice_items (
    id TEXT PRIMARY KEY,
    user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    invoice_id TEXT NOT NULL REFERENCES expense_invoices(id) ON DELETE CASCADE,
    position INTEGER NOT NULL,
    name TEXT NOT NULL,
    quantity TEXT,
    unit_price TEXT,
    subtotal TEXT NOT NULL,
    adjusted_subtotal TEXT NOT NULL,
    category_id TEXT REFERENCES categories(id) ON DELETE SET NULL,
    manual_amount BIGINT CHECK (manual_amount >= 0),
    UNIQUE (invoice_id, position)
  )`);

  // Deferred matching sees an entire batch of transactions before evaluating candidate counts.
  db.run(`CREATE OR REPLACE FUNCTION match_expense_invoices(
    target_user TEXT, target_date TEXT DEFAULT NULL, target_amount NUMERIC DEFAULT NULL
  ) RETURNS INTEGER LANGUAGE plpgsql AS $$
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
  $$`);
  // Take the ledger lock before PostgreSQL's FK action locks the linked invoice.
  db.run(`CREATE OR REPLACE FUNCTION lock_invoice_before_transaction_delete()
  RETURNS TRIGGER LANGUAGE plpgsql AS $$
  BEGIN
    PERFORM pg_advisory_xact_lock(hashtextextended('assetpilot:expense-invoices:' || OLD.user_id, 0));
    RETURN OLD;
  END;
  $$`);
  db.run(`CREATE OR REPLACE TRIGGER lock_invoice_before_transaction_delete
    BEFORE DELETE ON transactions FOR EACH ROW EXECUTE FUNCTION lock_invoice_before_transaction_delete()`);
  db.run(`CREATE OR REPLACE FUNCTION match_expense_invoice_after_transaction()
  RETURNS TRIGGER LANGUAGE plpgsql AS $$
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
  $$`);
  db.run(`DO $$ BEGIN
    IF EXISTS (
      SELECT 1 FROM pg_trigger
      WHERE tgrelid = 'transactions'::regclass AND tgname = 'match_expense_invoice_after_transaction'
        AND (tgtype::INTEGER & 8) = 0
    ) THEN
      DROP TRIGGER match_expense_invoice_after_transaction ON transactions;
    END IF;
    CREATE CONSTRAINT TRIGGER match_expense_invoice_after_transaction
    AFTER INSERT OR UPDATE OR DELETE ON transactions
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
    EXECUTE FUNCTION match_expense_invoice_after_transaction();
  EXCEPTION WHEN duplicate_object THEN NULL;
  END $$`);
}
