BEGIN;
DO $test$
DECLARE
 s uuid:=gen_random_uuid(); u uuid:=gen_random_uuid(); d uuid:=gen_random_uuid(); i uuid:=gen_random_uuid();
 o uuid:=gen_random_uuid(); cash uuid:=gen_random_uuid(); drawer uuid:=gen_random_uuid();
 eq uuid:=gen_random_uuid(); rec uuid:=gen_random_uuid(); ca uuid:=gen_random_uuid(); pp uuid:=gen_random_uuid(); pa uuid:=gen_random_uuid();
 customer uuid:=gen_random_uuid(); painter uuid:=gen_random_uuid(); person uuid; pk text; kind text; typ text; debit uuid; credit uuid; dr_person boolean; cr_person boolean; amt bigint; p jsonb; dr jsonb; cr jsonb; op uuid; entity uuid; r jsonb; dt date:=(now() AT TIME ZONE 'Asia/Karachi')::date; k int; bills uuid[]:=ARRAY[gen_random_uuid(),gen_random_uuid()]; purchases uuid[]:=ARRAY[gen_random_uuid(),gen_random_uuid()]; commissions uuid[]:=ARRAY[gen_random_uuid(),gen_random_uuid()]; bp uuid; alloc jsonb; target_key text; targets uuid[]; badop uuid; 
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
 -- Synthetic invoice and commission rows. Opening ledger balances are seeded above.
 FOR k IN 1..2 LOOP
 INSERT INTO public.bills(id,shop_id,worker_id,device_id,business_date,bill_number,customer_id,status,confirmed_at) VALUES(bills[k],s,o,d,dt-(3-k),'PC01-'||lpad(k::text,6,'0'),customer,'confirmed',now());
 INSERT INTO public.bill_purchases(id,shop_id,bill_id,worker_id,device_id,business_date,subtotal,total_amount) VALUES(purchases[k],s,bills[k],o,d,dt-(3-k),2000,2000);
 bp:=gen_random_uuid();
 INSERT INTO public.bill_painters(id,shop_id,bill_id,painter_id) VALUES(bp,s,bills[k],painter);
 INSERT INTO public.painter_commissions(id,shop_id,worker_id,device_id,business_date,bill_painter_id,purchase_id,amount) VALUES(commissions[k],s,o,d,dt-(3-k),bp,purchases[k],1000);
 END LOOP;
 FOR k IN 1..2 LOOP
 person:=CASE WHEN k=1 THEN customer ELSE painter END;
 pk:=CASE WHEN k=1 THEN 'customer_id' ELSE 'painter_id' END;
 kind:=CASE WHEN k=1 THEN 'customer_payments' ELSE 'painter_payments' END;
 typ:=CASE WHEN k=1 THEN 'customer_recovery' ELSE 'painter_payment' END;
 debit:=CASE WHEN k=1 THEN cash ELSE pp END;
 credit:=CASE WHEN k=1 THEN rec ELSE cash END;
 amt:=CASE WHEN k=1 THEN 3000 ELSE 1500 END;
 targets:=CASE WHEN k=1 THEN purchases ELSE commissions END;
 target_key:=CASE WHEN k=1 THEN 'purchase_id' ELSE 'commission_id' END;
 dr:=jsonb_build_object('id',gen_random_uuid(),'account_id',debit,'debit_amount',amt,'credit_amount',0);
 cr:=jsonb_build_object('id',gen_random_uuid(),'account_id',credit,'debit_amount',0,'credit_amount',amt);
 IF k=1 THEN cr:=cr||jsonb_build_object(pk,person); ELSE dr:=dr||jsonb_build_object(pk,person); END IF;
 alloc:=jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),target_key,targets[1],'amount',amt*2/3),jsonb_build_object('id',gen_random_uuid(),target_key,targets[2],'amount',amt/3));
 p:=jsonb_build_object(pk,person,'amount',amt,'payment_type',CASE WHEN k=1 THEN 'recovery' ELSE 'payment' END,'account_id',cash,'allocations',alloc,'ledger',jsonb_build_object('id',gen_random_uuid(),'business_date',dt,'transaction_type',typ,'entries',jsonb_build_array(dr,cr)));
 badop:=gen_random_uuid();
 BEGIN
 PERFORM public.sync_khata_settlement(i,badop,o,kind,gen_random_uuid(),jsonb_set(p,'{allocations}',jsonb_build_array(alloc->1,alloc->0)));
 RAISE EXCEPTION 'TEST_FIFO_ACCEPTED_WRONG_ORDER';
 EXCEPTION WHEN serialization_failure THEN IF SQLERRM<>'SYNC_ALLOCATION_CONFLICT' THEN RAISE; END IF; END;
 IF EXISTS(SELECT 1 FROM public.processed_operations WHERE operation_id=badop) OR EXISTS(SELECT 1 FROM public.change_log WHERE operation_id=badop) THEN RAISE EXCEPTION 'TEST_ALLOCATION_ROLLBACK'; END IF;
 op:=gen_random_uuid(); entity:=gen_random_uuid();
 r:=public.sync_khata_settlement(i,op,o,kind,entity,p);
 IF r->>'status' IS DISTINCT FROM 'synced' OR public.sync_khata_settlement(i,op,o,kind,entity,p) IS DISTINCT FROM r THEN RAISE EXCEPTION 'TEST_REPLAY'; END IF;
 IF k=1 THEN
 IF (SELECT sum(amount) FROM public.customer_payment_allocations WHERE payment_id=entity AND purchase_id=purchases[1]) IS DISTINCT FROM 2000::numeric OR (SELECT sum(amount) FROM public.customer_payment_allocations WHERE payment_id=entity AND purchase_id=purchases[2]) IS DISTINCT FROM 1000::numeric THEN RAISE EXCEPTION 'TEST_CUSTOMER_ALLOCATION'; END IF;
 ELSE
 IF (SELECT sum(amount) FROM public.painter_payment_allocations WHERE payment_id=entity AND commission_id=commissions[1]) IS DISTINCT FROM 1000::numeric OR (SELECT sum(amount) FROM public.painter_payment_allocations WHERE payment_id=entity AND commission_id=commissions[2]) IS DISTINCT FROM 500::numeric THEN RAISE EXCEPTION 'TEST_PAINTER_ALLOCATION'; END IF;
 END IF;
 END LOOP;
 IF (SELECT sum(debit_amount-credit_amount) FROM public.ledger_entries WHERE shop_id=s) IS DISTINCT FROM 0::numeric THEN RAISE EXCEPTION 'TEST_UNBALANCED'; END IF;
 SET CONSTRAINTS ALL IMMEDIATE;
END $test$;
ROLLBACK;
