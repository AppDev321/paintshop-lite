-- Phase 04.2a: atomic operation receipt and change publication primitives.
-- Requires cloud_sync_authorization.sql. No public mutation endpoint yet.
BEGIN;
CREATE FUNCTION private.sync_begin_operation(
    p_installation_id uuid, p_operation_id uuid, p_type text,
    p_entity_id uuid, p_payload jsonb
) RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE
    v_device public.shop_devices%ROWTYPE;
    v_existing public.processed_operations%ROWTYPE;
    v_hash text;
BEGIN
    v_device := private.sync_device_context(p_installation_id);
    IF p_operation_id IS NULL OR p_entity_id IS NULL OR p_type IS NULL
       OR length(p_type)>80 OR btrim(p_type)=''
       OR p_payload IS NULL OR jsonb_typeof(p_payload)<>'object'
       OR octet_length(p_payload::text)>262144 THEN
        RAISE EXCEPTION 'SYNC_INVALID_OPERATION' USING ERRCODE='22023';
    END IF;
    -- Serialize mutations per shop before checking receipt; all handlers must
    -- acquire this lock before touching business rows or allocating cursors.
    PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_device.shop_id::text, 0));
    v_hash := encode(sha256(convert_to(jsonb_build_object(
      'device_id',v_device.id,'type',p_type,'entity_id',p_entity_id,'payload',p_payload
    )::text,'UTF8')),'hex');
    SELECT * INTO v_existing FROM public.processed_operations
      WHERE shop_id=v_device.shop_id AND operation_id=p_operation_id;
    IF FOUND THEN
        IF v_existing.device_id<>v_device.id OR v_existing.request_hash<>v_hash THEN
            RAISE EXCEPTION 'SYNC_OPERATION_ID_REUSED' USING ERRCODE='23505';
        END IF;
        RETURN jsonb_build_object('replayed',true,'response',v_existing.response);
    END IF;
    -- Until historical pending-write policy is implemented, do not accept
    -- new operations after expiry. Keep them queued locally, never discard.
    PERFORM private.sync_require_current_subscription(v_device.shop_id);
    RETURN jsonb_build_object('replayed',false,'shop_id',v_device.shop_id,
        'device_id',v_device.id,'request_hash',v_hash);
END;
$$;
REVOKE ALL ON FUNCTION private.sync_begin_operation(uuid,uuid,text,uuid,jsonb) FROM PUBLIC,anon,authenticated;

CREATE FUNCTION private.sync_publish_change(
    p_shop_id uuid,p_operation_id uuid,p_entity_type text,p_entity_id uuid,
    p_action text,p_record jsonb
) RETURNS bigint LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE v_cursor bigint;
BEGIN
    IF p_action IS NULL OR p_action NOT IN ('upsert','delete')
       OR p_entity_id IS NULL OR p_operation_id IS NULL
       OR p_entity_type IS NULL OR btrim(p_entity_type)=''
       OR (p_action='upsert' AND (p_record IS NULL OR jsonb_typeof(p_record)<>'object'
          OR p_record->>'shop_id' IS DISTINCT FROM p_shop_id::text
          OR p_record->>'id' IS DISTINCT FROM p_entity_id::text))
       OR (p_action='delete' AND p_record IS NOT NULL) THEN
        RAISE EXCEPTION 'SYNC_INVALID_CHANGE' USING ERRCODE='22023';
    END IF;
    v_cursor := private.sync_next_cursor(p_shop_id);
    INSERT INTO public.change_log(shop_id,cursor,entity_type,entity_id,action,record_data,operation_id)
      VALUES(p_shop_id,v_cursor,p_entity_type,p_entity_id,p_action,p_record,p_operation_id);
    RETURN v_cursor;
END;
$$;
REVOKE ALL ON FUNCTION private.sync_publish_change(uuid,uuid,text,uuid,text,jsonb) FROM PUBLIC,anon,authenticated;

-- Must be called only after validated business mutations and change log writes
-- in the same transaction. Failed operations must not receive success receipts.
CREATE FUNCTION private.sync_finish_operation(
    p_shop_id uuid,p_device_id uuid,p_operation_id uuid,p_hash text,p_response jsonb
) RETURNS void LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
BEGIN
    IF p_hash IS NULL OR length(p_hash)<>64 OR p_response IS NULL
       OR jsonb_typeof(p_response)<>'object' THEN
        RAISE EXCEPTION 'SYNC_INVALID_RECEIPT' USING ERRCODE='22023';
    END IF;
    INSERT INTO public.processed_operations(shop_id,device_id,operation_id,request_hash,response)
      VALUES(p_shop_id,p_device_id,p_operation_id,p_hash,p_response);
END;
$$;
REVOKE ALL ON FUNCTION private.sync_finish_operation(uuid,uuid,uuid,text,jsonb) FROM PUBLIC,anon,authenticated;
COMMIT;
