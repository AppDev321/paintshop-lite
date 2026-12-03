-- Run after prerequisites in a rollback-only test environment.
BEGIN;
DO $$
BEGIN
 IF has_function_privilege('anon','public.sync_person(uuid,uuid,uuid,text,uuid,jsonb)','EXECUTE')
 OR has_table_privilege('authenticated','public.customers','INSERT')
 OR has_table_privilege('authenticated','public.painters','UPDATE')
 THEN RAISE EXCEPTION 'Unsafe person privileges'; END IF;
END;
$$;
ROLLBACK;
-- Required fixtures: customer missing phone; painter without phone; +92
-- normalization; duplicate phone and phoneless painter name; stale edit;
-- cross-shop ID and actor; inactive/merged record; exact operation replay.
-- Legacy outbox without version must be reconciled explicitly.
-- Customer/painter created inside billing must be included in that atomic
-- operation; opening balances, recoveries, commissions, offsets, merge and
-- status handlers are not included here.
