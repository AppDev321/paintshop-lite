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
 cust uuid:=gen_random_uuid(); rec uuid:=gen_random_uuid(); purchases uuid[]:=ARRAY[gen_random_uuid(),gen_random_uuid()]; paid bigint; k int; posting jsonb; recovery uuid:=gen_random_uuid(); payload jsonb; bad jsonb; receipt jsonb; cursor_before bigint;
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
 FOR k IN 1..2 LOOP
 paid:=CASE WHEN k=1 THEN 0 ELSE 4000 END;
 bill:=gen_random_uuid(); op:=gen_random_uuid();
 payload:=jsonb_build_object('bill_number','PC01-'||lpad(k::text,6,'0'),'business_date',dt-(2-k),'purchase_id',purchases[k],'customer_id',cust,'subtotal',10000,'discount',0,'total',10000,'paid',paid,
 'items',jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'product_name','Fixture paint','unit_name','piece','quantity_milli',1000,'sale_rate',10000,'total_amount',10000)),
 'payments','[]'::jsonb,'ledger',jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'business_date',dt-(2-k),'transaction_type','bill_sale','entries',jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'account_id',rec,'customer_id',cust,'debit_amount',10000,'credit_amount',0),jsonb_build_object('id',gen_random_uuid(),'account_id',sales,'debit_amount',0,'credit_amount',10000)))));
 IF paid>0 THEN
 payload:=jsonb_set(payload,'{payments}',jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'account_id',cash,'amount',paid)));
 payload:=jsonb_set(payload,'{ledger}',(payload->'ledger')||jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'business_date',dt-(2-k),'transaction_type','bill_payment','entries',jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'account_id',cash,'debit_amount',paid,'credit_amount',0),jsonb_build_object('id',gen_random_uuid(),'account_id',rec,'customer_id',cust,'debit_amount',0,'credit_amount',paid)))));
 END IF;
 BEGIN
 PERFORM public.sync_confirm_bill(inst,gen_random_uuid(),actor,gen_random_uuid(),payload-'customer_id');
 RAISE EXCEPTION 'TEST_ANONYMOUS_CREDIT_ACCEPTED';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'SYNC_CREDIT_REQUIRES_CUSTOMER' THEN RAISE; END IF; END;
 IF k=2 THEN
 BEGIN
 PERFORM public.sync_confirm_bill(inst,bad_op,actor,bad_bill,jsonb_set(payload||jsonb_build_object('paid',11000),'{payments,0,amount}','11000'::jsonb));
 RAISE EXCEPTION 'TEST_OVERPAYMENT_ACCEPTED';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'SYNC_PAYMENT_TOTAL_MISMATCH' THEN RAISE; END IF; END;
 IF EXISTS(SELECT 1 FROM public.bills WHERE id=bad_bill) OR EXISTS(SELECT 1 FROM public.change_log WHERE operation_id=bad_op) THEN RAISE EXCEPTION 'TEST_ROLLBACK'; END IF;
 END IF;
 receipt:=public.sync_confirm_bill(inst,op,actor,bill,payload);
 IF receipt->>'status' IS DISTINCT FROM 'synced' OR public.sync_confirm_bill(inst,op,actor,bill,payload) IS DISTINCT FROM receipt THEN RAISE EXCEPTION 'TEST_CREDIT_RECEIPT'; END IF;
 END LOOP;
 IF (SELECT sum(debit_amount-credit_amount) FROM public.ledger_entries WHERE shop_id=s AND account_id=rec AND customer_id=cust) IS DISTINCT FROM 16000::numeric THEN RAISE EXCEPTION 'TEST_CREDIT_BALANCE'; END IF;
 payload:=jsonb_build_object('customer_id',cust,'payment_type','recovery','amount',12000,'account_id',cash,'allocations',jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'purchase_id',purchases[1],'amount',10000),jsonb_build_object('id',gen_random_uuid(),'purchase_id',purchases[2],'amount',2000)),'ledger',jsonb_build_object('id',gen_random_uuid(),'business_date',dt,'transaction_type','customer_recovery','entries',jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'account_id',cash,'debit_amount',12000,'credit_amount',0),jsonb_build_object('id',gen_random_uuid(),'account_id',rec,'customer_id',cust,'debit_amount',0,'credit_amount',12000))));
 PERFORM public.sync_khata_settlement(inst,gen_random_uuid(),actor,'customer_payments',recovery,payload);
 IF (SELECT sum(debit_amount-credit_amount) FROM public.ledger_entries WHERE shop_id=s AND account_id=rec) IS DISTINCT FROM 4000::numeric OR (SELECT sum(debit_amount-credit_amount) FROM public.ledger_entries WHERE shop_id=s AND account_id=cash) IS DISTINCT FROM 16000::numeric OR (SELECT sum(amount) FROM public.customer_payment_allocations WHERE payment_id=recovery) IS DISTINCT FROM 12000::numeric OR (SELECT sum(debit_amount-credit_amount) FROM public.ledger_entries WHERE shop_id=s) IS DISTINCT FROM 0::numeric THEN RAISE EXCEPTION 'TEST_FINAL_BALANCES'; END IF;
 SET CONSTRAINTS ALL IMMEDIATE;
END $test$;
ROLLBACK;
