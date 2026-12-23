-- 對應 lib/db.ts 的 ensureSharedLedgerOwnerProtection，可以重複執行。
CREATE OR REPLACE FUNCTION protect_shared_ledger_owner() RETURNS trigger AS $$
    BEGIN
      IF EXISTS (SELECT 1 FROM financial_ledgers WHERE owner_user_id = OLD.id AND is_shared = 1) THEN
        RAISE EXCEPTION 'LEDGER_OWNERSHIP_TRANSFER_REQUIRED';
      END IF;
      RETURN OLD;
    END;
  $$ LANGUAGE plpgsql;

CREATE OR REPLACE TRIGGER protect_shared_ledger_owner BEFORE DELETE ON users FOR EACH ROW EXECUTE FUNCTION protect_shared_ledger_owner();
