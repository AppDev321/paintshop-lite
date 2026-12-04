-- Phase 04.2G part 2: recovery, painter settlement and advance offset.
-- Requires authorization, operation foundation and existing financial schema.
BEGIN;
CREATE FUNCTION private.sync_khata_settlement(p_installation_id uuid,p_operation_id uuid,p_actor_id uuid,p_type text,p_entity_id uuid,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
 c jsonb; s uuid; d uuid; painter boolean; is_offset boolean; person uuid; tbl text; person_key text;
 typ text; tx_type text; amount bigint; cash_id uuid; due_id uuid; advance_id uuid;
 due_code text; advance_code text; due_balance numeric; advance_balance numeric; cash_balance numeric;
 posting jsonb; e jsonb; dr_id uuid; cr_id uuid; dr_account uuid; cr_account uuid;
 dr_person uuid; cr_person uuid; expected_account uuid; expected_person uuid;
 tx_id uuid; tx_date date; a public.accounts%ROWTYPE; tx public.financial_transactions%ROWTYPE;
 le public.ledger_entries%ROWTYPE; row_data jsonb; result jsonb;
 allocations jsonb; item jsonb; target uuid; allocation_id uuid; allocated bigint; remaining bigint;
 expected_amount bigint; idx integer:=0; candidate record; allocation_row jsonb;
BEGIN
 c:=private.sync_begin_operation(p_installation_id,p_operation_id,p_type,p_entity_id,jsonb_build_object('actor_id',p_actor_id,'data',p_payload));
 IF (c->>'replayed')::boolean THEN RETURN c->'response'; END IF;
 s:=(c->>'shop_id')::uuid; d:=(c->>'device_id')::uuid;
 IF NOT EXISTS(SELECT 1 FROM public.workers WHERE shop_id=s AND id=p_actor_id AND status='active') THEN RAISE EXCEPTION 'SYNC_WORKER_REQUIRED' USING ERRCODE='42501'; END IF;
 IF jsonb_typeof(p_payload) IS DISTINCT FROM 'object' OR (p_payload ? 'painter_id')=(p_payload ? 'customer_id') THEN RAISE EXCEPTION 'SYNC_INVALID_PERSON'; END IF;
 painter:=p_payload ? 'painter_id';
 tbl:=CASE WHEN painter THEN 'painter_payments' ELSE 'customer_payments' END;
 person_key:=CASE WHEN painter THEN 'painter_id' ELSE 'customer_id' END;
 person:=(p_payload->>person_key)::uuid;
 is_offset:=p_type IN ('offset','advance_offset');
 typ:=CASE WHEN is_offset THEN p_type ELSE p_payload->>'payment_type' END;
 IF (painter AND NOT ((p_type='painter_payments' AND typ='payment') OR p_type='offset'))
 OR (NOT painter AND NOT ((p_type='customer_payments' AND typ='recovery') OR p_type='advance_offset'))
 OR typ IS NULL THEN RAISE EXCEPTION 'SYNC_UNSUPPORTED_KHATA_OPERATION'; END IF;
 IF painter THEN
 IF NOT EXISTS(SELECT 1 FROM public.painters WHERE shop_id=s AND id=person AND is_active AND merged_into_id IS NULL) THEN RAISE EXCEPTION 'SYNC_PERSON_NOT_FOUND'; END IF;
 ELSE
 IF NOT EXISTS(SELECT 1 FROM public.customers WHERE shop_id=s AND id=person AND is_active AND merged_into_id IS NULL) THEN RAISE EXCEPTION 'SYNC_PERSON_NOT_FOUND'; END IF;
 END IF;
 amount:=(p_payload->>'amount')::bigint;
 IF amount IS NULL OR amount<=0 OR amount>99999999999 THEN RAISE EXCEPTION 'SYNC_INVALID_AMOUNT'; END IF;
 due_code:=CASE WHEN painter THEN 'painter_payable' ELSE 'customer_receivable' END;
 advance_code:=CASE WHEN painter THEN 'painter_advance' ELSE 'customer_advance' END;
 SELECT id INTO due_id FROM public.accounts WHERE shop_id=s AND system_code=due_code AND account_type=CASE WHEN painter THEN 'liability' ELSE 'asset' END;
 SELECT coalesce(sum(CASE WHEN painter THEN credit_amount::numeric-debit_amount ELSE debit_amount::numeric-credit_amount END),0) INTO due_balance
 FROM public.ledger_entries WHERE shop_id=s AND account_id=due_id AND (CASE WHEN painter THEN painter_id ELSE customer_id END)=person;
 IF due_id IS NULL OR amount>due_balance THEN RAISE EXCEPTION 'SYNC_OUTSTANDING_CONFLICT' USING ERRCODE='40001'; END IF;
 IF is_offset THEN
 IF p_payload->>'account_id' IS NOT NULL THEN RAISE EXCEPTION 'SYNC_INVALID_OFFSET'; END IF;
 SELECT id INTO advance_id FROM public.accounts WHERE shop_id=s AND system_code=advance_code AND account_type=CASE WHEN painter THEN 'asset' ELSE 'liability' END;
 SELECT coalesce(sum(CASE WHEN painter THEN debit_amount::numeric-credit_amount ELSE credit_amount::numeric-debit_amount END),0) INTO advance_balance
 FROM public.ledger_entries WHERE shop_id=s AND account_id=advance_id AND (CASE WHEN painter THEN painter_id ELSE customer_id END)=person;
 IF advance_id IS NULL OR amount>advance_balance THEN RAISE EXCEPTION 'SYNC_ADVANCE_CONFLICT' USING ERRCODE='40001'; END IF;
 dr_account:=CASE WHEN painter THEN due_id ELSE advance_id END;
 cr_account:=CASE WHEN painter THEN advance_id ELSE due_id END;
 dr_person:=person; cr_person:=person;
 tx_type:=typ;
 ELSE
 cash_id:=(p_payload->>'account_id')::uuid;
 IF NOT EXISTS(SELECT 1 FROM public.accounts WHERE shop_id=s AND id=cash_id AND is_active AND account_category IN ('cash','bank','wallet')) THEN RAISE EXCEPTION 'SYNC_ACCOUNT_NOT_FOUND'; END IF;
 IF painter THEN
 SELECT coalesce(sum(debit_amount::numeric-credit_amount),0) INTO cash_balance FROM public.ledger_entries WHERE shop_id=s AND account_id=cash_id;
 IF amount>cash_balance THEN RAISE EXCEPTION 'SYNC_INSUFFICIENT_FUNDS' USING ERRCODE='40001'; END IF;
 dr_account:=due_id; cr_account:=cash_id; dr_person:=person; tx_type:='painter_payment';
 ELSE
 dr_account:=cash_id; cr_account:=due_id; cr_person:=person; tx_type:='customer_recovery';
 END IF;
 END IF;
 posting:=p_payload->'ledger';
 IF jsonb_typeof(posting) IS DISTINCT FROM 'object' OR posting->>'transaction_type' IS DISTINCT FROM tx_type OR posting->>'reversal_of_id' IS NOT NULL OR jsonb_typeof(posting->'entries') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'SYNC_INVALID_LEDGER'; END IF;
 IF jsonb_array_length(posting->'entries')<>2 THEN RAISE EXCEPTION 'SYNC_INVALID_LEDGER'; END IF;
 tx_id:=(posting->>'id')::uuid; tx_date:=(posting->>'business_date')::date;
 IF tx_id IS NULL OR tx_date IS NULL OR tx_date>(clock_timestamp() AT TIME ZONE 'Asia/Karachi')::date THEN RAISE EXCEPTION 'SYNC_INVALID_DATE'; END IF;
 FOR e IN SELECT value FROM jsonb_array_elements(posting->'entries') LOOP
 IF (e->>'debit_amount')::bigint=amount AND (e->>'credit_amount')::bigint=0 AND dr_id IS NULL THEN
 dr_id:=(e->>'id')::uuid; expected_account:=dr_account; expected_person:=dr_person;
 ELSIF (e->>'credit_amount')::bigint=amount AND (e->>'debit_amount')::bigint=0 AND cr_id IS NULL THEN
 cr_id:=(e->>'id')::uuid; expected_account:=cr_account; expected_person:=cr_person;
 ELSE RAISE EXCEPTION 'SYNC_INVALID_LEDGER'; END IF;
 IF (e->>'account_id')::uuid IS DISTINCT FROM expected_account
 OR (e->>'customer_id')::uuid IS DISTINCT FROM (CASE WHEN NOT painter THEN expected_person END)
 OR (e->>'painter_id')::uuid IS DISTINCT FROM (CASE WHEN painter THEN expected_person END) THEN RAISE EXCEPTION 'SYNC_INVALID_LEDGER'; END IF;
 END LOOP;
 IF dr_id IS NULL OR cr_id IS NULL OR dr_id=cr_id OR dr_account=cr_account THEN RAISE EXCEPTION 'SYNC_INVALID_LEDGER'; END IF;
 allocations:=p_payload->'allocations';
 IF jsonb_typeof(allocations) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'SYNC_INVALID_ALLOCATIONS'; END IF;
 -- Insert payment first for allocation FK. Any later failure rolls back everything.
 EXECUTE format('INSERT INTO public.%I AS x(id,shop_id,worker_id,device_id,business_date,%I,account_id,payment_type,amount,notes) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10) RETURNING to_jsonb(x)',tbl,person_key)
 INTO row_data USING p_entity_id,s,p_actor_id,d,tx_date,person,cash_id,typ,amount,p_payload->>'notes';
 PERFORM private.sync_publish_change(s,p_operation_id,tbl,p_entity_id,'upsert',row_data);
 remaining:=amount;
 IF painter THEN
 FOR candidate IN SELECT pc.id,pc.amount-coalesce((SELECT sum(pa.amount) FROM public.painter_payment_allocations pa JOIN public.painter_payments pp ON pp.shop_id=pa.shop_id AND pp.id=pa.payment_id WHERE pa.shop_id=pc.shop_id AND pa.commission_id=pc.id AND pp.status='confirmed'),0)
 -coalesce((SELECT sum(ra.amount) FROM public.return_commission_adjustments ra JOIN public.returns r ON r.shop_id=ra.shop_id AND r.id=ra.return_id WHERE ra.shop_id=pc.shop_id AND ra.commission_id=pc.id AND r.status='confirmed'),0) AS due
 FROM public.painter_commissions pc JOIN public.bill_painters bp ON bp.shop_id=pc.shop_id AND bp.id=pc.bill_painter_id
 WHERE pc.shop_id=s AND bp.painter_id=person AND pc.status='confirmed' ORDER BY pc.business_date,pc.created_at,pc.id
 LOOP
 EXIT WHEN remaining<=0; CONTINUE WHEN candidate.due<=0;
 expected_amount:=least(remaining,candidate.due); item:=allocations->idx;
 IF item IS NULL OR (item->>'commission_id')::uuid IS DISTINCT FROM candidate.id OR (item->>'amount')::bigint IS DISTINCT FROM expected_amount THEN RAISE EXCEPTION 'SYNC_ALLOCATION_CONFLICT' USING ERRCODE='40001'; END IF;
 allocation_id:=(item->>'id')::uuid;
 INSERT INTO public.painter_payment_allocations AS x(id,shop_id,payment_id,commission_id,amount) VALUES(allocation_id,s,p_entity_id,candidate.id,expected_amount) RETURNING to_jsonb(x) INTO allocation_row;
 PERFORM private.sync_publish_change(s,p_operation_id,'painter_payment_allocations',allocation_id,'upsert',allocation_row);
 remaining:=remaining-expected_amount; idx:=idx+1;
 END LOOP;
 ELSE
 FOR candidate IN SELECT p.id,p.total_amount-coalesce((SELECT sum(bp.amount) FROM public.bill_payments bp WHERE bp.shop_id=b.shop_id AND bp.bill_id=b.id AND bp.status='confirmed'),0)
 -coalesce((SELECT sum(ca.amount) FROM public.customer_payment_allocations ca JOIN public.customer_payments cp ON cp.shop_id=ca.shop_id AND cp.id=ca.payment_id WHERE ca.shop_id=p.shop_id AND ca.purchase_id=p.id AND cp.status='confirmed'),0) AS due
 FROM public.bill_purchases p JOIN public.bills b ON b.shop_id=p.shop_id AND b.id=p.bill_id
 WHERE b.shop_id=s AND b.customer_id=person AND b.status='confirmed' AND (SELECT count(*) FROM public.bill_purchases x WHERE x.shop_id=b.shop_id AND x.bill_id=b.id)=1 ORDER BY b.business_date,b.created_at,b.id
 LOOP
 EXIT WHEN remaining<=0; CONTINUE WHEN candidate.due<=0;
 expected_amount:=least(remaining,candidate.due); item:=allocations->idx;
 IF item IS NULL OR (item->>'purchase_id')::uuid IS DISTINCT FROM candidate.id OR (item->>'amount')::bigint IS DISTINCT FROM expected_amount THEN RAISE EXCEPTION 'SYNC_ALLOCATION_CONFLICT' USING ERRCODE='40001'; END IF;
 allocation_id:=(item->>'id')::uuid;
 INSERT INTO public.customer_payment_allocations AS x(id,shop_id,payment_id,purchase_id,amount) VALUES(allocation_id,s,p_entity_id,candidate.id,expected_amount) RETURNING to_jsonb(x) INTO allocation_row;
 PERFORM private.sync_publish_change(s,p_operation_id,'customer_payment_allocations',allocation_id,'upsert',allocation_row);
 remaining:=remaining-expected_amount; idx:=idx+1;
 END LOOP;
 END IF;
 IF idx<>jsonb_array_length(allocations) THEN RAISE EXCEPTION 'SYNC_ALLOCATION_CONFLICT' USING ERRCODE='40001'; END IF;
 INSERT INTO public.financial_transactions(id,shop_id,worker_id,device_id,business_date,transaction_type,source_type,source_id,operation_id,description)
 VALUES(tx_id,s,p_actor_id,d,tx_date,tx_type,tx_type,p_entity_id,p_operation_id,CASE WHEN is_offset THEN 'Advance adjustment' WHEN painter THEN 'Painter payment' ELSE 'Udhaar wasooli' END) RETURNING * INTO tx;
 PERFORM private.sync_publish_change(s,p_operation_id,'financial_transactions',tx.id,'upsert',to_jsonb(tx));
 FOR le IN INSERT INTO public.ledger_entries(id,shop_id,transaction_id,account_id,customer_id,painter_id,debit_amount,credit_amount)
 VALUES(dr_id,s,tx.id,dr_account,CASE WHEN NOT painter THEN dr_person END,CASE WHEN painter THEN dr_person END,amount,0),
 (cr_id,s,tx.id,cr_account,CASE WHEN NOT painter THEN cr_person END,CASE WHEN painter THEN cr_person END,0,amount) RETURNING * LOOP
 PERFORM private.sync_publish_change(s,p_operation_id,'ledger_entries',le.id,'upsert',to_jsonb(le));
 END LOOP;
 INSERT INTO public.audit_history(shop_id,worker_id,device_id,entity_type,entity_id,action,after_data) VALUES(s,p_actor_id,d,tbl,p_entity_id,p_type,row_data);
 result:=jsonb_build_object('operation_id',p_operation_id,'entity_id',p_entity_id,'status','synced');
 PERFORM private.sync_finish_operation(s,d,p_operation_id,c->>'request_hash',result);
 RETURN result;
END;
$$;
REVOKE ALL ON FUNCTION private.sync_khata_settlement(uuid,uuid,uuid,text,uuid,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION private.sync_khata_settlement(uuid,uuid,uuid,text,uuid,jsonb) TO authenticated;
CREATE FUNCTION public.sync_khata_settlement(p_installation_id uuid,p_operation_id uuid,p_actor_id uuid,p_type text,p_entity_id uuid,p_payload jsonb)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$
 SELECT private.sync_khata_settlement(p_installation_id,p_operation_id,p_actor_id,p_type,p_entity_id,p_payload);
$$;
REVOKE ALL ON FUNCTION public.sync_khata_settlement(uuid,uuid,uuid,text,uuid,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.sync_khata_settlement(uuid,uuid,uuid,text,uuid,jsonb) TO authenticated;
COMMIT;
