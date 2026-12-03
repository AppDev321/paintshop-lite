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
 payload jsonb; bad jsonb; receipt jsonb; cursor_before bigint;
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
 -- Reject a duplicate debit posting before any valid sale is committed.
 bad:=jsonb_set(payload,'{ledger,1,entries,0,account_id}',to_jsonb(cash));
 BEGIN
  PERFORM public.sync_confirm_bill(inst,bad_op,actor,bad_bill,bad);
  RAISE EXCEPTION 'TEST_FAILURE: duplicate debit accepted';
 EXCEPTION WHEN OTHERS THEN
  IF SQLERRM <> 'SYNC_LEDGER_PAYMENT_MULTISET_MISMATCH' THEN RAISE; END IF;
 END;
 IF EXISTS(SELECT 1 FROM public.bills WHERE id=bad_bill)
 OR EXISTS(SELECT 1 FROM public.processed_operations WHERE operation_id=bad_op)
 OR EXISTS(SELECT 1 FROM public.change_log WHERE operation_id=bad_op)
 THEN RAISE EXCEPTION 'TEST_FAILURE: rejected operation left records'; END IF;
 RAISE NOTICE 'PASS: duplicate payment posting rejected atomically';
 receipt:=public.sync_confirm_bill(inst,op,actor,bill,payload);
 IF receipt->>'status' IS DISTINCT FROM 'synced' THEN RAISE EXCEPTION 'TEST_FAILURE: receipt'; END IF;
 IF (SELECT count(*) FROM public.bills WHERE shop_id=s AND id=bill)<>1
 OR (SELECT count(*) FROM public.bill_payments WHERE shop_id=s AND bill_id=bill)<>2
 OR (SELECT count(*) FROM public.financial_transactions WHERE shop_id=s AND operation_id=op)<>2
 OR (SELECT sum(debit_amount) FROM public.ledger_entries WHERE shop_id=s) IS DISTINCT FROM 10000::numeric
 OR (SELECT sum(credit_amount) FROM public.ledger_entries WHERE shop_id=s) IS DISTINCT FROM 10000::numeric
 THEN RAISE EXCEPTION 'TEST_FAILURE: financial records'; END IF;
 SET CONSTRAINTS ALL IMMEDIATE;
 RAISE NOTICE 'PASS: valid split-payment sale and ledger';
 SELECT last_cursor INTO cursor_before FROM public.shop_sync_cursors WHERE shop_id=s;
 IF public.sync_confirm_bill(inst,op,actor,bill,payload) IS DISTINCT FROM receipt
 OR (SELECT count(*) FROM public.processed_operations WHERE shop_id=s AND operation_id=op)<>1
 OR (SELECT last_cursor FROM public.shop_sync_cursors WHERE shop_id=s) IS DISTINCT FROM cursor_before
 THEN RAISE EXCEPTION 'TEST_FAILURE: exact retry'; END IF;
 RAISE NOTICE 'PASS: exact retry without duplicate changes';
 BEGIN
  PERFORM public.sync_confirm_bill(inst,op,outsider,bill,payload);
  RAISE EXCEPTION 'TEST_FAILURE: actor changed on retry';
 EXCEPTION WHEN unique_violation THEN
  IF SQLERRM <> 'SYNC_OPERATION_ID_REUSED' THEN RAISE; END IF;
 END;
 BEGIN
  PERFORM public.sync_confirm_bill(inst,gen_random_uuid(),outsider,gen_random_uuid(),payload);
  RAISE EXCEPTION 'TEST_FAILURE: foreign actor accepted';
 EXCEPTION WHEN insufficient_privilege THEN
  IF SQLERRM <> 'SYNC_WORKER_REQUIRED' THEN RAISE; END IF;
 END;
 RAISE NOTICE 'PASS: actor replay and cross-shop rejection';
 UPDATE public.shops SET connectivity_mode='offline_only' WHERE id=s;
 BEGIN
  PERFORM public.sync_confirm_bill(inst,gen_random_uuid(),actor,gen_random_uuid(),payload);
  RAISE EXCEPTION 'TEST_FAILURE: offline-only upload accepted';
 EXCEPTION WHEN insufficient_privilege THEN
  IF SQLERRM <> 'SYNC_OFFLINE_ONLY' THEN RAISE; END IF;
 END;
 RAISE NOTICE 'PASS: offline-only rejection';
END
$test$;
