-- Phase 04.2F: customer and painter profile operations.
-- Requires authorization and operation foundation. Financial settlements are separate.
BEGIN;
CREATE FUNCTION private.sync_person(p_installation_id uuid,p_operation_id uuid,p_actor_id uuid,
 p_type text,p_entity_id uuid,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
 c jsonb; s uuid; d uuid; tbl text; n text; ph text; v bigint;
 previous jsonb; current_row jsonb; duplicate_id uuid; result jsonb;
BEGIN
 c:=private.sync_begin_operation(p_installation_id,p_operation_id,p_type,p_entity_id,
   jsonb_build_object('actor_id',p_actor_id,'data',p_payload));
 IF (c->>'replayed')::boolean THEN RETURN c->'response'; END IF;
 s:=(c->>'shop_id')::uuid; d:=(c->>'device_id')::uuid;
 IF NOT EXISTS(SELECT 1 FROM public.workers WHERE shop_id=s AND id=p_actor_id AND status='active') THEN
   RAISE EXCEPTION 'SYNC_WORKER_REQUIRED' USING ERRCODE='42501';
 END IF;
 tbl:=CASE p_type WHEN 'create_customers' THEN 'customers' WHEN 'edit_customers' THEN 'customers'
  WHEN 'create_painters' THEN 'painters' WHEN 'edit_painters' THEN 'painters' ELSE NULL END;
 IF tbl IS NULL OR jsonb_typeof(p_payload) IS DISTINCT FROM 'object' THEN
   RAISE EXCEPTION 'SYNC_INVALID_PERSON';
 END IF;
 n:=btrim(p_payload->>'name');
 ph:=nullif(regexp_replace(coalesce(p_payload->>'phone',''),'[[:space:]-]','','g'),'');
 IF left(ph,3)='+92' THEN ph:='0'||substr(ph,4); END IF;
 IF n IS NULL OR n='' OR length(n)>1000 OR (tbl='customers' AND ph IS NULL)
    OR (ph IS NOT NULL AND ph !~ '^03[0-9]{9}$') THEN
   RAISE EXCEPTION 'SYNC_INVALID_PERSON';
 END IF;
 v:=(p_payload->>'version')::bigint;
 IF p_type IN ('edit_customers','edit_painters') THEN
   EXECUTE format('SELECT to_jsonb(x) FROM public.%I x WHERE shop_id=$1 AND id=$2 AND is_active AND merged_into_id IS NULL FOR UPDATE',tbl)
      INTO previous USING s,p_entity_id;
   IF previous IS NULL THEN RAISE EXCEPTION 'SYNC_PERSON_NOT_FOUND'; END IF;
   IF v IS DISTINCT FROM (previous->>'version')::bigint+1 THEN
      RAISE EXCEPTION 'SYNC_VERSION_CONFLICT' USING ERRCODE='40001';
   END IF;
 ELSIF v IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'SYNC_INVALID_VERSION'; END IF;
 EXECUTE format('SELECT id FROM public.%I WHERE shop_id=$1 AND id<>$2 AND
   (($3 IS NOT NULL AND phone IN ($3,''+92''||substr($3,2))) OR
    ($3 IS NULL AND coalesce(phone,'''')='''' AND lower(btrim(name))=lower($4))) LIMIT 1',tbl)
   INTO duplicate_id USING s,p_entity_id,ph,n;
 IF duplicate_id IS NOT NULL THEN RAISE EXCEPTION 'SYNC_DUPLICATE_PERSON' USING ERRCODE='23505'; END IF;
 IF previous IS NULL THEN
   EXECUTE format('INSERT INTO public.%I AS x(id,shop_id,name,phone) VALUES($1,$2,$3,$4) RETURNING to_jsonb(x)',tbl)
      INTO current_row USING p_entity_id,s,n,ph;
 ELSE
   EXECUTE format('UPDATE public.%I AS x SET name=$1,phone=$2,version=$3,updated_at=clock_timestamp() WHERE shop_id=$4 AND id=$5 RETURNING to_jsonb(x)',tbl)
      INTO current_row USING n,ph,v,s,p_entity_id;
 END IF;
 PERFORM private.sync_publish_change(s,p_operation_id,tbl,p_entity_id,'upsert',current_row);
 INSERT INTO public.audit_history(shop_id,worker_id,device_id,entity_type,entity_id,action,before_data,after_data)
 VALUES(s,p_actor_id,d,tbl,p_entity_id,p_type,previous,current_row);
 result:=jsonb_build_object('operation_id',p_operation_id,'entity_id',p_entity_id,'status','synced');
 PERFORM private.sync_finish_operation(s,d,p_operation_id,c->>'request_hash',result);
 RETURN result;
END;
$$;
REVOKE ALL ON FUNCTION private.sync_person(uuid,uuid,uuid,text,uuid,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION private.sync_person(uuid,uuid,uuid,text,uuid,jsonb) TO authenticated;
CREATE FUNCTION public.sync_person(p_installation_id uuid,p_operation_id uuid,p_actor_id uuid,
 p_type text,p_entity_id uuid,p_payload jsonb)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$
 SELECT private.sync_person(p_installation_id,p_operation_id,p_actor_id,p_type,p_entity_id,p_payload);
$$;
REVOKE ALL ON FUNCTION public.sync_person(uuid,uuid,uuid,text,uuid,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.sync_person(uuid,uuid,uuid,text,uuid,jsonb) TO authenticated;
COMMIT;
