-- Phase 04.2c: validated worker and account metadata operations.
-- Requires authorization, operation foundation and bootstrap drafts.
BEGIN;
CREATE FUNCTION private.sync_worker_account(
 p_installation_id uuid,p_operation_id uuid,p_actor_id uuid,p_type text,p_entity_id uuid,p_payload jsonb
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
 c jsonb; s uuid; d uuid; w public.workers%ROWTYPE; a public.accounts%ROWTYPE;
 old_data jsonb; new_data jsonb; n text; ph text; st text; cat text;
 cash_id uuid; v bigint; result jsonb; now_at timestamptz:=clock_timestamp();
BEGIN
 -- Actor is recorded for accountability, not independently authenticated.
 -- Shopkeeper worker selection has no PIN by approved design.
 c:=private.sync_begin_operation(p_installation_id,p_operation_id,p_type,p_entity_id,
      jsonb_build_object('actor_id',p_actor_id,'data',p_payload));
 IF (c->>'replayed')::boolean THEN RETURN c->'response'; END IF;
 s:=(c->>'shop_id')::uuid; d:=(c->>'device_id')::uuid;
 IF NOT EXISTS(SELECT 1 FROM public.workers WHERE shop_id=s AND id=p_actor_id AND role='owner' AND status='active') THEN
   RAISE EXCEPTION 'SYNC_OWNER_REQUIRED' USING ERRCODE='42501';
 END IF;
 IF p_payload IS NULL OR jsonb_typeof(p_payload)<>'object' THEN RAISE EXCEPTION 'SYNC_INVALID_PAYLOAD'; END IF;
 IF p_type IN ('create_worker','edit_worker') THEN
   n:=btrim(p_payload->>'name'); ph:=nullif(btrim(p_payload->>'phone'),'');
   IF n IS NULL OR length(n) NOT BETWEEN 1 AND 120 OR (ph IS NOT NULL AND ph !~ '^(03[0-9]{9}|[+]923[0-9]{9})$') THEN
     RAISE EXCEPTION 'SYNC_INVALID_WORKER';
   END IF;
   IF EXISTS(SELECT 1 FROM public.workers WHERE shop_id=s AND id<>p_entity_id AND lower(btrim(name))=lower(n)) THEN
     RAISE EXCEPTION 'SYNC_DUPLICATE_WORKER' USING ERRCODE='23505';
   END IF;
 END IF;
 IF p_type='create_worker' THEN
   IF p_payload->>'id' IS DISTINCT FROM p_entity_id::text OR p_payload->>'role' IS DISTINCT FROM 'worker'
     OR p_payload->>'status' IS DISTINCT FROM 'active'
     OR p_payload->'cash_account'->>'worker_id' IS DISTINCT FROM p_entity_id::text THEN RAISE EXCEPTION 'SYNC_INVALID_WORKER'; END IF;
   cash_id:=(p_payload->'cash_account'->>'id')::uuid;
   IF cash_id IS NULL THEN RAISE EXCEPTION 'SYNC_INVALID_ACCOUNT'; END IF;
   INSERT INTO public.workers(id,shop_id,name,phone,role) VALUES(p_entity_id,s,n,ph,'worker') RETURNING * INTO w;
   INSERT INTO public.accounts(id,shop_id,name,account_type,account_category,worker_id)
     VALUES(cash_id,s,n||' Cash','asset','cash',w.id) RETURNING * INTO a;
   PERFORM private.sync_publish_change(s,p_operation_id,'workers',w.id,'upsert',to_jsonb(w));
   PERFORM private.sync_publish_change(s,p_operation_id,'accounts',a.id,'upsert',to_jsonb(a));
   new_data:=to_jsonb(w);
 ELSIF p_type IN ('edit_worker','worker_status') THEN
   SELECT * INTO w FROM public.workers WHERE shop_id=s AND id=p_entity_id AND role='worker' FOR UPDATE;
   IF NOT FOUND THEN RAISE EXCEPTION 'SYNC_WORKER_NOT_FOUND'; END IF;
   v:=(p_payload->>'version')::bigint;
   IF v IS DISTINCT FROM w.version+1 THEN RAISE EXCEPTION 'SYNC_VERSION_CONFLICT' USING ERRCODE='40001'; END IF;
   old_data:=to_jsonb(w);
   IF p_type='edit_worker' THEN
     UPDATE public.workers SET name=n,phone=ph,version=v,updated_at=now_at WHERE id=w.id RETURNING * INTO w;
     FOR a IN UPDATE public.accounts SET name=n||' Cash',version=version+1,updated_at=now_at
       WHERE shop_id=s AND worker_id=w.id AND account_category='cash' AND name<>n||' Cash' RETURNING * LOOP
       PERFORM private.sync_publish_change(s,p_operation_id,'accounts',a.id,'upsert',to_jsonb(a));
     END LOOP;
   ELSE
     st:=p_payload->>'status';
     IF st IS NULL OR st NOT IN ('active','inactive') OR st=w.status THEN RAISE EXCEPTION 'SYNC_INVALID_STATUS'; END IF;
     IF NOT EXISTS(SELECT 1 FROM public.accounts WHERE shop_id=s AND worker_id=w.id AND account_category='cash') THEN
       RAISE EXCEPTION 'SYNC_ACCOUNT_REPAIR_REQUIRED';
     END IF;
     IF st='inactive' AND EXISTS(SELECT 1 FROM public.accounts x JOIN public.ledger_entries l ON l.shop_id=x.shop_id AND l.account_id=x.id
       WHERE x.shop_id=s AND x.worker_id=w.id AND x.account_category='cash' GROUP BY x.id HAVING sum(l.debit_amount::numeric-l.credit_amount)<>0) THEN
       RAISE EXCEPTION 'SYNC_NONZERO_BALANCE';
     END IF;
     UPDATE public.workers SET status=st,deactivated_at=CASE WHEN st='inactive' THEN now_at ELSE NULL END,
       version=v,updated_at=now_at WHERE id=w.id RETURNING * INTO w;
     FOR a IN UPDATE public.accounts SET is_active=(st='active'),version=version+1,updated_at=now_at
       WHERE shop_id=s AND worker_id=w.id AND account_category='cash' RETURNING * LOOP
       PERFORM private.sync_publish_change(s,p_operation_id,'accounts',a.id,'upsert',to_jsonb(a));
     END LOOP;
   END IF;
   PERFORM private.sync_publish_change(s,p_operation_id,'workers',w.id,'upsert',to_jsonb(w));
   new_data:=to_jsonb(w);
 ELSIF p_type='create_account' THEN
   n:=btrim(p_payload->>'name'); cat:=p_payload->>'category';
   IF p_payload->>'id' IS DISTINCT FROM p_entity_id::text OR n IS NULL OR length(n) NOT BETWEEN 1 AND 120
     OR lower(n) IN ('shop drawer','cash in hand','malik ki personal raqam')
     OR cat IS NULL OR cat NOT IN ('bank','wallet') THEN RAISE EXCEPTION 'SYNC_INVALID_ACCOUNT'; END IF;
   -- Opening ledger postings require a dedicated validated financial handler.
   IF (p_payload->>'opening')::bigint IS DISTINCT FROM 0 OR p_payload ? 'ledger' THEN
     RAISE EXCEPTION 'SYNC_OPENING_HANDLER_REQUIRED';
   END IF;
   IF EXISTS(SELECT 1 FROM public.accounts WHERE shop_id=s AND lower(btrim(name))=lower(n)) THEN
     RAISE EXCEPTION 'SYNC_DUPLICATE_ACCOUNT' USING ERRCODE='23505';
   END IF;
   INSERT INTO public.accounts(id,shop_id,name,account_type,account_category)
     VALUES(p_entity_id,s,n,'asset',cat) RETURNING * INTO a;
   PERFORM private.sync_publish_change(s,p_operation_id,'accounts',a.id,'upsert',to_jsonb(a));
   new_data:=to_jsonb(a);
 ELSE
   RAISE EXCEPTION 'SYNC_UNSUPPORTED_OPERATION' USING ERRCODE='22023';
 END IF;
 INSERT INTO public.audit_history(shop_id,worker_id,device_id,entity_type,entity_id,action,before_data,after_data)
 VALUES(s,p_actor_id,d,p_type,p_entity_id,p_type,old_data,new_data);
 result:=jsonb_build_object('operation_id',p_operation_id,'entity_id',p_entity_id,'status','synced');
 PERFORM private.sync_finish_operation(s,d,p_operation_id,c->>'request_hash',result);
 RETURN result;
END;
$$;
REVOKE ALL ON FUNCTION private.sync_worker_account(uuid,uuid,uuid,text,uuid,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION private.sync_worker_account(uuid,uuid,uuid,text,uuid,jsonb) TO authenticated;
CREATE FUNCTION public.sync_worker_account(p_installation_id uuid,p_operation_id uuid,p_actor_id uuid,p_type text,p_entity_id uuid,p_payload jsonb)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$
 SELECT private.sync_worker_account(p_installation_id,p_operation_id,p_actor_id,p_type,p_entity_id,p_payload);
$$;
REVOKE ALL ON FUNCTION public.sync_worker_account(uuid,uuid,uuid,text,uuid,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.sync_worker_account(uuid,uuid,uuid,text,uuid,jsonb) TO authenticated;
COMMIT;
