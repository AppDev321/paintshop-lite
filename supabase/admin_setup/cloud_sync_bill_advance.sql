BEGIN;
CREATE OR REPLACE FUNCTION private.sync_confirm_bill(p_installation_id uuid,p_operation_id uuid,p_actor_id uuid,p_entity_id uuid,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
 c jsonb; s uuid; d uuid; bill jsonb; purchase jsonb; item jsonb; payment jsonb; posting jsonb; entry jsonb;
 billrow public.bills%ROWTYPE; purrow public.bill_purchases%ROWTYPE; tx public.financial_transactions%ROWTYPE;
 li public.bill_items%ROWTYPE; bp public.bill_payments%ROWTYPE; le public.ledger_entries%ROWTYPE;
 commission jsonb; painter_id_value uuid; commission_amount bigint; expense_id uuid; payable_id uuid; painter_row public.bill_painters%ROWTYPE; commission_row public.painter_commissions%ROWTYPE;
 advance_amount bigint; advance_account uuid; advance_balance numeric; advance_count int:=0; advance_payment public.customer_payments%ROWTYPE; advance_allocation public.customer_payment_allocations%ROWTYPE; advance_payment_id uuid; advance_allocation_id uuid;
 actor public.workers%ROWTYPE; customer uuid; total bigint; subtotal bigint; discount bigint; sum_pay bigint:=0;
 sum_items bigint:=0; sum_dr numeric; sum_cr numeric; sales_account uuid; receivable_account uuid; posting_type text; dr_account uuid; cr_account uuid; dr_amount bigint; cr_amount bigint; dr_customer uuid; cr_customer uuid; dr_painter uuid; cr_painter uuid; ledger_count integer; result jsonb; now_at timestamptz:=clock_timestamp();
BEGIN
 c:=private.sync_begin_operation(p_installation_id,p_operation_id,'confirm_bill',p_entity_id,jsonb_build_object('actor_id',p_actor_id,'data',p_payload));
 IF (c->>'replayed')::boolean THEN RETURN c->'response'; END IF;
 s:=(c->>'shop_id')::uuid; d:=(c->>'device_id')::uuid;
 SELECT * INTO actor FROM public.workers WHERE shop_id=s AND id=p_actor_id AND status='active';
 IF NOT FOUND THEN RAISE EXCEPTION 'SYNC_WORKER_REQUIRED' USING ERRCODE='42501'; END IF;
 IF jsonb_typeof(p_payload) IS DISTINCT FROM 'object'
 OR jsonb_typeof(p_payload->'items') IS DISTINCT FROM 'array'
 OR jsonb_typeof(p_payload->'payments') IS DISTINCT FROM 'array'
 OR jsonb_typeof(p_payload->'ledger') IS DISTINCT FROM 'array'
 OR jsonb_array_length(p_payload->'items') NOT BETWEEN 1 AND 500
 OR jsonb_array_length(p_payload->'payments') NOT BETWEEN 0 AND 20
 OR jsonb_array_length(p_payload->'ledger') NOT BETWEEN 1 AND 30
 OR coalesce(jsonb_array_length(p_payload->'recoveries'),0)<>0
 OR coalesce(jsonb_array_length(p_payload->'commissions'),0)>20

 OR coalesce((p_payload->>'old_recovery')::bigint,0)<>0
 THEN RAISE EXCEPTION 'SYNC_UNSUPPORTED_BILL_FEATURE'; END IF;
 IF EXISTS(SELECT 1 FROM public.bills WHERE shop_id=s AND id=p_entity_id) THEN RAISE EXCEPTION 'SYNC_BILL_ID_CONFLICT' USING ERRCODE='23505'; END IF;
 IF p_payload->>'business_date' IS NULL OR (p_payload->>'business_date')::date>(now_at AT TIME ZONE 'Asia/Karachi')::date THEN RAISE EXCEPTION 'SYNC_INVALID_DATE'; END IF;
 customer:=nullif(p_payload->>'customer_id','')::uuid;
 IF customer IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.customers WHERE shop_id=s AND id=customer AND is_active AND merged_into_id IS NULL) THEN RAISE EXCEPTION 'SYNC_CUSTOMER_NOT_FOUND'; END IF;
 IF customer IS NULL AND (coalesce((p_payload->>'paid')::bigint,0)<>(p_payload->>'total')::bigint) THEN RAISE EXCEPTION 'SYNC_CREDIT_REQUIRES_CUSTOMER'; END IF;
 subtotal:=(p_payload->>'subtotal')::bigint; discount:=(p_payload->>'discount')::bigint; total:=(p_payload->>'total')::bigint;
 IF subtotal IS NULL OR discount IS NULL OR total IS NULL OR subtotal<=0 OR discount<0 OR total<=0 OR subtotal-discount<>total OR total>99999999999 THEN RAISE EXCEPTION 'SYNC_INVALID_TOTAL'; END IF;
 IF p_payload->>'bill_number' IS NULL OR NOT EXISTS (SELECT 1 FROM public.shop_devices WHERE id=d AND shop_id=s AND left(p_payload->>'bill_number',length(device_code)+1)=device_code||'-' AND substring(p_payload->>'bill_number' FROM length(device_code)+2) ~ '^[0-9]{6,}$') THEN RAISE EXCEPTION 'SYNC_INVALID_BILL_NUMBER'; END IF;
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
 advance_amount:=coalesce((p_payload->>'advance_applied')::bigint,0);
 IF advance_amount<0 OR (advance_amount>0 AND customer IS NULL) THEN RAISE EXCEPTION 'SYNC_INVALID_ADVANCE'; END IF;
 IF sum_pay+advance_amount>total OR (customer IS NULL AND sum_pay<>total) OR coalesce((p_payload->>'paid')::bigint,-1)<>sum_pay+advance_amount THEN RAISE EXCEPTION 'SYNC_PAYMENT_TOTAL_MISMATCH'; END IF;
 SELECT id INTO sales_account FROM public.accounts WHERE shop_id=s AND system_code='sales' AND account_type='income';
 IF sales_account IS NULL THEN RAISE EXCEPTION 'SYNC_SALES_ACCOUNT_NOT_FOUND'; END IF;
 IF customer IS NOT NULL THEN
   SELECT id INTO receivable_account FROM public.accounts WHERE shop_id=s AND system_code='customer_receivable' AND account_type='asset';
   IF receivable_account IS NULL THEN RAISE EXCEPTION 'SYNC_RECEIVABLE_ACCOUNT_NOT_FOUND'; END IF;
 END IF;
 IF advance_amount>0 THEN
 SELECT id INTO advance_account FROM public.accounts WHERE shop_id=s AND system_code='customer_advance' AND account_type='liability';
 SELECT coalesce(sum(credit_amount::numeric-debit_amount),0) INTO advance_balance FROM public.ledger_entries WHERE shop_id=s AND account_id=advance_account AND customer_id=customer;
 IF advance_account IS NULL OR advance_balance<advance_amount THEN RAISE EXCEPTION 'SYNC_ADVANCE_CONFLICT' USING ERRCODE='40001'; END IF;
 advance_payment_id:=(p_payload->>'advance_payment_id')::uuid;
 advance_allocation_id:=(p_payload->>'advance_allocation_id')::uuid;
 IF advance_payment_id IS NULL OR advance_allocation_id IS NULL THEN RAISE EXCEPTION 'SYNC_ADVANCE_IDS_REQUIRED'; END IF;
 INSERT INTO public.customer_payments(id,shop_id,worker_id,device_id,business_date,customer_id,account_id,payment_type,amount)
 VALUES(advance_payment_id,s,p_actor_id,d,billrow.business_date,customer,NULL,'advance_offset',advance_amount) RETURNING * INTO advance_payment;
 PERFORM private.sync_publish_change(s,p_operation_id,'customer_payments',advance_payment.id,'upsert',to_jsonb(advance_payment));
 INSERT INTO public.customer_payment_allocations(id,shop_id,payment_id,purchase_id,amount)
 VALUES(advance_allocation_id,s,advance_payment_id,purrow.id,advance_amount) RETURNING * INTO advance_allocation;
 PERFORM private.sync_publish_change(s,p_operation_id,'customer_payment_allocations',advance_allocation.id,'upsert',to_jsonb(advance_allocation));
 END IF;
 FOR commission IN SELECT value FROM jsonb_array_elements(coalesce(p_payload->'commissions','[]'::jsonb)) LOOP
 painter_id_value:=(commission->>'painter_id')::uuid;
 commission_amount:=(commission->>'amount')::bigint;
 IF commission_amount IS NULL OR commission_amount<0 OR commission_amount>99999999999
 OR (commission->>'purchase_id')::uuid IS DISTINCT FROM purrow.id
 OR NOT EXISTS(SELECT 1 FROM public.painters WHERE shop_id=s AND id=painter_id_value AND is_active AND merged_into_id IS NULL)
 OR EXISTS(SELECT 1 FROM public.bill_painters WHERE shop_id=s AND bill_id=p_entity_id AND painter_id=painter_id_value)
 THEN RAISE EXCEPTION 'SYNC_INVALID_COMMISSION'; END IF;
 INSERT INTO public.bill_painters(id,shop_id,bill_id,painter_id)
 VALUES((commission->>'bill_painter_id')::uuid,s,p_entity_id,painter_id_value) RETURNING * INTO painter_row;
 PERFORM private.sync_publish_change(s,p_operation_id,'bill_painters',painter_row.id,'upsert',to_jsonb(painter_row));
 INSERT INTO public.painter_commissions(id,shop_id,worker_id,device_id,business_date,bill_painter_id,purchase_id,amount)
 VALUES((commission->>'id')::uuid,s,p_actor_id,d,billrow.business_date,painter_row.id,purrow.id,commission_amount) RETURNING * INTO commission_row;
 PERFORM private.sync_publish_change(s,p_operation_id,'painter_commissions',commission_row.id,'upsert',to_jsonb(commission_row));
 END LOOP;
 SELECT id INTO expense_id FROM public.accounts WHERE shop_id=s AND system_code='painter_commission' AND account_type='expense';
 SELECT id INTO payable_id FROM public.accounts WHERE shop_id=s AND system_code='painter_payable' AND account_type='liability';
 SELECT count(*) INTO ledger_count FROM jsonb_array_elements(p_payload->'ledger') x WHERE x.value->>'transaction_type' IS DISTINCT FROM 'painter_commission';
 IF customer IS NULL THEN
   IF ledger_count<>(SELECT count(*) FROM public.bill_payments WHERE shop_id=s AND bill_id=p_entity_id)
   THEN RAISE EXCEPTION 'SYNC_LEDGER_PAYMENT_COUNT_MISMATCH'; END IF;
 ELSE
   IF (SELECT count(*) FROM jsonb_array_elements(p_payload->'ledger') x WHERE x.value->>'transaction_type'='bill_sale')<>1
   OR (SELECT count(*) FROM jsonb_array_elements(p_payload->'ledger') x WHERE x.value->>'transaction_type'='bill_payment')<>(SELECT count(*) FROM public.bill_payments WHERE shop_id=s AND bill_id=p_entity_id)
   THEN RAISE EXCEPTION 'SYNC_LEDGER_PAYMENT_COUNT_MISMATCH'; END IF;
 END IF;
 FOR posting IN SELECT value FROM jsonb_array_elements(p_payload->'ledger') LOOP
 IF jsonb_typeof(posting->'entries') IS DISTINCT FROM 'array' OR jsonb_array_length(posting->'entries')<>2 OR posting->>'reversal_of_id' IS NOT NULL
 OR (posting->>'business_date')::date IS DISTINCT FROM billrow.business_date THEN RAISE EXCEPTION 'SYNC_INVALID_LEDGER'; END IF;
 SELECT coalesce(sum((value->>'debit_amount')::numeric),0),coalesce(sum((value->>'credit_amount')::numeric),0) INTO sum_dr,sum_cr FROM jsonb_array_elements(posting->'entries');
 IF sum_dr<=0 OR sum_dr<>sum_cr OR sum_dr>99999999999 THEN RAISE EXCEPTION 'SYNC_UNBALANCED_LEDGER'; END IF;
 SELECT (value->>'account_id')::uuid,(value->>'debit_amount')::bigint,nullif(value->>'customer_id','')::uuid,nullif(value->>'painter_id','')::uuid
 INTO dr_account,dr_amount,dr_customer,dr_painter FROM jsonb_array_elements(posting->'entries') WHERE (value->>'debit_amount')::bigint>0 AND (value->>'credit_amount')::bigint=0;
 SELECT (value->>'account_id')::uuid,(value->>'credit_amount')::bigint,nullif(value->>'customer_id','')::uuid,nullif(value->>'painter_id','')::uuid
 INTO cr_account,cr_amount,cr_customer,cr_painter FROM jsonb_array_elements(posting->'entries') WHERE (value->>'credit_amount')::bigint>0 AND (value->>'debit_amount')::bigint=0;
 IF dr_account IS NULL OR cr_account IS NULL OR dr_account=cr_account OR dr_amount<>cr_amount
 THEN RAISE EXCEPTION 'SYNC_INVALID_LEDGER_ENTRY'; END IF;
 posting_type:=posting->>'transaction_type';
 IF posting_type IS NULL THEN RAISE EXCEPTION 'SYNC_INVALID_LEDGER_TYPE'; END IF;
 IF posting_type='advance_offset' THEN
 IF advance_amount<=0 OR dr_account IS DISTINCT FROM advance_account OR cr_account IS DISTINCT FROM receivable_account OR dr_customer IS DISTINCT FROM customer OR cr_customer IS DISTINCT FROM customer OR dr_painter IS NOT NULL OR cr_painter IS NOT NULL OR dr_amount<>advance_amount THEN RAISE EXCEPTION 'SYNC_INVALID_ADVANCE_LEDGER'; END IF;
 advance_count:=advance_count+1;
 ELSIF posting_type='painter_commission' THEN
 IF expense_id IS NULL OR payable_id IS NULL OR dr_account<>expense_id OR cr_account<>payable_id OR dr_customer IS NOT NULL OR cr_customer IS NOT NULL OR dr_painter IS NOT NULL OR cr_painter IS NULL
 OR NOT EXISTS(SELECT 1 FROM public.painter_commissions pc JOIN public.bill_painters bpr ON bpr.shop_id=pc.shop_id AND bpr.id=pc.bill_painter_id WHERE pc.shop_id=s AND bpr.bill_id=p_entity_id AND bpr.painter_id=cr_painter AND pc.amount=cr_amount)
 THEN RAISE EXCEPTION 'SYNC_INVALID_COMMISSION_LEDGER'; END IF;
 ELSIF dr_painter IS NOT NULL OR cr_painter IS NOT NULL THEN RAISE EXCEPTION 'SYNC_INVALID_LEDGER_ENTRY';
 ELSIF customer IS NULL THEN
   IF posting_type<>'bill_sale' OR dr_customer IS NOT NULL OR cr_customer IS NOT NULL OR cr_account<>sales_account
   OR NOT EXISTS(SELECT 1 FROM public.bill_payments WHERE shop_id=s AND bill_id=p_entity_id AND account_id=dr_account AND amount=dr_amount)
   THEN RAISE EXCEPTION 'SYNC_LEDGER_DOES_NOT_MATCH_PAYMENT'; END IF;
 ELSE
   IF posting_type='bill_sale' THEN
     IF dr_account<>receivable_account OR cr_account<>sales_account OR dr_amount<>total
     OR dr_customer IS DISTINCT FROM customer OR cr_customer IS NOT NULL
     OR (SELECT count(*) FROM jsonb_array_elements(p_payload->'ledger') x WHERE x.value->>'transaction_type'='bill_sale')<>1
     THEN RAISE EXCEPTION 'SYNC_INVALID_BILL_SALE_LEDGER'; END IF;
   ELSIF posting_type='bill_payment' THEN
     IF dr_customer IS NOT NULL OR cr_account<>receivable_account OR cr_customer IS DISTINCT FROM customer
     OR NOT EXISTS(SELECT 1 FROM public.bill_payments WHERE shop_id=s AND bill_id=p_entity_id AND account_id=dr_account AND amount=dr_amount)
     THEN RAISE EXCEPTION 'SYNC_LEDGER_DOES_NOT_MATCH_PAYMENT'; END IF;
   ELSE RAISE EXCEPTION 'SYNC_INVALID_LEDGER_TYPE'; END IF;
 END IF;
 INSERT INTO public.financial_transactions(id,shop_id,worker_id,device_id,business_date,transaction_type,source_type,source_id,operation_id,description)
 VALUES((posting->>'id')::uuid,s,p_actor_id,d,billrow.business_date,posting_type,posting_type,CASE WHEN posting_type='advance_offset' THEN advance_payment_id ELSE p_entity_id END,p_operation_id,'Bill '||billrow.bill_number)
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
 IF advance_count<>(CASE WHEN advance_amount>0 THEN 1 ELSE 0 END) THEN RAISE EXCEPTION 'SYNC_ADVANCE_LEDGER_COUNT'; END IF;
 IF EXISTS(
 (SELECT bpr.painter_id,pc.amount FROM public.painter_commissions pc JOIN public.bill_painters bpr ON bpr.shop_id=pc.shop_id AND bpr.id=pc.bill_painter_id WHERE pc.shop_id=s AND bpr.bill_id=p_entity_id AND pc.amount>0
 EXCEPT ALL
 SELECT (e->>'painter_id')::uuid,(e->>'credit_amount')::bigint FROM jsonb_array_elements(p_payload->'ledger') p CROSS JOIN LATERAL jsonb_array_elements(p->'entries') e WHERE p->>'transaction_type'='painter_commission' AND (e->>'credit_amount')::bigint>0)
 UNION ALL
 (SELECT (e->>'painter_id')::uuid,(e->>'credit_amount')::bigint FROM jsonb_array_elements(p_payload->'ledger') p CROSS JOIN LATERAL jsonb_array_elements(p->'entries') e WHERE p->>'transaction_type'='painter_commission' AND (e->>'credit_amount')::bigint>0
 EXCEPT ALL
 SELECT bpr.painter_id,pc.amount FROM public.painter_commissions pc JOIN public.bill_painters bpr ON bpr.shop_id=pc.shop_id AND bpr.id=pc.bill_painter_id WHERE pc.shop_id=s AND bpr.bill_id=p_entity_id AND pc.amount>0)
 ) THEN RAISE EXCEPTION 'SYNC_COMMISSION_MULTISET_MISMATCH'; END IF;
 -- Match payment postings as a multiset, not just existence/count.
 IF EXISTS (
   (SELECT account_id,amount FROM public.bill_payments WHERE shop_id=s AND bill_id=p_entity_id
    EXCEPT ALL
    SELECT (e->>'account_id')::uuid,(e->>'debit_amount')::bigint
    FROM jsonb_array_elements(p_payload->'ledger') p
    CROSS JOIN LATERAL jsonb_array_elements(p->'entries') e
    WHERE (e->>'debit_amount')::bigint>0 AND
      p->>'transaction_type'=CASE WHEN customer IS NULL THEN 'bill_sale' ELSE 'bill_payment' END)
   UNION ALL
   (SELECT (e->>'account_id')::uuid,(e->>'debit_amount')::bigint
    FROM jsonb_array_elements(p_payload->'ledger') p
    CROSS JOIN LATERAL jsonb_array_elements(p->'entries') e
    WHERE (e->>'debit_amount')::bigint>0 AND
      p->>'transaction_type'=CASE WHEN customer IS NULL THEN 'bill_sale' ELSE 'bill_payment' END
    EXCEPT ALL
    SELECT account_id,amount FROM public.bill_payments WHERE shop_id=s AND bill_id=p_entity_id)
 ) THEN RAISE EXCEPTION 'SYNC_LEDGER_PAYMENT_MULTISET_MISMATCH'; END IF;
 INSERT INTO public.audit_history(shop_id,worker_id,device_id,entity_type,entity_id,action,after_data) VALUES(s,p_actor_id,d,'bills',p_entity_id,'confirm_bill',to_jsonb(billrow));
 result:=jsonb_build_object('operation_id',p_operation_id,'entity_id',p_entity_id,'bill_number',billrow.bill_number,'status','synced');
 PERFORM private.sync_finish_operation(s,d,p_operation_id,c->>'request_hash',result);
 RETURN result;
END;
$$;
COMMIT;
