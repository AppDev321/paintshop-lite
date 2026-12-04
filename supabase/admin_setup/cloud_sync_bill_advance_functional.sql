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
 adv uuid:=gen_random_uuid(); ap uuid:=gen_random_uuid(); aa uuid:=gen_random_uuid(); cust uuid:=gen_random_uuid(); rec uuid:=gen_random_uuid(); purchases uuid[]:=ARRAY[gen_random_uuid(),gen_random_uuid()]; paid bigint; k int; posting jsonb; recovery uuid:=gen_random_uuid(); payload jsonb; bad jsonb; receipt jsonb; cursor_before bigint;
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
 INSERT INTO public.customers(id,shop_id,name,phone) VALUES(cust,s,'Fixture customer','03001234567');
 INSERT INTO public.accounts(id,shop_id,name,account_type,account_category,system_code) VALUES(rec,s,'Receivable','asset','system','customer_receivable');
 INSERT INTO public.accounts(id,shop_id,name,account_type,account_category,system_code) VALUES(adv,s,'Advance','liability','system','customer_advance');
 payload:=jsonb_build_object('customer_id',cust,'amount',6000,'payment_type','advance','account_id',cash,'ledger',jsonb_build_object('id',gen_random_uuid(),'transaction_type','customer_advance','business_date',dt,'entries',jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'account_id',cash,'debit_amount',6000,'credit_amount',0),jsonb_build_object('id',gen_random_uuid(),'account_id',adv,'customer_id',cust,'debit_amount',0,'credit_amount',6000))));
 PERFORM public.sync_khata_opening_advance(inst,gen_random_uuid(),actor,'customer_payments',gen_random_uuid(),payload);
 payload:=jsonb_build_object('bill_number','PC01-000001','business_date',dt,'purchase_id',purchases[1],'customer_id',cust,'subtotal',10000,'discount',0,'total',10000,'paid',7000,'advance_applied',5000,'advance_payment_id',ap,'advance_allocation_id',aa,
 'items',jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'product_name','Fixture paint','unit_name','piece','quantity_milli',1000,'sale_rate',10000,'total_amount',10000)),
 'payments',jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'account_id',cash,'amount',2000)),
 'ledger',jsonb_build_array(
 jsonb_build_object('id',gen_random_uuid(),'business_date',dt,'transaction_type','bill_sale','entries',jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'account_id',rec,'customer_id',cust,'debit_amount',10000,'credit_amount',0),jsonb_build_object('id',gen_random_uuid(),'account_id',sales,'debit_amount',0,'credit_amount',10000))),
 jsonb_build_object('id',gen_random_uuid(),'business_date',dt,'transaction_type','bill_payment','entries',jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'account_id',cash,'debit_amount',2000,'credit_amount',0),jsonb_build_object('id',gen_random_uuid(),'account_id',rec,'customer_id',cust,'debit_amount',0,'credit_amount',2000))),
 jsonb_build_object('id',gen_random_uuid(),'business_date',dt,'transaction_type','advance_offset','entries',jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'account_id',adv,'customer_id',cust,'debit_amount',5000,'credit_amount',0),jsonb_build_object('id',gen_random_uuid(),'account_id',rec,'customer_id',cust,'debit_amount',0,'credit_amount',5000)))));
 BEGIN
 PERFORM public.sync_confirm_bill(inst,bad_op,actor,bad_bill,payload||jsonb_build_object('advance_applied',7000,'paid',9000));
 RAISE EXCEPTION 'TEST_EXCESS_ADVANCE_ACCEPTED';
 EXCEPTION WHEN serialization_failure THEN IF SQLERRM<>'SYNC_ADVANCE_CONFLICT' THEN RAISE; END IF; END;
 BEGIN
 PERFORM public.sync_confirm_bill(inst,bad_op,actor,bad_bill,jsonb_set(payload,'{ledger}',(payload->'ledger')-2));
 RAISE EXCEPTION 'TEST_MISSING_OFFSET_ACCEPTED';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'SYNC_ADVANCE_LEDGER_COUNT' THEN RAISE; END IF; END;
 IF EXISTS(SELECT 1 FROM public.bills WHERE id=bad_bill) OR EXISTS(SELECT 1 FROM public.customer_payments WHERE id=ap) OR EXISTS(SELECT 1 FROM public.change_log WHERE operation_id=bad_op) THEN RAISE EXCEPTION 'TEST_ROLLBACK'; END IF;
 receipt:=public.sync_confirm_bill(inst,op,actor,bill,payload);
 SELECT last_cursor INTO cursor_before FROM public.shop_sync_cursors WHERE shop_id=s;
 IF receipt->>'status' IS DISTINCT FROM 'synced' OR public.sync_confirm_bill(inst,op,actor,bill,payload) IS DISTINCT FROM receipt OR (SELECT last_cursor FROM public.shop_sync_cursors WHERE shop_id=s) IS DISTINCT FROM cursor_before THEN RAISE EXCEPTION 'TEST_REPLAY'; END IF;
 IF (SELECT sum(credit_amount-debit_amount) FROM public.ledger_entries WHERE shop_id=s AND account_id=adv AND customer_id=cust) IS DISTINCT FROM 1000::numeric
 OR (SELECT sum(debit_amount-credit_amount) FROM public.ledger_entries WHERE shop_id=s AND account_id=rec AND customer_id=cust) IS DISTINCT FROM 3000::numeric
 OR (SELECT sum(debit_amount-credit_amount) FROM public.ledger_entries WHERE shop_id=s AND account_id=cash) IS DISTINCT FROM 8000::numeric
 OR NOT EXISTS(SELECT 1 FROM public.customer_payment_allocations WHERE id=aa AND payment_id=ap AND purchase_id=purchases[1] AND amount=5000)
 OR (SELECT sum(debit_amount-credit_amount) FROM public.ledger_entries WHERE shop_id=s) IS DISTINCT FROM 0::numeric THEN RAISE EXCEPTION 'TEST_ADVANCE_BALANCES'; END IF;
 SET CONSTRAINTS ALL IMMEDIATE;
END $test$;
ROLLBACK;
