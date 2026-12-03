-- Device reactivation: preserve device identity, enforce capacity, audit admin action.
BEGIN;
CREATE FUNCTION private.reactivate_shop_device(p_device uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_shop public.shops%ROWTYPE; v_device public.shop_devices%ROWTYPE; v_shop_id uuid;
BEGIN
 IF auth.uid() IS NULL OR public.admin_access()->>'status' IS DISTINCT FROM 'authorized' THEN RAISE EXCEPTION 'Access denied'; END IF;
 SELECT shop_id INTO v_shop_id FROM public.shop_devices WHERE id=p_device;
 IF NOT FOUND THEN RAISE EXCEPTION 'Device not found'; END IF;
 SELECT * INTO v_shop FROM public.shops WHERE id=v_shop_id FOR UPDATE;
 IF NOT FOUND OR v_shop.status <> 'active' THEN RAISE EXCEPTION 'Shop not active'; END IF;
 SELECT * INTO v_device FROM public.shop_devices WHERE id=p_device AND shop_id=v_shop_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Device not found'; END IF;
 IF v_device.status='active' THEN RETURN; END IF;
 IF (SELECT count(*) FROM public.shop_devices WHERE shop_id=v_shop_id AND status='active') >= (CASE WHEN v_shop.connectivity_mode='offline_only' THEN 1 ELSE v_shop.max_devices END) THEN RAISE EXCEPTION 'Device limit reached'; END IF;
 UPDATE public.shop_devices SET status='active',revoked_at=NULL WHERE id=p_device;
 INSERT INTO public.audit_history(shop_id,admin_user_id,entity_type,entity_id,action,before_data,after_data)
 VALUES(v_shop_id,auth.uid(),'device',p_device,'reactivated',jsonb_build_object('status',v_device.status),jsonb_build_object('status','active'));
END;
$$;
REVOKE ALL ON FUNCTION private.reactivate_shop_device(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION private.reactivate_shop_device(uuid) TO authenticated;
CREATE FUNCTION public.admin_reactivate_shop_device(p_device uuid)
RETURNS void LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$ SELECT private.reactivate_shop_device(p_device); $$;
REVOKE ALL ON FUNCTION public.admin_reactivate_shop_device(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.admin_reactivate_shop_device(uuid) TO authenticated;
COMMIT;
