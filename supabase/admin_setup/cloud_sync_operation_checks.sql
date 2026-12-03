-- Run after both authorization and operation foundation are installed.
BEGIN;
DO $$
BEGIN
 IF has_function_privilege('authenticated','private.sync_begin_operation(uuid,uuid,text,uuid,jsonb)','EXECUTE')
 OR has_function_privilege('authenticated','private.sync_publish_change(uuid,uuid,text,uuid,text,jsonb)','EXECUTE')
 OR has_function_privilege('authenticated','private.sync_finish_operation(uuid,uuid,uuid,text,jsonb)','EXECUTE')
 OR has_function_privilege('anon','private.sync_begin_operation(uuid,uuid,text,uuid,jsonb)','EXECUTE')
 THEN RAISE EXCEPTION 'Unsafe operation privileges'; END IF;
END;
$$;
ROLLBACK;
