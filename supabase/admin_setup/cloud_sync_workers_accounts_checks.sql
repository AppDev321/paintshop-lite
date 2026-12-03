-- Execute after the sync drafts, with rollback-only test fixtures.
-- Verify create worker + cash account atomicity, same operation replay,
-- changed payload rejection, duplicate name, stale worker version,
-- nonzero cash deactivation rejection, cross-tenant actor and target denial.
-- Zero-opening bank/wallet create is supported; nonzero opening must fail
-- without inserting account, ledger, audit, change log or receipt.
-- Account rename/archive/deactivate and repair initialization need explicit
-- versioned payloads and financial handlers before enabling client dispatch.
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
