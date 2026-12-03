-- Run ONLY on a disposable database after installing the migration.
BEGIN;
DO $$
BEGIN
 IF has_function_privilege('anon','public.sync_confirm_bill(uuid,uuid,uuid,uuid,jsonb)','EXECUTE')
 OR NOT has_function_privilege('authenticated','public.sync_confirm_bill(uuid,uuid,uuid,uuid,jsonb)','EXECUTE')
 OR has_table_privilege('authenticated','public.bills','INSERT')
 OR has_table_privilege('authenticated','public.ledger_entries','INSERT')
 OR has_function_privilege('authenticated','private.sync_begin_operation(uuid,uuid,text,uuid,jsonb)','EXECUTE')
 THEN RAISE EXCEPTION 'Unsafe sync privileges'; END IF;
END $$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{}',true);
SELECT set_config('request.jwt.claim.sub','',true);
DO $$
BEGIN
 BEGIN
  PERFORM public.sync_confirm_bill(gen_random_uuid(),gen_random_uuid(),gen_random_uuid(),gen_random_uuid(),'{}'::jsonb);
  RAISE EXCEPTION 'Unauthenticated request unexpectedly accepted';
 EXCEPTION WHEN insufficient_privilege THEN
  IF SQLERRM <> 'SYNC_INVALID_IDENTITY' THEN RAISE; END IF;
 END;
END $$;
RESET ROLE;
ROLLBACK;
-- Positive financial fixtures, cross-shop tests and actual device retry remain required.
