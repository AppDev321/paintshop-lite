-- Rollback-only privilege check. Execute after foundation and authorization migrations.
BEGIN;
DO $$ BEGIN
 IF has_function_privilege('anon','public.sync_confirm_bill(uuid,uuid,uuid,uuid,jsonb)','EXECUTE')
 OR has_table_privilege('authenticated','public.bills','INSERT')
 OR has_table_privilege('authenticated','public.ledger_entries','INSERT')
 THEN RAISE EXCEPTION 'Unsafe sales sync permissions'; END IF;
END $$;
ROLLBACK;
-- Required tests: exact retry; operation-id payload mismatch; duplicate bill number;
-- device/worker/shop isolation; invalid product; quantity/rate rounding; discounts;
-- multiple accounts; customer full payment; unpaid/credit rejection; unsupported
-- recovery/advance/commission rejection; malformed ledger; atomic rollback.
