BEGIN;
DO $test$
DECLARE
 s uuid:=gen_random_uuid(); u uuid:=gen_random_uuid(); d uuid:=gen_random_uuid(); i uuid:=gen_random_uuid(); o uuid:=gen_random_uuid(); c uuid:=gen_random_uuid(); drawer uuid:=gen_random_uuid(); op uuid:=gen_random_uuid(); r jsonb;
BEGIN
 INSERT INTO auth.users(id,is_anonymous,role,aud) VALUES(u,true,'authenticated','authenticated');
 INSERT INTO public.shops(id,name,owner_name,phone,connectivity_mode) VALUES(s,'Fixture bootstrap','Fixture owner','03000000000','online_offline');
 INSERT INTO public.shop_settings(shop_id,bill_footer) VALUES(s,'Preserve existing settings');
 INSERT INTO public.shop_devices(id,shop_id,auth_user_id,device_name,device_code,installation_id,platform) VALUES(d,s,u,'Fixture','PC01',i,'android');
 INSERT INTO public.shop_subscriptions(shop_id,starts_at,expires_at) VALUES(s,now()-interval '1 day',now()+interval '30 days');
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated','is_anonymous',true)::text,true);
 r:=public.sync_bootstrap(i,op,o,c,drawer);
 IF r->>'owner_id' IS DISTINCT FROM o::text OR (SELECT count(*) FROM public.workers WHERE shop_id=s)<>1 OR (SELECT count(*) FROM public.accounts WHERE shop_id=s)<>2 OR (SELECT bill_footer FROM public.shop_settings WHERE shop_id=s) IS DISTINCT FROM 'Preserve existing settings' THEN RAISE EXCEPTION 'BOOTSTRAP_FIXTURE_FAILED'; END IF;
 IF public.sync_bootstrap(i,op,o,c,drawer) IS DISTINCT FROM r THEN RAISE EXCEPTION 'BOOTSTRAP_RETRY_FAILED'; END IF;
 BEGIN
 PERFORM public.sync_bootstrap(i,gen_random_uuid(),gen_random_uuid(),gen_random_uuid(),gen_random_uuid());
 RAISE EXCEPTION 'BOOTSTRAP_DUPLICATE_ACCEPTED';
 EXCEPTION WHEN unique_violation THEN IF SQLERRM <> 'SYNC_BOOTSTRAP_ALREADY_EXISTS' THEN RAISE; END IF; END;
END $test$;
ROLLBACK;
