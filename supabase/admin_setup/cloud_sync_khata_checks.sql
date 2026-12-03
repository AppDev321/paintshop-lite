-- Run after prior sync drafts. No live customer fixture writes.
BEGIN;
DO $$
BEGIN
 IF has_function_privilege('anon','public.sync_khata_opening_advance(uuid,uuid,uuid,text,uuid,jsonb)','EXECUTE')
 OR has_table_privilege('authenticated','public.ledger_entries','INSERT')
 THEN RAISE EXCEPTION 'Unsafe khata permissions'; END IF;
END;
$$;
ROLLBACK;
-- Required runtime fixtures: all four opening directions, duplicate opening,
-- customer/painter advance, insufficient painter cash, wrong person/account,
-- balanced postings, same-ID retry, changed payload, cross-tenant denial,
-- conflicting system account IDs and atomic rollback.
-- Recovery, offsets and payment allocations are NOT supported by this draft.
