-- Phase 04.2H Part 1: fully-paid, no-commission confirmed bills.
-- Credit, recoveries, advance offsets, commissions, held/edit/cancel are rejected
-- until their dedicated handlers are installed.
BEGIN;
CREATE FUNCTION private.sync_confirm_bill(p_installation_id uuid,p_operation_id uuid,p_actor_id uuid,p_entity_id uuid,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
 c jsonb; s uuid; d uuid; bill jsonb; purchase jsonb; item jsonb; payment jsonb; posting jsonb; entry jsonb;
 billrow public.bills%ROWTYPE; purrow public.bill_purchases%ROWTYPE; tx public.financial_transactions%ROWTYPE;
 li public.bill_items%ROWTYPE; bp public.bill_payments%ROWTYPE; le public.ledger_entries%ROWTYPE;
 actor public.workers%ROWTYPE; customer uuid; total bigint; subtotal bigint; discount bigint; sum_pay bigint:=0;
 sum_items bigint:=0; sum_dr numeric; sum_cr numeric; seq text; result jsonb; now_at timestamptz:=clock_timestamp();
BEGIN
 c:=private.sync_begin_operation(p_installation_id,p_operation_id,'confirm_bill',p_entity_id,p_payload);
 IF (c->>'replayed')::boolean THEN RETURN c->'response'; END IF;
 s:=(c->>'shop_id')::uuid; d:=(c->>'device_id')::uuid;
 SELECT * INTO actor FROM public.workers WHERE shop_id=s AND id=p_actor_id AND status='active';
 IF NOT FOUND THEN RAISE EXCEPTION 'SYNC_WORKER_REQUIRED' USING ERRCODE='42501'; END IF;
 IF jsonb_typeof(p_payload) IS DISTINCT FROM 'object'
 OR jsonb_typeof(p_payload->'items') IS DISTINCT FROM 'array'
 OR jsonb_typeof(p_payload->'payments') IS DISTINCT FROM 'array'
 OR jsonb_typeof(p_payload->'ledger') IS DISTINCT FROM 'array'
 OR jsonb_array_length(p_payload->'items') NOT BETWEEN 1 AND 500
 OR jsonb_array_length(p_payload->'payments') NOT BETWEEN 1 AND 20
 OR jsonb_array_length(p_payload->'ledger') NOT BETWEEN 1 AND 30
 OR coalesce(jsonb_array_length(p_payload->'recoveries'),0)<>0
 OR coalesce(jsonb_array_length(p_payload->'commissions'),0)<>0
 OR coalesce((p_payload->>'advance_applied')::bigint,0)<>0
 OR coalesce((p_payload->>'old_recovery')::bigint,0)<>0
 THEN RAISE EXCEPTION 'SYNC_UNSUPPORTED_BILL_FEATURE'; END IF;
 IF EXISTS(SELECT 1 FROM public.bills WHERE shop_id=s AND id=p_entity_id) THEN RAISE EXCEPTION 'SYNC_BILL_ID_CONFLICT' USING ERRCODE='23505'; END IF;
 IF p_payload->>'business_date' IS NULL OR (p_payload->>'business_date')::date>(now_at AT TIME ZONE 'Asia/Karachi')::date THEN RAISE EXCEPTION 'SYNC_INVALID_DATE'; END IF;
 customer:=nullif(p_payload->>'customer_id','')::uuid;
 IF customer IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.customers WHERE shop_id=s AND id=customer AND is_active AND merged_into_id IS NULL) THEN RAISE EXCEPTION 'SYNC_CUSTOMER_NOT_FOUND'; END IF;
 IF customer IS NULL AND (coalesce((p_payload->>'paid')::bigint,0)<>(p_payload->>'total')::bigint) THEN RAISE EXCEPTION 'SYNC_CREDIT_REQUIRES_CUSTOMER'; END IF;
 subtotal:=(p_payload->>'subtotal')::bigint; discount:=(p_payload->>'discount')::bigint; total:=(p_payload->>'total')::bigint;
 IF subtotal<=0 OR discount<0 OR total<=0 OR subtotal-discount<>total OR total>99999999999 THEN RAISE EXCEPTION 'SYNC_INVALID_TOTAL'; END IF;
 IF p_payload->>'bill_number' !~ '^[A-Za-z0-9_-]{1,32}-[0-9]{6,}$' THEN RAISE EXCEPTION 'SYNC_INVALID_BILL_NUMBER'; END IF;
 IF EXISTS(SELECT 1 FROM public.bills WHERE shop_id=s AND bill_number=p_payload->>'bill_number') THEN RAISE EXCEPTION 'SYNC_DUPLICATE_BILL_NUMBER' USING ERRCODE='23505'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.shop_devices WHERE shop_id=s AND id=d AND status='active') THEN RAISE EXCEPTION 'SYNC_DEVICE_INACTIVE' USING ERRCODE='42501'; END IF;
 INSERT INTO public.bills(id,shop_id,worker_id,device_id,business_date,bill_number,customer_id,customer_name,customer_phone,status,confirmed_at)
 VALUES(p_entity_id,s,p_actor_id,d,(p_payload->>'business_date')::date,p_payload->>'bill_number',customer,p_payload->>'customer_name',nullif(p_payload->>'customer_phone',''),'confirmed',now_at)
 RETURNING * INTO billrow;
 PERFORM private.sync_publish_change(s,p_operation_id,'bills',billrow.id,'upsert',to_jsonb(billrow));
 INSERT INTO public.bill_purchases(id,shop_id,bill_id,worker_id,device_id,business_date,subtotal,discount_type,discount_value,discount_amount,total_amount)
 VALUES((p_payload->>'purchase_id')::uuid,s,p_entity_id,p_actor_id,d,billrow.business_date,subtotal,CASE WHEN discount=0 THEN 'none' ELSE 'fixed' END,discount,discount,total)
 RETURNING * INTO purrow;
 PERFORM private.sync_publish_change(s,p_operation_id,'bill_purchases',purrow.id,'upsert',to_jsonb(purrow));
 FOR item IN SELECT value FROM jsonb_array_elements(p_payload->'items') LOOP
 IF (item->>'quantity_milli')::bigint<=0 OR (item->>'sale_rate')::bigint<=0 OR (item->>'total_amount')::bigint<>round((item->>'quantity_milli')::numeric*(item->>'sale_rate')::bigint/1000)
 OR (item->>'total_amount')::bigint>99999999999 OR coalesce(item->>'product_name','')='' OR coalesce(item->>'unit_name','')='' THEN RAISE EXCEPTION 'SYNC_INVALID_BILL_ITEM'; END IF;
 IF nullif(item->>'product_variant_id','') IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.product_variants v JOIN public.products p ON p.shop_id=v.shop_id AND p.id=v.product_id WHERE v.shop_id=s AND v.id=(item->>'product_variant_id')::uuid AND v.is_active AND p.is_active) THEN RAISE EXCEPTION 'SYNC_PRODUCT_NOT_FOUND'; END IF;
 INSERT INTO public.bill_items(id,shop_id,purchase_id,product_variant_id,product_name,brand_name,size,color,grade,unit_name,quantity_milli,sale_rate,total_amount,sort_order)
 VALUES((item->>'id')::uuid,s,purrow.id,nullif(item->>'product_variant_id','')::uuid,item->>'product_name',item->>'brand_name',item->>'size',item->>'color',item->>'grade',item->>'unit_name',(item->>'quantity_milli')::bigint,(item->>'sale_rate')::bigint,(item->>'total_amount')::bigint,coalesce((item->>'sort_order')::integer,0))
 RETURNING * INTO li;
 sum_items:=sum_items+li.total_amount;
 PERFORM private.sync_publish_change(s,p_operation_id,'bill_items',li.id,'upsert',to_jsonb(li));
 END LOOP;
 IF sum_items<>subtotal THEN RAISE EXCEPTION 'SYNC_SUBTOTAL_MISMATCH'; END IF;
 FOR payment IN SELECT value FROM jsonb_array_elements(p_payload->'payments') LOOP
 IF (payment->>'amount')::bigint<=0 OR NOT EXISTS(SELECT 1 FROM public.accounts WHERE shop_id=s AND id=(payment->>'account_id')::uuid AND is_active AND account_category IN ('cash','bank','wallet')) THEN RAISE EXCEPTION 'SYNC_INVALID_PAYMENT'; END IF;
 INSERT INTO public.bill_payments(id,shop_id,worker_id,device_id,business_date,bill_id,account_id,amount,status,verified_at)
 VALUES((payment->>'id')::uuid,s,p_actor_id,d,billrow.business_date,p_entity_id,(payment->>'account_id')::uuid,(payment->>'amount')::bigint,'confirmed',now_at)
 RETURNING * INTO bp;
 sum_pay:=sum_pay+bp.amount;
 PERFORM private.sync_publish_change(s,p_operation_id,'bill_payments',bp.id,'upsert',to_jsonb(bp));
 END LOOP;
 IF sum_pay<>total OR coalesce((p_payload->>'paid')::bigint,-1)<>total THEN RAISE EXCEPTION 'SYNC_PAYMENT_TOTAL_MISMATCH'; END IF;
 FOR posting IN SELECT value FROM jsonb_array_elements(p_payload->'ledger') LOOP
 IF jsonb_typeof(posting->'entries') IS DISTINCT FROM 'array' OR jsonb_array_length(posting->'entries')<>2 OR posting->>'reversal_of_id' IS NOT NULL THEN RAISE EXCEPTION 'SYNC_INVALID_LEDGER'; END IF;
 SELECT coalesce(sum((value->>'debit_amount')::numeric),0),coalesce(sum((value->>'credit_amount')::numeric),0) INTO sum_dr,sum_cr FROM jsonb_array_elements(posting->'entries');
 IF sum_dr<=0 OR sum_dr<>sum_cr THEN RAISE EXCEPTION 'SYNC_UNBALANCED_LEDGER'; END IF;
 INSERT INTO public.financial_transactions(id,shop_id,worker_id,device_id,business_date,transaction_type,source_type,source_id,operation_id,description)
 VALUES((posting->>'id')::uuid,s,p_actor_id,d,(posting->>'business_date')::date,posting->>'transaction_type',posting->>'transaction_type',p_entity_id,p_operation_id,'Bill '||billrow.bill_number)
 RETURNING * INTO tx;
 PERFORM private.sync_publish_change(s,p_operation_id,'financial_transactions',tx.id,'upsert',to_jsonb(tx));
 FOR entry IN SELECT value FROM jsonb_array_elements(posting->'entries') LOOP
 IF (entry->>'debit_amount')::bigint<0 OR (entry->>'credit_amount')::bigint<0
 OR NOT EXISTS(SELECT 1 FROM public.accounts WHERE shop_id=s AND id=(entry->>'account_id')::uuid)
 THEN RAISE EXCEPTION 'SYNC_INVALID_LEDGER_ENTRY'; END IF;
 INSERT INTO public.ledger_entries(id,shop_id,transaction_id,account_id,customer_id,painter_id,debit_amount,credit_amount)
 VALUES((entry->>'id')::uuid,s,tx.id,(entry->>'account_id')::uuid,nullif(entry->>'customer_id','')::uuid,nullif(entry->>'painter_id','')::uuid,(entry->>'debit_amount')::bigint,(entry->>'credit_amount')::bigint)
 RETURNING * INTO le;
 PERFORM private.sync_publish_change(s,p_operation_id,'ledger_entries',le.id,'upsert',to_jsonb(le));
 END LOOP;
 END LOOP;
 result:=jsonb_build_object('operation_id',p_operation_id,'entity_id',p_entity_id,'bill_number',billrow.bill_number,'status','synced');
 PERFORM private.sync_finish_operation(s,d,p_operation_id,c->>'request_hash',result);
 RETURN result;
END;
$$;
REVOKE ALL ON FUNCTION private.sync_confirm_bill(uuid,uuid,uuid,uuid,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION private.sync_confirm_bill(uuid,uuid,uuid,uuid,jsonb) TO authenticated;
CREATE FUNCTION public.sync_confirm_bill(p_installation_id uuid,p_operation_id uuid,p_actor_id uuid,p_entity_id uuid,p_payload jsonb)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$ SELECT private.sync_confirm_bill(p_installation_id,p_operation_id,p_actor_id,p_entity_id,p_payload); $$;
REVOKE ALL ON FUNCTION public.sync_confirm_bill(uuid,uuid,uuid,uuid,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.sync_confirm_bill(uuid,uuid,uuid,uuid,jsonb) TO authenticated;
COMMIT;
