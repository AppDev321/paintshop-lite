BEGIN;
-- Synthetic fixtures only. Run on disposable database inside an outer transaction.
-- No BEGIN/COMMIT here: the runner owns the transaction.
DO $test$
DECLARE
 s uuid:=gen_random_uuid(); other uuid:=gen_random_uuid();
 u uuid:=gen_random_uuid(); dev uuid:=gen_random_uuid(); inst uuid:=gen_random_uuid();
 actor uuid:=gen_random_uuid(); outsider uuid:=gen_random_uuid();
 cash uuid:=gen_random_uuid(); bank uuid:=gen_random_uuid(); sales uuid:=gen_random_uuid();
 bill uuid:=gen_random_uuid(); op uuid:=gen_random_uuid();
 bad_bill uuid:=gen_random_uuid(); bad_op uuid:=gen_random_uuid();
 dt date:=(now() AT TIME ZONE 'Asia/Karachi')::date;
 painters uuid[]:=ARRAY[gen_random_uuid(),gen_random_uuid(),gen_random_uuid()]; commissions uuid[]:=ARRAY[gen_random_uuid(),gen_random_uuid(),gen_random_uuid()]; expense uuid:=gen_random_uuid(); payable uuid:=gen_random_uuid(); k int; amt bigint; posting jsonb; settlement uuid:=gen_random_uuid(); payload jsonb; bad jsonb; receipt jsonb; cursor_before bigint;
BEGIN
 INSERT INTO auth.users(id,is_anonymous,role,aud) VALUES(u,true,'authenticated','authenticated');
 INSERT INTO public.shops(id,name,owner_name,phone,connectivity_mode)
 VALUES(s,'Synthetic sync test','Fixture','03000000000','online_offline'),
       (other,'Synthetic other shop','Fixture','03000000001','offline_only');
 INSERT INTO public.shop_devices(id,shop_id,auth_user_id,device_name,device_code,installation_id,platform)
 VALUES(dev,s,u,'Fixture','PC01',inst,'android');
 INSERT INTO public.shop_subscriptions(shop_id,starts_at,expires_at)
 VALUES(s,now()-interval '1 day',now()+interval '30 days');
 INSERT INTO public.workers(id,shop_id,name,role)
 VALUES(actor,s,'Fixture owner','owner'),(outsider,other,'Other owner','owner');
 INSERT INTO public.accounts(id,shop_id,name,account_type,account_category,system_code)
 VALUES(cash,s,'Fixture cash','asset','cash',null),
       (bank,s,'Fixture bank','asset','bank',null),
       (sales,s,'Fixture sales','income','system','sales');
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated','is_anonymous',true)::text,true);
 payload:=jsonb_build_object(
 'bill_number','PC01-000001','business_date',dt,'purchase_id',gen_random_uuid(),
 'subtotal',10000,'discount',0,'total',10000,'paid',10000,
 'items',jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'product_name','Fixture paint','unit_name','piece','quantity_milli',1000,'sale_rate',10000,'total_amount',10000)),
 'payments',jsonb_build_array(
 jsonb_build_object('id',gen_random_uuid(),'account_id',cash,'amount',5000),
 jsonb_build_object('id',gen_random_uuid(),'account_id',bank,'amount',5000)),
 'ledger',jsonb_build_array(
 jsonb_build_object('id',gen_random_uuid(),'business_date',dt,'transaction_type','bill_sale','entries',jsonb_build_array(
 jsonb_build_object('id',gen_random_uuid(),'account_id',cash,'debit_amount',5000,'credit_amount',0),
 jsonb_build_object('id',gen_random_uuid(),'account_id',sales,'debit_amount',0,'credit_amount',5000))),
 jsonb_build_object('id',gen_random_uuid(),'business_date',dt,'transaction_type','bill_sale','entries',jsonb_build_array(
 jsonb_build_object('id',gen_random_uuid(),'account_id',bank,'debit_amount',5000,'credit_amount',0),
 jsonb_build_object('id',gen_random_uuid(),'account_id',sales,'debit_amount',0,'credit_amount',5000)))),
 'recoveries','[]'::jsonb,'commissions','[]'::jsonb,'advance_applied',0,'old_recovery',0);
 INSERT INTO public.accounts(id,shop_id,name,account_type,account_category,system_code) VALUES(expense,s,'Commission','expense','system','painter_commission'),(payable,s,'Payable','liability','system','painter_payable');
 FOR k IN 1..3 LOOP
 INSERT INTO public.painters(id,shop_id,name) VALUES(painters[k],s,'Fixture painter '||k);
 amt:=CASE k WHEN 1 THEN 2000 WHEN 2 THEN 1000 ELSE 0 END;
 payload:=jsonb_set(payload,'{commissions}',(payload->'commissions')||jsonb_build_array(jsonb_build_object('id',commissions[k],'bill_painter_id',gen_random_uuid(),'painter_id',painters[k],'purchase_id',payload->>'purchase_id','amount',amt)));
 IF amt>0 THEN
 posting:=jsonb_build_object('id',gen_random_uuid(),'business_date',dt,'transaction_type','painter_commission','entries',jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'account_id',expense,'debit_amount',amt,'credit_amount',0),jsonb_build_object('id',gen_random_uuid(),'account_id',payable,'painter_id',painters[k],'debit_amount',0,'credit_amount',amt)));
 payload:=jsonb_set(payload,'{ledger}',(payload->'ledger')||jsonb_build_array(posting));
 END IF;
 END LOOP;
 BEGIN
 PERFORM public.sync_confirm_bill(inst,bad_op,actor,bad_bill,jsonb_set(payload,'{ledger}',(payload->'ledger')-3));
 RAISE EXCEPTION 'TEST_MISSING_COMMISSION_ACCEPTED';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'SYNC_COMMISSION_MULTISET_MISMATCH' THEN RAISE; END IF; END;
 IF EXISTS(SELECT 1 FROM public.bills WHERE id=bad_bill) OR EXISTS(SELECT 1 FROM public.change_log WHERE operation_id=bad_op) THEN RAISE EXCEPTION 'TEST_ROLLBACK'; END IF;
 BEGIN
 PERFORM public.sync_confirm_bill(inst,gen_random_uuid(),actor,gen_random_uuid(),jsonb_set(payload,'{commissions,0,amount}','2500'::jsonb));
 RAISE EXCEPTION 'TEST_WRONG_AMOUNT_ACCEPTED';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'SYNC_INVALID_COMMISSION_LEDGER' THEN RAISE; END IF; END;
 BEGIN
 posting:=jsonb_set(payload->'ledger'->2,'{id}',to_jsonb(gen_random_uuid()));
 posting:=jsonb_set(posting,'{entries,0,id}',to_jsonb(gen_random_uuid()));
 posting:=jsonb_set(posting,'{entries,1,id}',to_jsonb(gen_random_uuid()));
 PERFORM public.sync_confirm_bill(inst,gen_random_uuid(),actor,gen_random_uuid(),jsonb_set(payload,'{ledger}',(payload->'ledger')||jsonb_build_array(posting)));
 RAISE EXCEPTION 'TEST_DUPLICATE_COMMISSION_ACCEPTED';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'SYNC_COMMISSION_MULTISET_MISMATCH' THEN RAISE; END IF; END;
 receipt:=public.sync_confirm_bill(inst,op,actor,bill,payload);
 IF receipt->>'status' IS DISTINCT FROM 'synced' OR public.sync_confirm_bill(inst,op,actor,bill,payload) IS DISTINCT FROM receipt THEN RAISE EXCEPTION 'TEST_REPLAY'; END IF;
 IF (SELECT count(*) FROM public.painter_commissions WHERE shop_id=s)<>3 OR (SELECT sum(amount) FROM public.painter_commissions WHERE shop_id=s) IS DISTINCT FROM 3000::numeric OR (SELECT sum(credit_amount-debit_amount) FROM public.ledger_entries WHERE shop_id=s AND account_id=payable) IS DISTINCT FROM 3000::numeric THEN RAISE EXCEPTION 'TEST_COMMISSION_TOTAL'; END IF;
 payload:=jsonb_build_object('painter_id',painters[1],'payment_type','payment','amount',1500,'account_id',cash,'allocations',jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'commission_id',commissions[1],'amount',1500)),'ledger',jsonb_build_object('id',gen_random_uuid(),'business_date',dt,'transaction_type','painter_payment','entries',jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'account_id',payable,'painter_id',painters[1],'debit_amount',1500,'credit_amount',0),jsonb_build_object('id',gen_random_uuid(),'account_id',cash,'debit_amount',0,'credit_amount',1500))));
 PERFORM public.sync_khata_settlement(inst,gen_random_uuid(),actor,'painter_payments',settlement,payload);
 IF (SELECT sum(credit_amount-debit_amount) FROM public.ledger_entries WHERE shop_id=s AND account_id=payable AND painter_id=painters[1]) IS DISTINCT FROM 500::numeric OR (SELECT sum(amount) FROM public.painter_payment_allocations WHERE payment_id=settlement) IS DISTINCT FROM 1500::numeric OR (SELECT sum(debit_amount-credit_amount) FROM public.ledger_entries WHERE shop_id=s) IS DISTINCT FROM 0::numeric THEN RAISE EXCEPTION 'TEST_FINAL_BALANCE'; END IF;
 SET CONSTRAINTS ALL IMMEDIATE;
END $test$;
ROLLBACK;
