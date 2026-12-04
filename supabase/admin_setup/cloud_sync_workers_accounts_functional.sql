BEGIN;
DO $test$
DECLARE
 s uuid:=gen_random_uuid(); u uuid:=gen_random_uuid(); d uuid:=gen_random_uuid(); i uuid:=gen_random_uuid();
 o uuid:=gen_random_uuid(); c uuid:=gen_random_uuid(); drawer uuid:=gen_random_uuid();
 w uuid:=gen_random_uuid(); wc uuid:=gen_random_uuid(); a uuid:=gen_random_uuid(); eq uuid:=gen_random_uuid();
 op uuid:=gen_random_uuid(); p jsonb; r jsonb; dt date:=(now() AT TIME ZONE 'Asia/Karachi')::date;
BEGIN
 INSERT INTO auth.users(id,is_anonymous,role,aud) VALUES(u,true,'authenticated','authenticated');
 INSERT INTO public.shops(id,name,owner_name,phone,connectivity_mode) VALUES(s,'Worker fixture','Owner','03000000000','online_offline');
 INSERT INTO public.shop_devices(id,shop_id,auth_user_id,device_name,device_code,installation_id,platform) VALUES(d,s,u,'Fixture','PC01',i,'android');
 INSERT INTO public.shop_subscriptions(shop_id,starts_at,expires_at) VALUES(s,now()-interval '1 day',now()+interval '30 days');
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated','is_anonymous',true)::text,true);
 PERFORM public.sync_bootstrap(i,gen_random_uuid(),o,c,drawer);
 p:=jsonb_build_object('id',w,'name','Fixture worker','role','worker','status','active','cash_account',jsonb_build_object('id',wc,'worker_id',w));
 r:=public.sync_worker_account(i,op,o,'create_worker',w,p);
 IF r->>'status' IS DISTINCT FROM 'synced' OR NOT EXISTS(SELECT 1 FROM public.accounts WHERE id=wc AND shop_id=s AND worker_id=w) THEN RAISE EXCEPTION 'TEST_WORKER_CREATE'; END IF;
 IF public.sync_worker_account(i,op,o,'create_worker',w,p) IS DISTINCT FROM r THEN RAISE EXCEPTION 'TEST_WORKER_RETRY'; END IF;
 PERFORM public.sync_worker_account(i,gen_random_uuid(),o,'edit_worker',w,jsonb_build_object('name','Renamed worker','version',2));
 IF NOT EXISTS(SELECT 1 FROM public.accounts WHERE id=wc AND name='Renamed worker Cash') THEN RAISE EXCEPTION 'TEST_WORKER_RENAME'; END IF;
 BEGIN
 PERFORM public.sync_worker_account(i,gen_random_uuid(),o,'edit_worker',w,jsonb_build_object('name','Stale','version',2));
 RAISE EXCEPTION 'TEST_STALE_ACCEPTED';
 EXCEPTION WHEN serialization_failure THEN IF SQLERRM<>'SYNC_VERSION_CONFLICT' THEN RAISE; END IF; END;
 BEGIN
 PERFORM public.sync_worker_account(i,gen_random_uuid(),w,'edit_worker',w,jsonb_build_object('name','Unauthorized','version',3));
 RAISE EXCEPTION 'TEST_NON_OWNER_ACCEPTED';
 EXCEPTION WHEN insufficient_privilege THEN IF SQLERRM<>'SYNC_OWNER_REQUIRED' THEN RAISE; END IF; END;
 PERFORM public.sync_worker_account(i,gen_random_uuid(),o,'worker_status',w,jsonb_build_object('status','inactive','version',3));
 IF EXISTS(SELECT 1 FROM public.accounts WHERE id=wc AND is_active) THEN RAISE EXCEPTION 'TEST_DEACTIVATION'; END IF;
 PERFORM public.sync_worker_account(i,gen_random_uuid(),o,'worker_status',w,jsonb_build_object('status','active','version',4));
 IF NOT EXISTS(SELECT 1 FROM public.accounts WHERE id=wc AND is_active) THEN RAISE EXCEPTION 'TEST_REACTIVATION'; END IF;
 p:=jsonb_build_object('id',a,'name','Fixture bank','category','bank','opening',5000,'ledger',jsonb_build_object('id',gen_random_uuid(),'transaction_type','account_opening','business_date',dt,'entries',jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'account_id',a,'debit_amount',5000,'credit_amount',0),jsonb_build_object('id',gen_random_uuid(),'account_id',eq,'debit_amount',0,'credit_amount',5000))));
 op:=gen_random_uuid();
 r:=public.sync_worker_account(i,op,o,'create_account',a,p);
 IF r->>'status' IS DISTINCT FROM 'synced' OR (SELECT sum(debit_amount-credit_amount) FROM public.ledger_entries WHERE shop_id=s AND account_id=a) IS DISTINCT FROM 5000::numeric OR (SELECT sum(debit_amount-credit_amount) FROM public.ledger_entries WHERE shop_id=s) IS DISTINCT FROM 0::numeric THEN RAISE EXCEPTION 'TEST_OPENING_BALANCE'; END IF;
 IF public.sync_worker_account(i,op,o,'create_account',a,p) IS DISTINCT FROM r THEN RAISE EXCEPTION 'TEST_ACCOUNT_RETRY'; END IF;
 BEGIN
 PERFORM public.sync_worker_account(i,gen_random_uuid(),o,'archive_account',a,jsonb_build_object('id',a,'version',2,'is_active',false));
 RAISE EXCEPTION 'TEST_NONZERO_ARCHIVE_ACCEPTED';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'SYNC_NONZERO_BALANCE' THEN RAISE; END IF; END;
 PERFORM public.sync_worker_account(i,gen_random_uuid(),o,'rename_account',a,jsonb_build_object('id',a,'version',2,'name','Renamed bank'));
 IF NOT EXISTS(SELECT 1 FROM public.accounts WHERE id=a AND name='Renamed bank' AND version=2) THEN RAISE EXCEPTION 'TEST_ACCOUNT_RENAME'; END IF;
 SET CONSTRAINTS ALL IMMEDIATE;
END $test$;
ROLLBACK;
