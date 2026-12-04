BEGIN;
DO $test$
DECLARE
 s uuid:=gen_random_uuid(); other uuid:=gen_random_uuid(); u uuid:=gen_random_uuid(); d uuid:=gen_random_uuid(); i uuid:=gen_random_uuid();
 o uuid:=gen_random_uuid(); c uuid:=gen_random_uuid(); drawer uuid:=gen_random_uuid(); outsider uuid:=gen_random_uuid();
 cust uuid:=gen_random_uuid(); painter uuid:=gen_random_uuid(); bad uuid:=gen_random_uuid();
 op uuid:=gen_random_uuid(); badop uuid:=gen_random_uuid(); r jsonb; p jsonb; cursor_before bigint;
BEGIN
 INSERT INTO auth.users(id,is_anonymous,role,aud) VALUES(u,true,'authenticated','authenticated');
 INSERT INTO public.shops(id,name,owner_name,phone,connectivity_mode) VALUES(s,'People fixture','Owner','03000000000','online_offline'),(other,'Other people','Other','03000000001','online_offline');
 INSERT INTO public.shop_devices(id,shop_id,auth_user_id,device_name,device_code,installation_id,platform) VALUES(d,s,u,'Fixture','PC01',i,'android');
 INSERT INTO public.shop_subscriptions(shop_id,starts_at,expires_at) VALUES(s,now()-interval '1 day',now()+interval '30 days');
 INSERT INTO public.workers(id,shop_id,name,role) VALUES(outsider,other,'Other owner','owner');
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated','is_anonymous',true)::text,true);
 PERFORM public.sync_bootstrap(i,gen_random_uuid(),o,c,drawer);
 p:=jsonb_build_object('name','Fixture customer','phone','+92 300-1234567','version',1);
 r:=public.sync_person(i,op,o,'create_customers',cust,p);
 IF r->>'status' IS DISTINCT FROM 'synced' OR NOT EXISTS(SELECT 1 FROM public.customers WHERE id=cust AND shop_id=s AND phone='03001234567') THEN RAISE EXCEPTION 'TEST_CUSTOMER_CREATE'; END IF;
 SELECT last_cursor INTO cursor_before FROM public.shop_sync_cursors WHERE shop_id=s;
 IF public.sync_person(i,op,o,'create_customers',cust,p) IS DISTINCT FROM r OR (SELECT last_cursor FROM public.shop_sync_cursors WHERE shop_id=s) IS DISTINCT FROM cursor_before THEN RAISE EXCEPTION 'TEST_REPLAY'; END IF;
 BEGIN
 PERFORM public.sync_person(i,badop,o,'create_customers',bad,jsonb_build_object('name','Duplicate customer','phone','03001234567','version',1));
 RAISE EXCEPTION 'TEST_DUPLICATE_ACCEPTED';
 EXCEPTION WHEN unique_violation THEN IF SQLERRM<>'SYNC_DUPLICATE_PERSON' THEN RAISE; END IF; END;
 IF EXISTS(SELECT 1 FROM public.customers WHERE id=bad) OR EXISTS(SELECT 1 FROM public.processed_operations WHERE operation_id=badop) THEN RAISE EXCEPTION 'TEST_ROLLBACK'; END IF;
 PERFORM public.sync_person(i,gen_random_uuid(),o,'edit_customers',cust,jsonb_build_object('name','Edited customer','phone','03001234568','version',2));
 IF NOT EXISTS(SELECT 1 FROM public.customers WHERE id=cust AND version=2 AND phone='03001234568' AND name='Edited customer') THEN RAISE EXCEPTION 'TEST_EDIT'; END IF;
 BEGIN
 PERFORM public.sync_person(i,gen_random_uuid(),o,'edit_customers',cust,jsonb_build_object('name','Stale','phone','03001234568','version',2));
 RAISE EXCEPTION 'TEST_STALE_ACCEPTED';
 EXCEPTION WHEN serialization_failure THEN IF SQLERRM<>'SYNC_VERSION_CONFLICT' THEN RAISE; END IF; END;
 PERFORM public.sync_person(i,gen_random_uuid(),o,'create_painters',painter,jsonb_build_object('name','Fixture painter','version',1));
 IF NOT EXISTS(SELECT 1 FROM public.painters WHERE id=painter AND phone IS NULL) THEN RAISE EXCEPTION 'TEST_PAINTER_CREATE'; END IF;
 BEGIN
 PERFORM public.sync_person(i,gen_random_uuid(),o,'create_painters',gen_random_uuid(),jsonb_build_object('name',' fixture PAINTER ','version',1));
 RAISE EXCEPTION 'TEST_DUPLICATE_PAINTER_ACCEPTED';
 EXCEPTION WHEN unique_violation THEN IF SQLERRM<>'SYNC_DUPLICATE_PERSON' THEN RAISE; END IF; END;
 PERFORM public.sync_person(i,gen_random_uuid(),o,'edit_painters',painter,jsonb_build_object('name','Edited painter','phone','03111234567','version',2));
 IF NOT EXISTS(SELECT 1 FROM public.painters WHERE id=painter AND version=2 AND name='Edited painter' AND phone='03111234567') THEN RAISE EXCEPTION 'TEST_PAINTER_EDIT'; END IF;
 BEGIN
 PERFORM public.sync_person(i,gen_random_uuid(),outsider,'edit_customers',cust,jsonb_build_object('name','Foreign','phone','03001234568','version',3));
 RAISE EXCEPTION 'TEST_FOREIGN_ACCEPTED';
 EXCEPTION WHEN insufficient_privilege THEN IF SQLERRM<>'SYNC_WORKER_REQUIRED' THEN RAISE; END IF; END;
 SET CONSTRAINTS ALL IMMEDIATE;
END $test$;
ROLLBACK;
