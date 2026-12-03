-- Phase 04.2b: initial owner and default account registration.
-- Requires authorization and operation foundation drafts.
-- This is NOT a full historical import or a restore endpoint.
BEGIN;
CREATE FUNCTION private.sync_bootstrap(
    p_installation_id uuid,p_operation_id uuid,p_owner_id uuid,
    p_owner_cash_id uuid,p_drawer_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
    v_device public.shop_devices%ROWTYPE;
    v_context jsonb;
    v_shop public.shops%ROWTYPE;
    v_owner public.workers%ROWTYPE;
    v_cash public.accounts%ROWTYPE;
    v_drawer public.accounts%ROWTYPE;
    v_response jsonb;
    v_cursor bigint;
BEGIN
    v_device := private.sync_device_context(p_installation_id);
    IF v_device.device_code <> 'PC01' THEN
        RAISE EXCEPTION 'SYNC_BOOTSTRAP_PRIMARY_REQUIRED' USING ERRCODE='42501';
    END IF;
    IF p_owner_id IS NULL OR p_owner_cash_id IS NULL OR p_drawer_id IS NULL
       OR p_owner_cash_id=p_drawer_id THEN
        RAISE EXCEPTION 'SYNC_INVALID_BOOTSTRAP' USING ERRCODE='22023';
    END IF;
    v_context := private.sync_begin_operation(p_installation_id,p_operation_id,
      'bootstrap_shop',v_device.shop_id,jsonb_build_object(
      'owner_id',p_owner_id,'owner_cash_id',p_owner_cash_id,'drawer_id',p_drawer_id));
    IF (v_context->>'replayed')::boolean THEN RETURN v_context->'response'; END IF;
    -- Never merge or overwrite an existing cloud business during bootstrap.
    IF EXISTS (SELECT 1 FROM public.workers WHERE shop_id=v_device.shop_id)
       OR EXISTS (SELECT 1 FROM public.accounts WHERE shop_id=v_device.shop_id)
       OR EXISTS (SELECT 1 FROM public.shop_settings WHERE shop_id=v_device.shop_id)
       OR EXISTS (SELECT 1 FROM public.change_log WHERE shop_id=v_device.shop_id)
       OR EXISTS (SELECT 1 FROM public.financial_transactions WHERE shop_id=v_device.shop_id)
       OR EXISTS (SELECT 1 FROM public.products WHERE shop_id=v_device.shop_id)
       OR EXISTS (SELECT 1 FROM public.customers WHERE shop_id=v_device.shop_id)
       OR EXISTS (SELECT 1 FROM public.painters WHERE shop_id=v_device.shop_id) THEN
        RAISE EXCEPTION 'SYNC_BOOTSTRAP_ALREADY_EXISTS' USING ERRCODE='23505';
    END IF;
    SELECT * INTO STRICT v_shop FROM public.shops WHERE id=v_device.shop_id;
    INSERT INTO public.workers(id,shop_id,name,phone,role)
      VALUES(p_owner_id,v_shop.id,v_shop.owner_name,v_shop.phone,'owner')
      RETURNING * INTO v_owner;
    INSERT INTO public.accounts(id,shop_id,name,account_type,account_category,worker_id)
      VALUES(p_owner_cash_id,v_shop.id,v_shop.owner_name||' Cash','asset','cash',p_owner_id)
      RETURNING * INTO v_cash;
    INSERT INTO public.accounts(id,shop_id,name,account_type,account_category)
      VALUES(p_drawer_id,v_shop.id,'Shop Drawer','asset','personal')
      RETURNING * INTO v_drawer;
    INSERT INTO public.shop_settings(shop_id) VALUES(v_shop.id);
    PERFORM private.sync_publish_change(v_shop.id,p_operation_id,'workers',v_owner.id,'upsert',to_jsonb(v_owner));
    PERFORM private.sync_publish_change(v_shop.id,p_operation_id,'accounts',v_cash.id,'upsert',to_jsonb(v_cash));
    v_cursor := private.sync_publish_change(v_shop.id,p_operation_id,'accounts',v_drawer.id,'upsert',to_jsonb(v_drawer));
    v_response := jsonb_build_object('operation_id',p_operation_id,'shop_id',v_shop.id,
       'owner_id',v_owner.id,'owner_cash_id',v_cash.id,'drawer_id',v_drawer.id,'last_cursor',v_cursor);
    PERFORM private.sync_finish_operation(v_shop.id,v_device.id,p_operation_id,v_context->>'request_hash',v_response);
    RETURN v_response;
END;
$$;
REVOKE ALL ON FUNCTION private.sync_bootstrap(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION private.sync_bootstrap(uuid,uuid,uuid,uuid,uuid) TO authenticated;
CREATE FUNCTION public.sync_bootstrap(p_installation_id uuid,p_operation_id uuid,
  p_owner_id uuid,p_owner_cash_id uuid,p_drawer_id uuid)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$
 SELECT private.sync_bootstrap(p_installation_id,p_operation_id,p_owner_id,p_owner_cash_id,p_drawer_id);
$$;
REVOKE ALL ON FUNCTION public.sync_bootstrap(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.sync_bootstrap(uuid,uuid,uuid,uuid,uuid) TO authenticated;
COMMIT;
