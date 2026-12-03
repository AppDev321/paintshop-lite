-- Phase 04.1: authorization and private sync primitives.
-- Draft only; generate a CLI migration and validate before deployment.
BEGIN;

-- Resolve identity from the authenticated JWT, never from a client shop ID.
-- Lock shop then device, matching admin access and licensing lock order.
CREATE FUNCTION private.sync_device_context(p_installation_id uuid)
RETURNS public.shop_devices
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
    v_user uuid := auth.uid();
    v_shop_id uuid;
    v_shop public.shops%ROWTYPE;
    v_device public.shop_devices%ROWTYPE;
BEGIN
    IF v_user IS NULL OR p_installation_id IS NULL OR
        NOT EXISTS (SELECT 1 FROM auth.users u
                    WHERE u.id=v_user AND u.is_anonymous=true) THEN
        RAISE EXCEPTION 'SYNC_INVALID_IDENTITY' USING ERRCODE='42501';
    END IF;
    SELECT d.shop_id INTO v_shop_id FROM public.shop_devices d
    WHERE d.auth_user_id=v_user AND d.installation_id=p_installation_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'SYNC_DEVICE_DENIED' USING ERRCODE='42501';
    END IF;
    SELECT * INTO v_shop FROM public.shops WHERE id=v_shop_id FOR SHARE;
    IF NOT FOUND OR v_shop.status <> 'active' THEN
        RAISE EXCEPTION 'SYNC_SHOP_INACTIVE' USING ERRCODE='42501';
    END IF;
    SELECT * INTO v_device FROM public.shop_devices
    WHERE shop_id=v_shop_id AND auth_user_id=v_user
      AND installation_id=p_installation_id AND status='active' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'SYNC_DEVICE_DENIED' USING ERRCODE='42501';
    END IF;
    IF v_shop.connectivity_mode <> 'online_offline' THEN
        RAISE EXCEPTION 'SYNC_OFFLINE_ONLY' USING ERRCODE='42501';
    END IF;
    -- Deliberately separate entitlement to read/sync from new financial writes.
    -- Expired subscriptions may have legitimate pre-expiry pending operations.
    RETURN v_device;
END;
$$;
REVOKE ALL ON FUNCTION private.sync_device_context(uuid) FROM PUBLIC, anon, authenticated;

-- Internal check for new writes. Historical pending operations need a separate
-- explicit policy and validated handlers; never bypass this with client dates.
CREATE FUNCTION private.sync_require_current_subscription(p_shop_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.shop_subscriptions
        WHERE shop_id=p_shop_id AND status='active'
          AND starts_at<=clock_timestamp() AND grace_period_days=7
          AND (plan_type='lifetime' OR expires_at+interval '168 hours'>clock_timestamp())
    ) THEN
        RAISE EXCEPTION 'SYNC_SUBSCRIPTION_REQUIRED' USING ERRCODE='42501';
    END IF;
END;
$$;
REVOKE ALL ON FUNCTION private.sync_require_current_subscription(uuid) FROM PUBLIC, anon, authenticated;

-- Private helper serializes cursor allocation per tenant. Call only inside
-- the same transaction as validated mutations and their change-log inserts.
CREATE FUNCTION private.sync_next_cursor(p_shop_id uuid)
RETURNS bigint LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE v_cursor bigint;
BEGIN
    INSERT INTO public.shop_sync_cursors(shop_id,last_cursor)
    VALUES(p_shop_id,1)
    ON CONFLICT(shop_id) DO UPDATE
      SET last_cursor=public.shop_sync_cursors.last_cursor+1
    RETURNING last_cursor INTO v_cursor;
    RETURN v_cursor;
END;
$$;
REVOKE ALL ON FUNCTION private.sync_next_cursor(uuid) FROM PUBLIC, anon, authenticated;

-- Minimal authenticated preflight: no records, arbitrary tenant IDs, or writes.
CREATE FUNCTION private.sync_access(p_installation_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_device public.shop_devices%ROWTYPE; v_current boolean; v_cursor bigint;
BEGIN
    v_device := private.sync_device_context(p_installation_id);
    SELECT EXISTS (
        SELECT 1 FROM public.shop_subscriptions
        WHERE shop_id=v_device.shop_id AND status='active'
          AND starts_at<=clock_timestamp() AND grace_period_days=7
          AND (plan_type='lifetime' OR expires_at+interval '168 hours'>clock_timestamp())
    ) INTO v_current;
    SELECT last_cursor INTO v_cursor FROM public.shop_sync_cursors WHERE shop_id=v_device.shop_id;
    RETURN jsonb_build_object('shop_id',v_device.shop_id,'device_id',v_device.id,
        'can_write_now',v_current,'last_cursor',coalesce(v_cursor,0));
END;
$$;
REVOKE ALL ON FUNCTION private.sync_access(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.sync_access(uuid) TO authenticated;

CREATE FUNCTION public.sync_access(p_installation_id uuid)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$
    SELECT private.sync_access(p_installation_id);
$$;
REVOKE ALL ON FUNCTION public.sync_access(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.sync_access(uuid) TO authenticated;

COMMIT;
