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
 opening bigint; posting jsonb; entry jsonb; debit_id uuid; credit_id uuid;
 equity_id uuid; tx_id uuid; tx_date date; eq public.accounts%ROWTYPE;
 tx public.financial_transactions%ROWTYPE; le public.ledger_entries%ROWTYPE;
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
   opening:=(p_payload->>'opening')::bigint;
   IF opening IS NULL OR opening<0 OR opening>99999999999 OR (opening=0 AND p_payload ? 'ledger') THEN
     RAISE EXCEPTION 'SYNC_INVALID_OPENING';
   END IF;
   IF EXISTS(SELECT 1 FROM public.accounts WHERE shop_id=s AND lower(btrim(name))=lower(n)) THEN
     RAISE EXCEPTION 'SYNC_DUPLICATE_ACCOUNT' USING ERRCODE='23505';
   END IF;
   INSERT INTO public.accounts(id,shop_id,name,account_type,account_category)
     VALUES(p_entity_id,s,n,'asset',cat) RETURNING * INTO a;
   PERFORM private.sync_publish_change(s,p_operation_id,'accounts',a.id,'upsert',to_jsonb(a));
   IF opening>0 THEN
     posting:=p_payload->'ledger';
     IF jsonb_typeof(posting) IS DISTINCT FROM 'object'
       OR posting->>'transaction_type' IS DISTINCT FROM 'account_opening'
       OR posting->>'reversal_of_id' IS NOT NULL
       OR jsonb_typeof(posting->'entries') IS DISTINCT FROM 'array' THEN
       RAISE EXCEPTION 'SYNC_INVALID_OPENING_LEDGER';
     END IF;
     IF jsonb_array_length(posting->'entries')<>2 THEN RAISE EXCEPTION 'SYNC_INVALID_OPENING_LEDGER'; END IF;
     tx_id:=(posting->>'id')::uuid; tx_date:=(posting->>'business_date')::date;
     IF tx_id IS NULL OR tx_date IS NULL OR tx_date>(now_at AT TIME ZONE 'Asia/Karachi')::date THEN
       RAISE EXCEPTION 'SYNC_INVALID_OPENING_DATE';
     END IF;
     FOR entry IN SELECT value FROM jsonb_array_elements(posting->'entries') LOOP
       IF entry->>'customer_id' IS NOT NULL OR entry->>'painter_id' IS NOT NULL THEN
         RAISE EXCEPTION 'SYNC_INVALID_OPENING_LEDGER';
       END IF;
       IF (entry->>'debit_amount')::bigint=opening AND (entry->>'credit_amount')::bigint=0
          AND entry->>'account_id'=a.id::text AND debit_id IS NULL THEN
         debit_id:=(entry->>'id')::uuid;
       ELSIF (entry->>'credit_amount')::bigint=opening AND (entry->>'debit_amount')::bigint=0
          AND credit_id IS NULL THEN
         credit_id:=(entry->>'id')::uuid; equity_id:=(entry->>'account_id')::uuid;
       ELSE RAISE EXCEPTION 'SYNC_INVALID_OPENING_LEDGER';
       END IF;
     END LOOP;
     IF debit_id IS NULL OR credit_id IS NULL OR equity_id IS NULL OR debit_id=credit_id OR equity_id=a.id THEN
       RAISE EXCEPTION 'SYNC_INVALID_OPENING_LEDGER';
     END IF;
     SELECT * INTO eq FROM public.accounts WHERE shop_id=s AND system_code='opening_equity';
     IF NOT FOUND THEN
       INSERT INTO public.accounts(id,shop_id,name,account_type,account_category,system_code)
       VALUES(equity_id,s,'opening_equity','equity','system','opening_equity') RETURNING * INTO eq;
       PERFORM private.sync_publish_change(s,p_operation_id,'accounts',eq.id,'upsert',to_jsonb(eq));
     ELSIF eq.id<>equity_id OR eq.account_type<>'equity' THEN
       -- A competing device may have created the system account first.
       -- Preserve the queued operation for explicit canonical-ID reconciliation.
       RAISE EXCEPTION 'SYNC_SYSTEM_ACCOUNT_CONFLICT' USING ERRCODE='40001';
     END IF;
     INSERT INTO public.financial_transactions(id,shop_id,worker_id,device_id,business_date,
       transaction_type,source_type,source_id,operation_id,description)
     VALUES(tx_id,s,p_actor_id,d,tx_date,'account_opening','account_opening',a.id,p_operation_id,'Shuru ki raqam')
     RETURNING * INTO tx;
     PERFORM private.sync_publish_change(s,p_operation_id,'financial_transactions',tx.id,'upsert',to_jsonb(tx));
     FOR le IN INSERT INTO public.ledger_entries(id,shop_id,transaction_id,account_id,debit_amount,credit_amount)
       VALUES(debit_id,s,tx.id,a.id,opening,0),(credit_id,s,tx.id,eq.id,0,opening) RETURNING * LOOP
       PERFORM private.sync_publish_change(s,p_operation_id,'ledger_entries',le.id,'upsert',to_jsonb(le));
     END LOOP;
   END IF;
   new_data:=to_jsonb(a);
 ELSIF p_type IN ('rename_account','deactivate_account','archive_account') THEN
   SELECT * INTO a FROM public.accounts WHERE shop_id=s AND id=p_entity_id
     AND account_category IN ('bank','wallet') FOR UPDATE;
   IF NOT FOUND THEN RAISE EXCEPTION 'SYNC_ACCOUNT_NOT_FOUND'; END IF;
   IF p_payload->>'id' IS DISTINCT FROM p_entity_id::text THEN RAISE EXCEPTION 'SYNC_INVALID_ACCOUNT'; END IF;
   v:=(p_payload->>'version')::bigint;
   IF v IS DISTINCT FROM a.version+1 THEN RAISE EXCEPTION 'SYNC_VERSION_CONFLICT' USING ERRCODE='40001'; END IF;
   old_data:=to_jsonb(a);
   IF p_type='rename_account' THEN
     n:=btrim(p_payload->>'name');
     IF NOT a.is_active OR n IS NULL OR length(n) NOT BETWEEN 1 AND 120
        OR lower(n) IN ('shop drawer','cash in hand','malik ki personal raqam') THEN
       RAISE EXCEPTION 'SYNC_INVALID_ACCOUNT';
     END IF;
     IF EXISTS(SELECT 1 FROM public.accounts WHERE shop_id=s AND id<>a.id AND lower(btrim(name))=lower(n)) THEN
       RAISE EXCEPTION 'SYNC_DUPLICATE_ACCOUNT' USING ERRCODE='23505';
     END IF;
     UPDATE public.accounts SET name=n,version=v,updated_at=now_at WHERE id=a.id RETURNING * INTO a;
   ELSE
     IF p_payload->'is_active' IS DISTINCT FROM 'false'::jsonb THEN RAISE EXCEPTION 'SYNC_INVALID_STATUS'; END IF;
     IF EXISTS(SELECT 1 FROM public.ledger_entries WHERE shop_id=s AND account_id=a.id
       GROUP BY account_id HAVING sum(debit_amount::numeric-credit_amount)<>0) THEN
       RAISE EXCEPTION 'SYNC_NONZERO_BALANCE';
     END IF;
     UPDATE public.accounts SET is_active=false,version=v,updated_at=now_at WHERE id=a.id RETURNING * INTO a;
   END IF;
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
