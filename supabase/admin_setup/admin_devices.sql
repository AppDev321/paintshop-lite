-- Draft migration, after admin_lifetime_subscriptions. Deploy with updated licensing.
BEGIN;
GRANT SELECT (id,shop_id,device_name,device_code,platform,status,app_version,activated_at,last_seen_at,revoked_at) ON public.shop_devices TO authenticated;
CREATE POLICY admin_devices_read ON public.shop_devices FOR SELECT TO authenticated
USING ((SELECT public.admin_access()->>'status')='authorized');

CREATE FUNCTION private.manage_shop_access(p_shop uuid,p_status text,p_mode text,p_limit integer)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_old public.shops%ROWTYPE; v_new public.shops%ROWTYPE;
BEGIN
 IF auth.uid() IS NULL OR public.admin_access()->>'status' IS DISTINCT FROM 'authorized' THEN RAISE EXCEPTION 'Access denied'; END IF;
 IF p_status IS NULL OR p_status NOT IN ('active','suspended','inactive') OR p_mode IS NULL OR p_mode NOT IN ('offline_only','online_offline') OR p_limit IS NULL OR p_limit<1 OR (p_mode='offline_only' AND p_limit<>1) THEN RAISE EXCEPTION 'Invalid configuration'; END IF;
 SELECT * INTO v_old FROM public.shops WHERE id=p_shop FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Shop not found'; END IF;
 IF (SELECT count(*) FROM public.shop_devices WHERE shop_id=p_shop AND status='active')>p_limit THEN RAISE EXCEPTION 'Revoke excess devices first'; END IF;
 UPDATE public.shops SET status=p_status,connectivity_mode=p_mode,max_devices=p_limit WHERE id=p_shop RETURNING * INTO v_new;
 INSERT INTO public.audit_history(shop_id,admin_user_id,entity_type,entity_id,action,before_data,after_data)
 VALUES(p_shop,auth.uid(),'shop',p_shop,'access_changed',to_jsonb(v_old),to_jsonb(v_new));
END;
$$;
CREATE FUNCTION private.revoke_shop_device(p_device uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_shop uuid; v_old public.shop_devices%ROWTYPE;
BEGIN
 IF auth.uid() IS NULL OR public.admin_access()->>'status' IS DISTINCT FROM 'authorized' THEN RAISE EXCEPTION 'Access denied'; END IF;
 SELECT shop_id INTO v_shop FROM public.shop_devices WHERE id=p_device;
 IF NOT FOUND THEN RAISE EXCEPTION 'Device not found'; END IF;
 PERFORM 1 FROM public.shops WHERE id=v_shop FOR UPDATE;
 SELECT * INTO v_old FROM public.shop_devices WHERE id=p_device AND shop_id=v_shop FOR UPDATE;
 IF v_old.status='revoked' THEN RETURN; END IF;
 UPDATE public.shop_devices SET status='revoked',revoked_at=now() WHERE id=p_device;
 INSERT INTO public.audit_history(shop_id,admin_user_id,entity_type,entity_id,action,before_data,after_data)
 VALUES(v_shop,auth.uid(),'device',p_device,'revoked',jsonb_build_object('status',v_old.status),jsonb_build_object('status','revoked'));
END;
$$;
CREATE FUNCTION private.create_activation_code(p_shop uuid)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_shop public.shops%ROWTYPE; v_code text:=''; v_bytes bytea; v_id uuid; i integer; v_now timestamptz;
BEGIN
 IF auth.uid() IS NULL OR public.admin_access()->>'status' IS DISTINCT FROM 'authorized' THEN RAISE EXCEPTION 'Access denied'; END IF;
 SELECT * INTO v_shop FROM public.shops WHERE id=p_shop FOR UPDATE;
 IF NOT FOUND OR v_shop.status<>'active' THEN RAISE EXCEPTION 'Shop not active'; END IF;
 v_now:=clock_timestamp();
 IF NOT EXISTS(SELECT 1 FROM public.shop_subscriptions WHERE shop_id=p_shop AND status='active' AND starts_at<=v_now AND grace_period_days=7 AND (plan_type='lifetime' OR expires_at+interval '168 hours'>v_now)) THEN RAISE EXCEPTION 'Valid subscription required'; END IF;
 IF (SELECT count(*) FROM public.shop_devices WHERE shop_id=p_shop AND status='active')>= (CASE WHEN v_shop.connectivity_mode='offline_only' THEN 1 ELSE v_shop.max_devices END) THEN RAISE EXCEPTION 'Device limit reached'; END IF;
 -- 32-symbol alphabet; unbiased mapping from cryptographically secure UUID bytes.
 -- UUID v4 fixed version/variant bytes are excluded.
 v_bytes:=decode(replace(gen_random_uuid()::text,'-',''),'hex');
 FOR i IN 0..15 LOOP
   IF i NOT IN (6,8) AND length(v_code)<12 THEN
     v_code:=v_code||substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', (get_byte(v_bytes,i)%32)+1,1);
   END IF;
 END LOOP;
 -- Expire older unused codes; only the newest code remains usable.
 UPDATE public.device_activation_codes SET expires_at=v_now WHERE shop_id=p_shop AND used_at IS NULL AND expires_at>v_now;
 INSERT INTO public.device_activation_codes(shop_id,code_hash,expires_at)
 VALUES(p_shop,encode(sha256(convert_to(v_code,'UTF8')),'hex'),v_now+interval '24 hours') RETURNING id INTO v_id;
 INSERT INTO public.audit_history(shop_id,admin_user_id,entity_type,entity_id,action,after_data)
 VALUES(p_shop,auth.uid(),'activation_code',v_id,'issued',jsonb_build_object('expires_at',v_now+interval '24 hours'));
 RETURN v_code;
END;
$$;
REVOKE ALL ON FUNCTION private.manage_shop_access(uuid,text,text,integer),private.revoke_shop_device(uuid),private.create_activation_code(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION private.manage_shop_access(uuid,text,text,integer),private.revoke_shop_device(uuid),private.create_activation_code(uuid) TO authenticated;
CREATE FUNCTION public.admin_manage_shop_access(p_shop uuid,p_status text,p_mode text,p_limit integer)
RETURNS void LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$ SELECT private.manage_shop_access(p_shop,p_status,p_mode,p_limit); $$;
CREATE FUNCTION public.admin_revoke_shop_device(p_device uuid)
RETURNS void LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$ SELECT private.revoke_shop_device(p_device); $$;
CREATE FUNCTION public.admin_create_activation_code(p_shop uuid)
RETURNS text LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$ SELECT private.create_activation_code(p_shop); $$;
REVOKE ALL ON FUNCTION public.admin_manage_shop_access(uuid,text,text,integer),public.admin_revoke_shop_device(uuid),public.admin_create_activation_code(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.admin_manage_shop_access(uuid,text,text,integer),public.admin_revoke_shop_device(uuid),public.admin_create_activation_code(uuid) TO authenticated;
COMMIT;
