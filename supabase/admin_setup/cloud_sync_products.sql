-- Phase 04.2E: catalogue sync, requires authorization and operation foundation.
BEGIN;
ALTER TABLE public.product_variants ALTER COLUMN sale_rate DROP NOT NULL;

-- Explicit allowlist; no client-provided SQL identifiers.
CREATE FUNCTION private.sync_catalogue_lookup(s uuid,op uuid,kind text,k uuid,n text)
RETURNS void LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE tbl text; existing jsonb; same_name uuid;
BEGIN
 tbl:=CASE kind WHEN 'unit' THEN 'product_units' WHEN 'brand' THEN 'product_brands'
   WHEN 'category' THEN 'product_categories' ELSE NULL END;
 IF tbl IS NULL THEN RAISE EXCEPTION 'SYNC_INVALID_LOOKUP'; END IF;
 n:=btrim(coalesce(n,''));
 IF k IS NULL AND n='' AND kind<>'unit' THEN RETURN; END IF;
 IF k IS NULL OR length(n) NOT BETWEEN 1 AND 120 THEN RAISE EXCEPTION 'SYNC_INVALID_LOOKUP'; END IF;
 EXECUTE format('SELECT to_jsonb(x) FROM public.%I x WHERE shop_id=$1 AND id=$2',tbl)
   INTO existing USING s,k;
 IF existing IS NOT NULL THEN
   IF lower(btrim(existing->>'name'))<>lower(n) THEN RAISE EXCEPTION 'SYNC_LOOKUP_ID_CONFLICT' USING ERRCODE='40001'; END IF;
   RETURN;
 END IF;
 EXECUTE format('SELECT id FROM public.%I WHERE shop_id=$1 AND lower(btrim(name))=lower($2)',tbl)
   INTO same_name USING s,n;
 IF same_name IS NOT NULL THEN RAISE EXCEPTION 'SYNC_LOOKUP_NAME_CONFLICT' USING ERRCODE='40001'; END IF;
 EXECUTE format('INSERT INTO public.%I AS x(id,shop_id,name) VALUES($1,$2,$3) RETURNING to_jsonb(x)',tbl)
   INTO existing USING k,s,n;
 PERFORM private.sync_publish_change(s,op,tbl,k,'upsert',existing);
END;
$$;
REVOKE ALL ON FUNCTION private.sync_catalogue_lookup(uuid,uuid,text,uuid,text) FROM PUBLIC,anon,authenticated;

CREATE FUNCTION private.sync_product(p_installation_id uuid,p_operation_id uuid,p_actor_id uuid,
 p_type text,p_entity_id uuid,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
 c jsonb; s uuid; d uuid; parent_id uuid; v_unit_id uuid; v_brand_id uuid; v_category_id uuid;
 n text; sz text; cl text; gr text; rate bigint; active boolean; v bigint;
 parent public.products%ROWTYPE; variant public.product_variants%ROWTYPE;
 before_data jsonb; result jsonb; now_at timestamptz:=clock_timestamp();
BEGIN
 c:=private.sync_begin_operation(p_installation_id,p_operation_id,p_type,p_entity_id,
   jsonb_build_object('actor_id',p_actor_id,'data',p_payload));
 IF (c->>'replayed')::boolean THEN RETURN c->'response'; END IF;
 s:=(c->>'shop_id')::uuid; d:=(c->>'device_id')::uuid;
 IF NOT EXISTS(SELECT 1 FROM public.workers WHERE shop_id=s AND id=p_actor_id AND status='active') THEN
   RAISE EXCEPTION 'SYNC_WORKER_REQUIRED' USING ERRCODE='42501';
 END IF;
 IF p_type NOT IN ('create_product','edit_product') OR jsonb_typeof(p_payload) IS DISTINCT FROM 'object'
    OR p_payload->>'id' IS DISTINCT FROM p_entity_id::text
    OR jsonb_typeof(p_payload->'is_active') IS DISTINCT FROM 'boolean'
    OR NOT (p_payload ? 'sale_rate') THEN RAISE EXCEPTION 'SYNC_INVALID_PRODUCT'; END IF;
 parent_id:=(p_payload->>'product_id')::uuid; v_unit_id:=(p_payload->>'unit_id')::uuid;
 v_brand_id:=(p_payload->>'brand_id')::uuid; v_category_id:=(p_payload->>'category_id')::uuid;
 n:=btrim(p_payload->>'name'); sz:=btrim(coalesce(p_payload->>'size',''));
 cl:=btrim(coalesce(p_payload->>'color','')); gr:=btrim(coalesce(p_payload->>'grade',''));
 rate:=(p_payload->>'sale_rate')::bigint; active:=(p_payload->>'is_active')::boolean;
 v:=(p_payload->>'version')::bigint;
 IF parent_id IS NULL OR n IS NULL OR length(n) NOT BETWEEN 1 AND 120
   OR greatest(length(sz),length(cl),length(gr))>120
   OR (rate IS NOT NULL AND (rate<=0 OR rate>99999999999)) THEN RAISE EXCEPTION 'SYNC_INVALID_PRODUCT'; END IF;
 IF p_type='edit_product' THEN
   SELECT * INTO variant FROM public.product_variants WHERE shop_id=s AND id=p_entity_id FOR UPDATE;
   IF NOT FOUND THEN RAISE EXCEPTION 'SYNC_PRODUCT_NOT_FOUND'; END IF;
   IF v IS DISTINCT FROM variant.version+1 THEN RAISE EXCEPTION 'SYNC_VERSION_CONFLICT' USING ERRCODE='40001'; END IF;
   before_data:=to_jsonb(variant);
 ELSIF v IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'SYNC_INVALID_VERSION'; END IF;
 PERFORM private.sync_catalogue_lookup(s,p_operation_id,'unit',v_unit_id,p_payload->>'unit');
 PERFORM private.sync_catalogue_lookup(s,p_operation_id,'brand',v_brand_id,p_payload->>'brand');
 PERFORM private.sync_catalogue_lookup(s,p_operation_id,'category',v_category_id,p_payload->>'category');
 SELECT * INTO parent FROM public.products WHERE shop_id=s AND id=parent_id;
 IF FOUND THEN
   IF lower(btrim(parent.name))<>lower(n) OR parent.brand_id IS DISTINCT FROM v_brand_id
      OR parent.category_id IS DISTINCT FROM v_category_id THEN RAISE EXCEPTION 'SYNC_PRODUCT_PARENT_CONFLICT' USING ERRCODE='40001'; END IF;
 ELSE
   IF EXISTS(SELECT 1 FROM public.products WHERE shop_id=s AND lower(btrim(name))=lower(n)
      AND brand_id IS NOT DISTINCT FROM v_brand_id AND category_id IS NOT DISTINCT FROM v_category_id) THEN
      RAISE EXCEPTION 'SYNC_PRODUCT_PARENT_CONFLICT' USING ERRCODE='40001';
   END IF;
   INSERT INTO public.products(id,shop_id,name,brand_id,category_id)
    VALUES(parent_id,s,n,v_brand_id,v_category_id) RETURNING * INTO parent;
   PERFORM private.sync_publish_change(s,p_operation_id,'products',parent.id,'upsert',to_jsonb(parent));
 END IF;
 IF p_type='create_product' THEN
   INSERT INTO public.product_variants(id,shop_id,product_id,unit_id,size,color,grade,sale_rate,is_active)
     VALUES(p_entity_id,s,parent_id,v_unit_id,sz,cl,gr,rate,active) RETURNING * INTO variant;
 ELSE
   UPDATE public.product_variants SET product_id=parent_id,unit_id=v_unit_id,
    size=sz,color=cl,grade=gr,sale_rate=rate,is_active=active,version=v,updated_at=now_at
    WHERE id=p_entity_id AND shop_id=s RETURNING * INTO variant;
 END IF;
 PERFORM private.sync_publish_change(s,p_operation_id,'product_variants',variant.id,'upsert',to_jsonb(variant));
 INSERT INTO public.audit_history(shop_id,worker_id,device_id,entity_type,entity_id,action,before_data,after_data)
 VALUES(s,p_actor_id,d,p_type,p_entity_id,p_type,before_data,to_jsonb(variant));
 result:=jsonb_build_object('operation_id',p_operation_id,'entity_id',p_entity_id,'status','synced');
 PERFORM private.sync_finish_operation(s,d,p_operation_id,c->>'request_hash',result);
 RETURN result;
END;
$$;
REVOKE ALL ON FUNCTION private.sync_product(uuid,uuid,uuid,text,uuid,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION private.sync_product(uuid,uuid,uuid,text,uuid,jsonb) TO authenticated;
CREATE FUNCTION public.sync_product(p_installation_id uuid,p_operation_id uuid,p_actor_id uuid,
 p_type text,p_entity_id uuid,p_payload jsonb)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$
 SELECT private.sync_product(p_installation_id,p_operation_id,p_actor_id,p_type,p_entity_id,p_payload);
$$;
REVOKE ALL ON FUNCTION public.sync_product(uuid,uuid,uuid,text,uuid,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.sync_product(uuid,uuid,uuid,text,uuid,jsonb) TO authenticated;
COMMIT;
