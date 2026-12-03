-- Rollback-only permission check. Fixture tests still required.
BEGIN;
DO $$ BEGIN
 IF has_function_privilege('anon','public.sync_khata_settlement(uuid,uuid,uuid,text,uuid,jsonb)','EXECUTE')
 THEN RAISE EXCEPTION 'Unsafe settlement permissions'; END IF;
END $$;
ROLLBACK;
-- Test FIFO allocation, partial recovery, opening-debt remainder, excess
-- recovery, painter cash shortfall, return commission deductions, offsets,
-- stale allocations, replay, malformed entries and cross-shop IDs.
-- Client conflict reconciliation and full historical import are prerequisites
-- for production use. Server timestamp/order reconciliation is required.
