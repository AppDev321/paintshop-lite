BEGIN;
DO $test$
DECLARE
 s uuid:=gen_random_uuid(); other uuid:=gen_random_uuid(); u uuid:=gen_random_uuid(); d uuid:=gen_random_uuid(); i uuid:=gen_random_uuid();
 o uuid:=gen_random_uuid(); outsider uuid:=gen_random_uuid(); c uuid:=gen_random_uuid(); drawer uuid:=gen_random_uuid();
 parent uuid:=gen_random_uuid(); v1 uuid:=gen_random_uuid(); v2 uuid:=gen_random_uuid(); unit uuid:=gen_random_uuid(); brand uuid:=gen_random_uuid(); cat uuid:=gen_random_uuid(); bad_unit uuid:=gen_random_uuid();
 op uuid:=gen_random_uuid(); bad_op uuid:=gen_random_uuid(); p jsonb; p2 jsonb; bad jsonb; r jsonb; cursor_before bigint;
BEGIN
 INSERT INTO auth.users(id,is_anonymous,role,aud) VALUES(u,true,'authenticated','authenticated');
 INSERT INTO public.shops(id,name,owner_name,phone,connectivity_mode) VALUES(s,'Catalogue fixture','Owner','03000000000','online_offline'),(other,'Other catalogue','Other','03000000001','online_offline');
 INSERT INTO public.shop_devices(id,shop_id,auth_user_id,device_name,device_code,installation_id,platform) VALUES(d,s,u,'Fixture','PC01',i,'android');
 INSERT INTO public.shop_subscriptions(shop_id,starts_at,expires_at) VALUES(s,now()-interval '1 day',now()+interval '30 days');
 INSERT INTO public.workers(id,shop_id,name,role) VALUES(outsider,other,'Other owner','owner');
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated','is_anonymous',true)::text,true);
 PERFORM public.sync_bootstrap(i,gen_random_uuid(),o,c,drawer);
 p:=jsonb_build_object('id',v1,'product_id',parent,'unit_id',unit,'unit','Piece','brand_id',brand,'brand','Fixture brand','category_id',cat,'category','Paint','name','Fixture paint','size','1 L','color','White','grade','','sale_rate',null,'version',1,'is_active',true);
 r:=public.sync_product(i,op,o,'create_product',v1,p);
 IF r->>'status' IS DISTINCT FROM 'synced' OR NOT EXISTS(SELECT 1 FROM public.product_variants WHERE id=v1 AND shop_id=s AND sale_rate IS NULL) THEN RAISE EXCEPTION 'TEST_NULL_RATE'; END IF;
 SELECT last_cursor INTO cursor_before FROM public.shop_sync_cursors WHERE shop_id=s;
 IF public.sync_product(i,op,o,'create_product',v1,p) IS DISTINCT FROM r OR (SELECT last_cursor FROM public.shop_sync_cursors WHERE shop_id=s) IS DISTINCT FROM cursor_before THEN RAISE EXCEPTION 'TEST_REPLAY'; END IF;
 p2:=p||jsonb_build_object('id',v2,'size','4 L','sale_rate',120000);
 PERFORM public.sync_product(i,gen_random_uuid(),o,'create_product',v2,p2);
 IF (SELECT count(*) FROM public.products WHERE shop_id=s)<>1 OR (SELECT count(*) FROM public.product_variants WHERE shop_id=s)<>2 OR (SELECT count(*) FROM public.product_units WHERE shop_id=s)<>1 OR (SELECT count(*) FROM public.product_brands WHERE shop_id=s)<>1 OR (SELECT count(*) FROM public.product_categories WHERE shop_id=s)<>1 THEN RAISE EXCEPTION 'TEST_SHARED_PARENT_LOOKUPS'; END IF;
 BEGIN
  bad:=p||jsonb_build_object('id',gen_random_uuid());
  PERFORM public.sync_product(i,bad_op,o,'create_product',(bad->>'id')::uuid,bad);
  RAISE EXCEPTION 'TEST_DUPLICATE_VARIANT_ACCEPTED';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 IF EXISTS(SELECT 1 FROM public.processed_operations WHERE shop_id=s AND operation_id=bad_op) OR EXISTS(SELECT 1 FROM public.change_log WHERE shop_id=s AND operation_id=bad_op) THEN RAISE EXCEPTION 'TEST_DUPLICATE_ROLLBACK'; END IF;
 BEGIN
  bad:=p||jsonb_build_object('id',gen_random_uuid(),'unit_id',bad_unit,'size','20 L');
  PERFORM public.sync_product(i,gen_random_uuid(),o,'create_product',(bad->>'id')::uuid,bad);
  RAISE EXCEPTION 'TEST_DUPLICATE_LOOKUP_ACCEPTED';
 EXCEPTION WHEN serialization_failure THEN IF SQLERRM<>'SYNC_LOOKUP_NAME_CONFLICT' THEN RAISE; END IF; END;
 IF EXISTS(SELECT 1 FROM public.product_units WHERE id=bad_unit) THEN RAISE EXCEPTION 'TEST_LOOKUP_ROLLBACK'; END IF;
 p:=p||jsonb_build_object('version',2,'sale_rate',35000,'is_active',false);
 PERFORM public.sync_product(i,gen_random_uuid(),o,'edit_product',v1,p);
 IF NOT EXISTS(SELECT 1 FROM public.product_variants WHERE id=v1 AND version=2 AND sale_rate=35000 AND NOT is_active) THEN RAISE EXCEPTION 'TEST_EDIT'; END IF;
 BEGIN
  PERFORM public.sync_product(i,gen_random_uuid(),o,'edit_product',v1,p);
  RAISE EXCEPTION 'TEST_STALE_ACCEPTED';
 EXCEPTION WHEN serialization_failure THEN IF SQLERRM<>'SYNC_VERSION_CONFLICT' THEN RAISE; END IF; END;
 BEGIN
  PERFORM public.sync_product(i,gen_random_uuid(),outsider,'edit_product',v1,p||jsonb_build_object('version',3));
  RAISE EXCEPTION 'TEST_FOREIGN_ACTOR_ACCEPTED';
 EXCEPTION WHEN insufficient_privilege THEN IF SQLERRM<>'SYNC_WORKER_REQUIRED' THEN RAISE; END IF; END;
 SET CONSTRAINTS ALL IMMEDIATE;
END $test$;
ROLLBACK;
