BEGIN;

CREATE TABLE public.super_admins (
    user_id uuid PRIMARY KEY REFERENCES auth.users(id),
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.super_admins ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.super_admins FROM PUBLIC, anon, authenticated;

ALTER TABLE public.shop_devices ADD COLUMN license_revision bigint NOT NULL DEFAULT 0 CHECK (license_revision >= 0);
ALTER TABLE public.shop_subscriptions ADD COLUMN renewal_operation_id uuid UNIQUE;

-- A transaction and its postings must balance at commit.
CREATE FUNCTION public.check_ledger_balance() RETURNS trigger
LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
    target_shop uuid;
    target_transaction uuid;
    entry_count bigint;
    difference numeric;
BEGIN
    target_shop := NEW.shop_id;
    IF TG_TABLE_NAME = 'financial_transactions' THEN
        target_transaction := NEW.id;
    ELSE
        target_transaction := NEW.transaction_id;
    END IF;
    SELECT count(*), coalesce(sum(debit_amount::numeric - credit_amount),0)
      INTO entry_count, difference
      FROM public.ledger_entries
     WHERE shop_id = target_shop AND transaction_id = target_transaction;
    IF entry_count < 2 OR difference <> 0 THEN
        RAISE EXCEPTION 'Unbalanced financial transaction %', target_transaction;
    END IF;
    RETURN NULL;
END;
$$;
CREATE CONSTRAINT TRIGGER check_transaction_balance
AFTER INSERT ON public.financial_transactions DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW EXECUTE FUNCTION public.check_ledger_balance();
CREATE CONSTRAINT TRIGGER check_posting_balance
AFTER INSERT ON public.ledger_entries DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW EXECUTE FUNCTION public.check_ledger_balance();

CREATE FUNCTION public.prevent_posted_mutation() RETURNS trigger
LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
    RAISE EXCEPTION 'Posted records are immutable; use a reversal';
END;
$$;
CREATE TRIGGER immutable_transactions BEFORE UPDATE OR DELETE ON public.financial_transactions
FOR EACH ROW EXECUTE FUNCTION public.prevent_posted_mutation();
CREATE TRIGGER immutable_entries BEFORE UPDATE OR DELETE ON public.ledger_entries
FOR EACH ROW EXECUTE FUNCTION public.prevent_posted_mutation();
CREATE TRIGGER immutable_audit BEFORE UPDATE OR DELETE ON public.audit_history
FOR EACH ROW EXECUTE FUNCTION public.prevent_posted_mutation();
REVOKE ALL ON FUNCTION public.check_ledger_balance() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.prevent_posted_mutation() FROM PUBLIC, anon, authenticated;

-- No client permissions are granted in this schema-only milestone.
-- Device identity, activation, license verification and validated RPCs follow separately.

COMMIT;
