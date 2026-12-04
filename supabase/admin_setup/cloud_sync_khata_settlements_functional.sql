BEGIN;
DO $test$
DECLARE
 s uuid:=gen_random_uuid(); u uuid:=gen_random_uuid(); d uuid:=gen_random_uuid(); i uuid:=gen_random_uuid();
 o uuid:=gen_random_uuid(); cash uuid:=gen_random_uuid(); drawer uuid:=gen_random_uuid();
 eq uuid:=gen_random_uuid(); rec uuid:=gen_random_uuid(); ca uuid:=gen_random_uuid(); pp uuid:=gen_random_uuid(); pa uuid:=gen_random_uuid();
 customer uuid:=gen_random_uuid(); painter uuid:=gen_random_uuid(); person uuid; pk text; kind text; typ text; debit uuid; credit uuid; dr_person boolean; cr_person boolean; amt bigint; p jsonb; dr jsonb; cr jsonb; op uuid; entity uuid; r jsonb; dt date:=(now() AT TIME ZONE 'Asia/Karachi')::date; k int;
BEGIN
 INSERT INTO auth.users(id,is_anonymous,role,aud) VALUES(u,true,'authenticated','authenticated');
 INSERT INTO public.shops(id,name,owner_name,phone,connectivity_mode) VALUES(s,'Settlement fixture','Owner','03000000000','online_offline');
 INSERT INTO public.shop_devices(id,shop_id,auth_user_id,device_name,device_code,installation_id,platform) VALUES(d,s,u,'Fixture','PC01',i,'android');
 INSERT INTO public.shop_subscriptions(shop_id,starts_at,expires_at) VALUES(s,now()-interval '1 day',now()+interval '30 days');
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated','is_anonymous',true)::text,true);
 PERFORM public.sync_bootstrap(i,gen_random_uuid(),o,cash,drawer);
 PERFORM public.sync_person(i,gen_random_uuid(),o,'create_customers',customer,jsonb_build_object('name','Fixture customer','phone','03001234567','version',1));
 PERFORM public.sync_person(i,gen_random_uuid(),o,'create_painters',painter,jsonb_build_object('name','Fixture painter','version',1));
 -- Seed opening balances using the tested handler, then advances.
 FOR k IN 1..4 LOOP
 person:=CASE WHEN k IN (1,3) THEN customer ELSE painter END;
 pk:=CASE WHEN k IN (1,3) THEN 'customer_id' ELSE 'painter_id' END;
 kind:=CASE k WHEN 1 THEN 'opening_due' WHEN 2 THEN 'opening_payable' WHEN 3 THEN 'customer_payments' ELSE 'painter_payments' END;
 typ:=CASE k WHEN 1 THEN 'opening_due' WHEN 2 THEN 'opening_payable' WHEN 3 THEN 'customer_advance' ELSE 'painter_advance' END;
 debit:=CASE k WHEN 1 THEN rec WHEN 2 THEN eq WHEN 3 THEN cash ELSE pa END;
 credit:=CASE k WHEN 1 THEN eq WHEN 2 THEN pp WHEN 3 THEN ca ELSE cash END;
 amt:=CASE k WHEN 1 THEN 10000 WHEN 2 THEN 6000 WHEN 3 THEN 5000 ELSE 1000 END;
 dr:=jsonb_build_object('id',gen_random_uuid(),'account_id',debit,'debit_amount',amt,'credit_amount',0);
 cr:=jsonb_build_object('id',gen_random_uuid(),'account_id',credit,'debit_amount',0,'credit_amount',amt);
 IF k IN (1,4) THEN dr:=dr||jsonb_build_object(pk,person); ELSE cr:=cr||jsonb_build_object(pk,person); END IF;
 p:=jsonb_build_object(pk,person,'amount',amt,'payment_type',CASE WHEN k<=2 THEN kind ELSE 'advance' END,'account_id',CASE WHEN k<=2 THEN NULL ELSE cash END,'ledger',jsonb_build_object('id',gen_random_uuid(),'business_date',dt,'transaction_type',typ,'entries',jsonb_build_array(dr,cr)));
 PERFORM public.sync_khata_opening_advance(i,gen_random_uuid(),o,kind,gen_random_uuid(),p);
 END LOOP;
 -- Settle the opening balances (no invoice or commission allocation required).
 FOR k IN 1..4 LOOP
 person:=CASE WHEN k IN (1,3) THEN customer ELSE painter END;
 pk:=CASE WHEN k IN (1,3) THEN 'customer_id' ELSE 'painter_id' END;
 kind:=CASE k WHEN 1 THEN 'customer_payments' WHEN 2 THEN 'painter_payments' WHEN 3 THEN 'advance_offset' ELSE 'offset' END;
 typ:=CASE k WHEN 1 THEN 'customer_recovery' WHEN 2 THEN 'painter_payment' WHEN 3 THEN 'advance_offset' ELSE 'offset' END;
 debit:=CASE k WHEN 1 THEN cash WHEN 2 THEN pp WHEN 3 THEN ca ELSE pp END;
 credit:=CASE k WHEN 1 THEN rec WHEN 2 THEN cash WHEN 3 THEN rec ELSE pa END;
 amt:=CASE k WHEN 1 THEN 3000 WHEN 2 THEN 2000 WHEN 3 THEN 1500 ELSE 500 END;
 dr:=jsonb_build_object('id',gen_random_uuid(),'account_id',debit,'debit_amount',amt,'credit_amount',0);
 cr:=jsonb_build_object('id',gen_random_uuid(),'account_id',credit,'debit_amount',0,'credit_amount',amt);
 IF k<>1 THEN dr:=dr||jsonb_build_object(pk,person); END IF;
 IF k<>2 THEN cr:=cr||jsonb_build_object(pk,person); END IF;
 p:=jsonb_build_object(pk,person,'amount',amt,'payment_type',CASE k WHEN 1 THEN 'recovery' WHEN 2 THEN 'payment' ELSE kind END,'account_id',CASE WHEN k<=2 THEN cash ELSE NULL END,'allocations','[]'::jsonb,'ledger',jsonb_build_object('id',gen_random_uuid(),'business_date',dt,'transaction_type',typ,'entries',jsonb_build_array(dr,cr)));
 op:=gen_random_uuid(); entity:=gen_random_uuid();
 r:=public.sync_khata_settlement(i,op,o,kind,entity,p);
 IF r->>'status' IS DISTINCT FROM 'synced' OR public.sync_khata_settlement(i,op,o,kind,entity,p) IS DISTINCT FROM r THEN RAISE EXCEPTION 'TEST_SETTLEMENT_RETRY %',k; END IF;
 IF (SELECT count(*) FROM public.financial_transactions WHERE shop_id=s AND operation_id=op)<>1 THEN RAISE EXCEPTION 'TEST_DUPLICATE_TRANSACTION'; END IF;
 END LOOP;
 IF (SELECT sum(debit_amount-credit_amount) FROM public.ledger_entries WHERE shop_id=s AND account_id=rec) IS DISTINCT FROM 5500::numeric
 OR (SELECT sum(credit_amount-debit_amount) FROM public.ledger_entries WHERE shop_id=s AND account_id=ca) IS DISTINCT FROM 3500::numeric
 OR (SELECT sum(credit_amount-debit_amount) FROM public.ledger_entries WHERE shop_id=s AND account_id=pp) IS DISTINCT FROM 3500::numeric
 OR (SELECT sum(debit_amount-credit_amount) FROM public.ledger_entries WHERE shop_id=s AND account_id=pa) IS DISTINCT FROM 500::numeric
 OR (SELECT sum(debit_amount-credit_amount) FROM public.ledger_entries WHERE shop_id=s AND account_id=cash) IS DISTINCT FROM 5000::numeric
 OR (SELECT sum(debit_amount-credit_amount) FROM public.ledger_entries WHERE shop_id=s) IS DISTINCT FROM 0::numeric THEN RAISE EXCEPTION 'TEST_SETTLEMENT_BALANCES'; END IF;
 BEGIN
 PERFORM public.sync_khata_settlement(i,gen_random_uuid(),o,'offset',gen_random_uuid(),p||jsonb_build_object('amount',1000));
 RAISE EXCEPTION 'TEST_EXCESS_ADVANCE_ACCEPTED';
 EXCEPTION WHEN serialization_failure THEN IF SQLERRM<>'SYNC_ADVANCE_CONFLICT' THEN RAISE; END IF; END;
 BEGIN
 PERFORM public.sync_khata_settlement(i,gen_random_uuid(),o,'offset',gen_random_uuid(),p||jsonb_build_object('amount',4000));
 RAISE EXCEPTION 'TEST_EXCESS_DUE_ACCEPTED';
 EXCEPTION WHEN serialization_failure THEN IF SQLERRM<>'SYNC_OUTSTANDING_CONFLICT' THEN RAISE; END IF; END;
 SET CONSTRAINTS ALL IMMEDIATE;
END $test$;
ROLLBACK;
