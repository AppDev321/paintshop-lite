-- Phase 04.2H: authenticated, idempotent cloud sync for supported confirmed bills.
-- Generated from reviewed admin_setup drafts. Apply only to a disposable/dev database first.
BEGIN;

-- Source: supabase/admin_setup/cloud_sync_authorization.sql
-- Phase 04.1: authorization and private sync primitives.
-- Draft only; generate a CLI migration and validate before deployment.


-- Resolve identity from the authenticated JWT, never from a client shop ID.
-- Lock shop then device, matching admin access and licensing lock order.
CREATE FUNCTION private.sync_device_context(p_installation_id uuid)
RETURNS public.shop_devices
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
    v_user uuid := auth.uid();
    v_shop_id uuid;
    v_shop public.shops%ROWTYPE;
    v_device public.shop_devices%ROWTYPE;
BEGIN
    IF v_user IS NULL OR p_installation_id IS NULL OR
        NOT EXISTS (SELECT 1 FROM auth.users u
                    WHERE u.id=v_user AND u.is_anonymous=true) THEN
        RAISE EXCEPTION 'SYNC_INVALID_IDENTITY' USING ERRCODE='42501';
    END IF;
    SELECT d.shop_id INTO v_shop_id FROM public.shop_devices d
    WHERE d.auth_user_id=v_user AND d.installation_id=p_installation_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'SYNC_DEVICE_DENIED' USING ERRCODE='42501';
    END IF;
    SELECT * INTO v_shop FROM public.shops WHERE id=v_shop_id FOR SHARE;
    IF NOT FOUND OR v_shop.status <> 'active' THEN
        RAISE EXCEPTION 'SYNC_SHOP_INACTIVE' USING ERRCODE='42501';
    END IF;
    SELECT * INTO v_device FROM public.shop_devices
    WHERE shop_id=v_shop_id AND auth_user_id=v_user
      AND installation_id=p_installation_id AND status='active' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'SYNC_DEVICE_DENIED' USING ERRCODE='42501';
    END IF;
    IF v_shop.connectivity_mode <> 'online_offline' THEN
        RAISE EXCEPTION 'SYNC_OFFLINE_ONLY' USING ERRCODE='42501';
    END IF;
    -- Deliberately separate entitlement to read/sync from new financial writes.
    -- Expired subscriptions may have legitimate pre-expiry pending operations.
    RETURN v_device;
END;
$$;
REVOKE ALL ON FUNCTION private.sync_device_context(uuid) FROM PUBLIC, anon, authenticated;

-- Internal check for new writes. Historical pending operations need a separate
-- explicit policy and validated handlers; never bypass this with client dates.
CREATE FUNCTION private.sync_require_current_subscription(p_shop_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.shop_subscriptions
        WHERE shop_id=p_shop_id AND status='active'
          AND starts_at<=clock_timestamp() AND grace_period_days=7
          AND (plan_type='lifetime' OR expires_at+interval '168 hours'>clock_timestamp())
    ) THEN
        RAISE EXCEPTION 'SYNC_SUBSCRIPTION_REQUIRED' USING ERRCODE='42501';
    END IF;
END;
$$;
REVOKE ALL ON FUNCTION private.sync_require_current_subscription(uuid) FROM PUBLIC, anon, authenticated;

-- Private helper serializes cursor allocation per tenant. Call only inside
-- the same transaction as validated mutations and their change-log inserts.
CREATE FUNCTION private.sync_next_cursor(p_shop_id uuid)
RETURNS bigint LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE v_cursor bigint;
BEGIN
    INSERT INTO public.shop_sync_cursors(shop_id,last_cursor)
    VALUES(p_shop_id,1)
    ON CONFLICT(shop_id) DO UPDATE
      SET last_cursor=public.shop_sync_cursors.last_cursor+1
    RETURNING last_cursor INTO v_cursor;
    RETURN v_cursor;
END;
$$;
REVOKE ALL ON FUNCTION private.sync_next_cursor(uuid) FROM PUBLIC, anon, authenticated;

-- Minimal authenticated preflight: no records, arbitrary tenant IDs, or writes.
CREATE FUNCTION private.sync_access(p_installation_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_device public.shop_devices%ROWTYPE; v_current boolean; v_cursor bigint;
BEGIN
    v_device := private.sync_device_context(p_installation_id);
    SELECT EXISTS (
        SELECT 1 FROM public.shop_subscriptions
        WHERE shop_id=v_device.shop_id AND status='active'
          AND starts_at<=clock_timestamp() AND grace_period_days=7
          AND (plan_type='lifetime' OR expires_at+interval '168 hours'>clock_timestamp())
    ) INTO v_current;
    SELECT last_cursor INTO v_cursor FROM public.shop_sync_cursors WHERE shop_id=v_device.shop_id;
    RETURN jsonb_build_object('shop_id',v_device.shop_id,'device_id',v_device.id,
        'can_write_now',v_current,'last_cursor',coalesce(v_cursor,0));
END;
$$;
REVOKE ALL ON FUNCTION private.sync_access(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.sync_access(uuid) TO authenticated;

CREATE FUNCTION public.sync_access(p_installation_id uuid)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$
    SELECT private.sync_access(p_installation_id);
$$;
REVOKE ALL ON FUNCTION public.sync_access(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.sync_access(uuid) TO authenticated;

-- Source: supabase/admin_setup/cloud_sync_operation_foundation.sql
-- Phase 04.2a: atomic operation receipt and change publication primitives.
-- Requires cloud_sync_authorization.sql. No public mutation endpoint yet.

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

-- Source: supabase/admin_setup/cloud_sync_sales.sql
-- Phase 04.2H Part 1: fully-paid, no-commission confirmed bills.
-- Credit, recoveries, advance offsets, commissions, held/edit/cancel are rejected
-- until their dedicated handlers are installed.

CREATE FUNCTION private.sync_confirm_bill(p_installation_id uuid,p_operation_id uuid,p_actor_id uuid,p_entity_id uuid,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
 c jsonb; s uuid; d uuid; bill jsonb; purchase jsonb; item jsonb; payment jsonb; posting jsonb; entry jsonb;
 billrow public.bills%ROWTYPE; purrow public.bill_purchases%ROWTYPE; tx public.financial_transactions%ROWTYPE;
 li public.bill_items%ROWTYPE; bp public.bill_payments%ROWTYPE; le public.ledger_entries%ROWTYPE;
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
 IF p_payload->>'bill_number' IS NULL OR NOT EXISTS (SELECT 1 FROM public.shop_devices WHERE id=d AND shop_id=s AND left(p_payload->>'bill_number',length(device_code)+1)=device_code||'-' AND substring(p_payload->>'bill_number' FROM length(device_code)+2) ~ '^[0-9]{6,} RAISE EXCEPTION 'SYNC_INVALID_BILL_NUMBER'; END IF;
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
 SELECT id INTO sales_account FROM public.accounts WHERE shop_id=s AND system_code='sales' AND account_type='income';
 IF sales_account IS NULL THEN RAISE EXCEPTION 'SYNC_SALES_ACCOUNT_NOT_FOUND'; END IF;
 IF customer IS NOT NULL THEN
   SELECT id INTO receivable_account FROM public.accounts WHERE shop_id=s AND system_code='customer_receivable' AND account_type='asset';
   IF receivable_account IS NULL THEN RAISE EXCEPTION 'SYNC_RECEIVABLE_ACCOUNT_NOT_FOUND'; END IF;
 END IF;
 SELECT count(*) INTO ledger_count FROM jsonb_array_elements(p_payload->'ledger') x;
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
 OR dr_painter IS NOT NULL OR cr_painter IS NOT NULL THEN RAISE EXCEPTION 'SYNC_INVALID_LEDGER_ENTRY'; END IF;
 posting_type:=posting->>'transaction_type';
 IF customer IS NULL THEN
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
 VALUES((posting->>'id')::uuid,s,p_actor_id,d,billrow.business_date,posting_type,posting_type,p_entity_id,p_operation_id,'Bill '||billrow.bill_number)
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
) THEN RAISE EXCEPTION 'SYNC_INVALID_BILL_NUMBER'; END IF;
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
 SELECT id INTO sales_account FROM public.accounts WHERE shop_id=s AND system_code='sales' AND account_type='income';
 IF sales_account IS NULL THEN RAISE EXCEPTION 'SYNC_SALES_ACCOUNT_NOT_FOUND'; END IF;
 IF customer IS NOT NULL THEN
   SELECT id INTO receivable_account FROM public.accounts WHERE shop_id=s AND system_code='customer_receivable' AND account_type='asset';
   IF receivable_account IS NULL THEN RAISE EXCEPTION 'SYNC_RECEIVABLE_ACCOUNT_NOT_FOUND'; END IF;
 END IF;
 SELECT count(*) INTO ledger_count FROM jsonb_array_elements(p_payload->'ledger') x;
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
 OR dr_painter IS NOT NULL OR cr_painter IS NOT NULL THEN RAISE EXCEPTION 'SYNC_INVALID_LEDGER_ENTRY'; END IF;
 posting_type:=posting->>'transaction_type';
 IF customer IS NULL THEN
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
 VALUES((posting->>'id')::uuid,s,p_actor_id,d,billrow.business_date,posting_type,posting_type,p_entity_id,p_operation_id,'Bill '||billrow.bill_number)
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
