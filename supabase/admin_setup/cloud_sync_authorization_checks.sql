-- Run after installing the draft in a disposable transaction/test environment.
-- Replace fixture values with a real test device's auth UID and installation ID.
-- Never use live customer records. Roll back all fixture changes.
BEGIN;
DO $$
BEGIN
    IF has_function_privilege('anon','public.sync_access(uuid)','EXECUTE')
       OR has_function_privilege('authenticated','private.sync_next_cursor(uuid)','EXECUTE')
       OR has_function_privilege('authenticated','private.sync_device_context(uuid)','EXECUTE')
       OR has_table_privilege('authenticated','public.change_log','SELECT')
       OR has_table_privilege('authenticated','public.processed_operations','INSERT') THEN
        RAISE EXCEPTION 'Unexpected sync privileges';
    END IF;
    IF NOT has_function_privilege('authenticated','public.sync_access(uuid)','EXECUTE') THEN
        RAISE EXCEPTION 'Missing preflight permission';
    END IF;
END;
$$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{}',true);
DO $$
BEGIN
    BEGIN
        PERFORM public.sync_access('00000000-0000-0000-0000-000000000001');
        RAISE EXCEPTION 'Unauthenticated identity incorrectly allowed';
    EXCEPTION WHEN insufficient_privilege THEN
        IF SQLERRM <> 'SYNC_INVALID_IDENTITY' THEN RAISE; END IF;
    END;
END;
$$;
RESET ROLE;
ROLLBACK;
