BEGIN;
DO $test$
DECLARE
 s uuid:=gen_random_uuid(); u uuid:=gen_random_uuid(); d uuid:=gen_random_uuid(); i uuid:=gen_random_uuid();
 o uuid:=gen_random_uuid(); cash uuid:=gen_random_uuid(); drawer uuid:=gen_random_uuid();
 eq uuid:=gen_random_uuid(); rec uuid:=gen_random_uuid(); ca uuid:=gen_random_uuid(); pp uuid:=gen_random_uuid(); pa uuid:=gen_random_uuid();
 c1 uuid:=gen_random_uuid(); c2 uuid:=gen_random_uuid(); p1 uuid:=gen_random_uuid(); p2 uuid:=gen_random_uuid();
 person uuid; sys uuid; other_account uuid; debit uuid; credit uuid; entity uuid; op uuid; kind text; typ text; person_key text; person_debit boolean; is_open boolean; amt bigint; payload jsonb; posting jsonb; r jsonb; dr jsonb; cr jsonb; dt date:=(now() AT TIME ZONE 'Asia/Karachi')::date; k integer;
BEGIN
 INSERT INTO auth.users(id,is_anonymous,role,aud) VALUES(u,true,'authenticated','authenticated');
 INSERT INTO public.shops(id,name,owner_name,phone,connectivity_mode) VALUES(s,'Khata fixture','Owner','03000000000','online_offline');
 INSERT INTO public.shop_devices(id,shop_id,auth_user_id,device_name,device_code,installation_id,platform) VALUES(d,s,u,'Fixture','PC01',i,'android');
 INSERT INTO public.shop_subscriptions(shop_id,starts_at,expires_at) VALUES(s,now()-interval '1 day',now()+interval '30 days');
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated','is_anonymous',true)::text,true);
 PERFORM public.sync_bootstrap(i,gen_random_uuid(),o,cash,drawer);
 PERFORM public.sync_person(i,gen_random_uuid(),o,'create_customers',c1,jsonb_build_object('name','Fixture C1','phone','03001234567','version',1));
 PERFORM public.sync_person(i,gen_random_uuid(),o,'create_customers',c2,jsonb_build_object('name','Fixture C2','phone','03001234568','version',1));
 PERFORM public.sync_person(i,gen_random_uuid(),o,'create_painters',p1,jsonb_build_object('name','Fixture P1','version',1));
 PERFORM public.sync_person(i,gen_random_uuid(),o,'create_painters',p2,jsonb_build_object('name','Fixture P2','version',1));
 FOR k IN 1..6 LOOP
 person:=CASE k WHEN 1 THEN c1 WHEN 2 THEN c2 WHEN 3 THEN p1 WHEN 4 THEN p2 WHEN 5 THEN c1 ELSE p1 END;
 person_key:=CASE WHEN k IN (1,2,5) THEN 'customer_id' ELSE 'painter_id' END;
 kind:=CASE k WHEN 1 THEN 'opening_due' WHEN 2 THEN 'opening_advance' WHEN 3 THEN 'opening_payable' WHEN 4 THEN 'opening_advance' WHEN 5 THEN 'customer_payments' ELSE 'painter_payments' END;
 is_open:=k<=4;
 typ:=CASE WHEN is_open THEN kind WHEN k=5 THEN 'customer_advance' ELSE 'painter_advance' END;
 sys:=CASE k WHEN 1 THEN rec WHEN 2 THEN ca WHEN 3 THEN pp WHEN 4 THEN pa WHEN 5 THEN ca ELSE pa END;
 person_debit:=k IN (1,4,6);
 other_account:=CASE WHEN is_open THEN eq ELSE cash END;
 debit:=CASE WHEN person_debit THEN sys ELSE other_account END;
 credit:=CASE WHEN person_debit THEN other_account ELSE sys END;
 amt:=CASE k WHEN 5 THEN 3000 WHEN 6 THEN 1000 ELSE 5000 END;
 dr:=jsonb_build_object('id',gen_random_uuid(),'account_id',debit,'debit_amount',amt,'credit_amount',0);
 cr:=jsonb_build_object('id',gen_random_uuid(),'account_id',credit,'debit_amount',0,'credit_amount',amt);
 IF person_debit THEN dr:=dr||jsonb_build_object(person_key,person); ELSE cr:=cr||jsonb_build_object(person_key,person); END IF;
 posting:=jsonb_build_object('id',gen_random_uuid(),'transaction_type',typ,'business_date',dt,'entries',jsonb_build_array(dr,cr));
 payload:=jsonb_build_object(person_key,person,'amount',amt,'payment_type',CASE WHEN is_open THEN kind ELSE 'advance' END,'ledger',posting,'account_id',CASE WHEN is_open THEN NULL ELSE cash END);
 entity:=gen_random_uuid(); op:=gen_random_uuid();
 r:=public.sync_khata_opening_advance(i,op,o,kind,entity,payload);
 IF r->>'status' IS DISTINCT FROM 'synced' THEN RAISE EXCEPTION 'TEST_KHATA_RECEIPT %',k; END IF;
 IF public.sync_khata_opening_advance(i,op,o,kind,entity,payload) IS DISTINCT FROM r THEN RAISE EXCEPTION 'TEST_KHATA_RETRY %',k; END IF;
 IF (SELECT count(*) FROM public.financial_transactions WHERE shop_id=s AND operation_id=op)<>1 OR (SELECT sum(l.debit_amount-l.credit_amount) FROM public.ledger_entries l JOIN public.financial_transactions t ON t.id=l.transaction_id WHERE t.shop_id=s AND t.operation_id=op) IS DISTINCT FROM 0::numeric THEN RAISE EXCEPTION 'TEST_KHATA_LEDGER %',k; END IF;
 IF is_open THEN
 BEGIN
 PERFORM public.sync_khata_opening_advance(i,gen_random_uuid(),o,kind,gen_random_uuid(),payload);
 RAISE EXCEPTION 'TEST_DUPLICATE_OPENING_ACCEPTED';
 EXCEPTION WHEN unique_violation THEN IF SQLERRM<>'SYNC_DUPLICATE_OPENING' THEN RAISE; END IF; END;
 END IF;
 END LOOP;
 IF (SELECT count(*) FROM public.customer_payments WHERE shop_id=s)<>3 OR (SELECT count(*) FROM public.painter_payments WHERE shop_id=s)<>3 OR (SELECT sum(debit_amount-credit_amount) FROM public.ledger_entries WHERE shop_id=s AND account_id=cash) IS DISTINCT FROM 2000::numeric THEN RAISE EXCEPTION 'TEST_FINAL_BALANCES'; END IF;
 BEGIN
 PERFORM public.sync_khata_opening_advance(i,gen_random_uuid(),o,'painter_payments',gen_random_uuid(),payload||jsonb_build_object('amount',3000));
 RAISE EXCEPTION 'TEST_INSUFFICIENT_ACCEPTED';
 EXCEPTION WHEN serialization_failure THEN IF SQLERRM<>'SYNC_INSUFFICIENT_FUNDS' THEN RAISE; END IF; END;
 BEGIN
 PERFORM public.sync_khata_opening_advance(i,gen_random_uuid(),o,'painter_payments',gen_random_uuid(),jsonb_set(payload,'{ledger,entries,0,painter_id}',to_jsonb(p2)));
 RAISE EXCEPTION 'TEST_WRONG_PERSON_ACCEPTED';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'SYNC_INVALID_LEDGER_PERSON' THEN RAISE; END IF; END;
 SET CONSTRAINTS ALL IMMEDIATE;
END $test$;
ROLLBACK;
