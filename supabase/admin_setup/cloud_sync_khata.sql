-- Phase 04.2G: opening balances and standalone advances.
-- Recovery/offset allocation handlers are deliberately separate.
BEGIN;
CREATE FUNCTION private.sync_khata_opening_advance(
 p_installation_id uuid,p_operation_id uuid,p_actor_id uuid,p_type text,p_entity_id uuid,p_payload jsonb
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
 c jsonb; s uuid; d uuid; painter boolean; person uuid; tbl text; person_key text;
 typ text; code text; sys_type text; opening boolean; debit_person boolean;
 amount bigint; cash_id uuid; sys_id uuid; other_id uuid; debit_account uuid; credit_account uuid;
 posting jsonb; e jsonb; dr_id uuid; cr_id uuid; tx_id uuid; tx_date date;
 expected_person uuid; expected_customer uuid; expected_painter uuid;
 a public.accounts%ROWTYPE; tx public.financial_transactions%ROWTYPE; le public.ledger_entries%ROWTYPE;
 row_data jsonb; result jsonb; exists_id uuid; balance numeric;
BEGIN
 c:=private.sync_begin_operation(p_installation_id,p_operation_id,p_type,p_entity_id,
 jsonb_build_object('actor_id',p_actor_id,'data',p_payload));
 IF (c->>'replayed')::boolean THEN RETURN c->'response'; END IF;
 s:=(c->>'shop_id')::uuid; d:=(c->>'device_id')::uuid;
 IF NOT EXISTS(SELECT 1 FROM public.workers WHERE shop_id=s AND id=p_actor_id AND status='active') THEN
 RAISE EXCEPTION 'SYNC_WORKER_REQUIRED' USING ERRCODE='42501'; END IF;
 IF jsonb_typeof(p_payload) IS DISTINCT FROM 'object' OR
 (p_payload ? 'painter_id')=(p_payload ? 'customer_id') THEN RAISE EXCEPTION 'SYNC_INVALID_PERSON'; END IF;
 painter:=p_payload ? 'painter_id';
 tbl:=CASE WHEN painter THEN 'painter_payments' ELSE 'customer_payments' END;
 person_key:=CASE WHEN painter THEN 'painter_id' ELSE 'customer_id' END;
 person:=(p_payload->>person_key)::uuid;
 IF person IS NULL THEN RAISE EXCEPTION 'SYNC_INVALID_PERSON'; END IF;
 IF painter THEN
 IF NOT EXISTS(SELECT 1 FROM public.painters WHERE shop_id=s AND id=person AND is_active AND merged_into_id IS NULL) THEN
 RAISE EXCEPTION 'SYNC_PERSON_NOT_FOUND'; END IF;
 ELSE
 IF NOT EXISTS(SELECT 1 FROM public.customers WHERE shop_id=s AND id=person AND is_active AND merged_into_id IS NULL) THEN
 RAISE EXCEPTION 'SYNC_PERSON_NOT_FOUND'; END IF;
 END IF;
 opening:=p_type IN ('opening_due','opening_payable','opening_advance');
 typ:=CASE WHEN opening THEN p_type ELSE p_payload->>'payment_type' END;
 IF NOT coalesce(((opening AND (typ='opening_advance' OR (painter AND typ='opening_payable') OR (NOT painter AND typ='opening_due')))
 OR (p_type=tbl AND typ='advance')),false) THEN RAISE EXCEPTION 'SYNC_UNSUPPORTED_KHATA_OPERATION'; END IF;
 amount:=(p_payload->>'amount')::bigint;
 IF amount IS NULL OR amount<=0 OR amount>99999999999 THEN RAISE EXCEPTION 'SYNC_INVALID_AMOUNT'; END IF;
 IF p_payload ? 'allocations' AND p_payload->'allocations' IS DISTINCT FROM '[]'::jsonb THEN
 RAISE EXCEPTION 'SYNC_INVALID_ALLOCATIONS'; END IF;
 code:=CASE WHEN painter THEN CASE WHEN typ='opening_payable' THEN 'painter_payable' ELSE 'painter_advance' END
 ELSE CASE WHEN typ='opening_due' THEN 'customer_receivable' ELSE 'customer_advance' END END;
 sys_type:=CASE WHEN code IN ('painter_advance','customer_receivable') THEN 'asset' ELSE 'liability' END;
 debit_person:=sys_type='asset';
 IF opening THEN
 EXECUTE format('SELECT id FROM public.%I WHERE shop_id=$1 AND %I=$2 AND payment_type LIKE ''opening_%%'' LIMIT 1',tbl,person_key)
 INTO exists_id USING s,person;
 IF exists_id IS NOT NULL THEN RAISE EXCEPTION 'SYNC_DUPLICATE_OPENING' USING ERRCODE='23505'; END IF;
 IF p_payload->>'account_id' IS NOT NULL THEN RAISE EXCEPTION 'SYNC_INVALID_OPENING'; END IF;
 ELSE
 cash_id:=(p_payload->>'account_id')::uuid;
 IF NOT EXISTS(SELECT 1 FROM public.accounts WHERE shop_id=s AND id=cash_id AND is_active AND account_category IN ('cash','bank','wallet')) THEN
 RAISE EXCEPTION 'SYNC_ACCOUNT_NOT_FOUND'; END IF;
 IF painter THEN
 SELECT coalesce(sum(debit_amount::numeric-credit_amount),0) INTO balance FROM public.ledger_entries WHERE shop_id=s AND account_id=cash_id;
 IF balance<amount THEN RAISE EXCEPTION 'SYNC_INSUFFICIENT_FUNDS' USING ERRCODE='40001'; END IF;
 END IF;
 END IF;
 posting:=p_payload->'ledger';
 IF jsonb_typeof(posting) IS DISTINCT FROM 'object' OR posting->>'reversal_of_id' IS NOT NULL
 OR posting->>'transaction_type' IS DISTINCT FROM (CASE WHEN opening THEN typ WHEN painter THEN 'painter_advance' ELSE 'customer_advance' END)
 OR jsonb_typeof(posting->'entries') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'SYNC_INVALID_LEDGER'; END IF;
 IF jsonb_array_length(posting->'entries')<>2 THEN RAISE EXCEPTION 'SYNC_INVALID_LEDGER'; END IF;
 tx_id:=(posting->>'id')::uuid; tx_date:=(posting->>'business_date')::date;
 IF tx_id IS NULL OR tx_date IS NULL OR tx_date>(clock_timestamp() AT TIME ZONE 'Asia/Karachi')::date THEN RAISE EXCEPTION 'SYNC_INVALID_DATE'; END IF;
 FOR e IN SELECT value FROM jsonb_array_elements(posting->'entries') LOOP
 IF (e->>'debit_amount')::bigint=amount AND (e->>'credit_amount')::bigint=0 AND dr_id IS NULL THEN
 dr_id:=(e->>'id')::uuid; debit_account:=(e->>'account_id')::uuid;
 expected_person:=CASE WHEN debit_person THEN person ELSE NULL END;
 ELSIF (e->>'credit_amount')::bigint=amount AND (e->>'debit_amount')::bigint=0 AND cr_id IS NULL THEN
 cr_id:=(e->>'id')::uuid; credit_account:=(e->>'account_id')::uuid;
 expected_person:=CASE WHEN NOT debit_person THEN person ELSE NULL END;
 ELSE RAISE EXCEPTION 'SYNC_INVALID_LEDGER'; END IF;
 expected_customer:=CASE WHEN NOT painter THEN expected_person ELSE NULL END;
 expected_painter:=CASE WHEN painter THEN expected_person ELSE NULL END;
 IF (e->>'customer_id')::uuid IS DISTINCT FROM expected_customer OR (e->>'painter_id')::uuid IS DISTINCT FROM expected_painter THEN
 RAISE EXCEPTION 'SYNC_INVALID_LEDGER_PERSON'; END IF;
 END LOOP;
 IF dr_id IS NULL OR cr_id IS NULL OR dr_id=cr_id OR debit_account IS NULL OR credit_account IS NULL OR debit_account=credit_account THEN
 RAISE EXCEPTION 'SYNC_INVALID_LEDGER'; END IF;
 sys_id:=CASE WHEN debit_person THEN debit_account ELSE credit_account END;
 other_id:=CASE WHEN debit_person THEN credit_account ELSE debit_account END;
 IF NOT opening AND other_id IS DISTINCT FROM cash_id THEN RAISE EXCEPTION 'SYNC_INVALID_CASH_ACCOUNT'; END IF;
 SELECT * INTO a FROM public.accounts WHERE shop_id=s AND system_code=code;
 IF NOT FOUND THEN
 INSERT INTO public.accounts(id,shop_id,name,account_type,account_category,system_code)
 VALUES(sys_id,s,code,sys_type,'system',code) RETURNING * INTO a;
 PERFORM private.sync_publish_change(s,p_operation_id,'accounts',a.id,'upsert',to_jsonb(a));
 ELSIF a.id<>sys_id OR a.account_type<>sys_type THEN RAISE EXCEPTION 'SYNC_SYSTEM_ACCOUNT_CONFLICT' USING ERRCODE='40001'; END IF;
 IF opening THEN
 SELECT * INTO a FROM public.accounts WHERE shop_id=s AND system_code='opening_equity';
 IF NOT FOUND THEN
 INSERT INTO public.accounts(id,shop_id,name,account_type,account_category,system_code)
 VALUES(other_id,s,'opening_equity','equity','system','opening_equity') RETURNING * INTO a;
 PERFORM private.sync_publish_change(s,p_operation_id,'accounts',a.id,'upsert',to_jsonb(a));
 ELSIF a.id<>other_id OR a.account_type<>'equity' THEN RAISE EXCEPTION 'SYNC_SYSTEM_ACCOUNT_CONFLICT' USING ERRCODE='40001'; END IF;
 END IF;
 EXECUTE format('INSERT INTO public.%I AS x(id,shop_id,worker_id,device_id,business_date,%I,account_id,payment_type,amount,notes) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10) RETURNING to_jsonb(x)',tbl,person_key)
 INTO row_data USING p_entity_id,s,p_actor_id,d,tx_date,person,cash_id,typ,amount,p_payload->>'notes';
 PERFORM private.sync_publish_change(s,p_operation_id,tbl,p_entity_id,'upsert',row_data);
 INSERT INTO public.financial_transactions(id,shop_id,worker_id,device_id,business_date,transaction_type,source_type,source_id,operation_id,description)
 VALUES(tx_id,s,p_actor_id,d,tx_date,posting->>'transaction_type',posting->>'transaction_type',p_entity_id,p_operation_id,CASE WHEN opening THEN 'Purana hisaab' ELSE 'Advance' END) RETURNING * INTO tx;
 PERFORM private.sync_publish_change(s,p_operation_id,'financial_transactions',tx.id,'upsert',to_jsonb(tx));
 FOR le IN INSERT INTO public.ledger_entries(id,shop_id,transaction_id,account_id,customer_id,painter_id,debit_amount,credit_amount)
 VALUES(dr_id,s,tx.id,debit_account,CASE WHEN NOT painter AND debit_person THEN person END,CASE WHEN painter AND debit_person THEN person END,amount,0),
 (cr_id,s,tx.id,credit_account,CASE WHEN NOT painter AND NOT debit_person THEN person END,CASE WHEN painter AND NOT debit_person THEN person END,0,amount)
 RETURNING * LOOP
 PERFORM private.sync_publish_change(s,p_operation_id,'ledger_entries',le.id,'upsert',to_jsonb(le));
 END LOOP;
 INSERT INTO public.audit_history(shop_id,worker_id,device_id,entity_type,entity_id,action,after_data)
 VALUES(s,p_actor_id,d,tbl,p_entity_id,p_type,row_data);
 result:=jsonb_build_object('operation_id',p_operation_id,'entity_id',p_entity_id,'status','synced');
 PERFORM private.sync_finish_operation(s,d,p_operation_id,c->>'request_hash',result);
 RETURN result;
END;
$$;
REVOKE ALL ON FUNCTION private.sync_khata_opening_advance(uuid,uuid,uuid,text,uuid,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION private.sync_khata_opening_advance(uuid,uuid,uuid,text,uuid,jsonb) TO authenticated;
CREATE FUNCTION public.sync_khata_opening_advance(p_installation_id uuid,p_operation_id uuid,p_actor_id uuid,p_type text,p_entity_id uuid,p_payload jsonb)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$
 SELECT private.sync_khata_opening_advance(p_installation_id,p_operation_id,p_actor_id,p_type,p_entity_id,p_payload);
$$;
REVOKE ALL ON FUNCTION public.sync_khata_opening_advance(uuid,uuid,uuid,text,uuid,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.sync_khata_opening_advance(uuid,uuid,uuid,text,uuid,jsonb) TO authenticated;
COMMIT;
