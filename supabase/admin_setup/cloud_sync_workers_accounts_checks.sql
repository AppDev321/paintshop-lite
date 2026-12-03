-- Execute after the sync drafts, with rollback-only test fixtures.
-- Verify create worker + cash account atomicity, same operation replay,
-- changed payload rejection, duplicate name, stale worker version,
-- nonzero cash deactivation rejection, cross-tenant actor and target denial.
-- Test zero and nonzero opening, balanced postings, exact replay, invalid entry IDs,
-- wrong account/amount, stale version, and competing opening-equity IDs.
-- Account rename/archive/deactivate now require the next record version.
-- Legacy queued status operations without version need explicit reconciliation.
-- Repair initialization and other financial handlers remain pending.
-- Existing outbox lacks actor ID: preserve actor from durable audit/operation
-- envelope in a subsequent local schema change; never infer current worker.
BEGIN;
DO $$
BEGIN
 IF has_function_privilege('anon','public.sync_worker_account(uuid,uuid,uuid,text,uuid,jsonb)','EXECUTE') THEN
   RAISE EXCEPTION 'Unexpected anonymous execute permission';
 END IF;
END;
$$;
ROLLBACK;
