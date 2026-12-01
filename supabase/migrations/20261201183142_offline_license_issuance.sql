CREATE OR REPLACE FUNCTION public.issue_offline_license(
    p_admin_user_id uuid,
    p_device_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
    v_now timestamptz;
    v_shop_id uuid;
    v_shop public.shops%ROWTYPE;
    v_device public.shop_devices%ROWTYPE;
    v_subscription public.shop_subscriptions%ROWTYPE;
    v_previous_revision bigint;
BEGIN
    IF p_admin_user_id IS NULL OR p_device_id IS NULL THEN
        RETURN jsonb_build_object('error', 'INVALID_REQUEST');
    END IF;

    PERFORM 1 FROM public.super_admins
    WHERE user_id = p_admin_user_id AND is_active = true
    FOR SHARE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('error', 'ADMIN_REQUIRED');
    END IF;

    SELECT shop_id INTO v_shop_id
    FROM public.shop_devices WHERE id = p_device_id;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('error', 'DEVICE_NOT_FOUND');
    END IF;

    SELECT * INTO v_shop FROM public.shops
    WHERE id = v_shop_id FOR UPDATE;
    IF NOT FOUND OR v_shop.status <> 'active' THEN
        RETURN jsonb_build_object('error', 'SHOP_INACTIVE');
    END IF;
    IF v_shop.connectivity_mode <> 'offline_only' THEN
        RETURN jsonb_build_object('error', 'ONLINE_RENEWAL_REQUIRED');
    END IF;

    SELECT * INTO v_device FROM public.shop_devices
    WHERE id = p_device_id AND shop_id = v_shop.id
      AND status = 'active' FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('error', 'DEVICE_NOT_FOUND');
    END IF;

    v_now := clock_timestamp();
    SELECT * INTO v_subscription FROM public.shop_subscriptions
    WHERE shop_id = v_shop.id AND status = 'active'
      AND starts_at <= v_now AND grace_period_days = 7
      AND expires_at + interval '168 hours' > v_now
    ORDER BY expires_at DESC, id LIMIT 1 FOR SHARE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('error', 'SUBSCRIPTION_REQUIRED');
    END IF;

    v_previous_revision := v_device.license_revision;
    UPDATE public.shop_devices
    SET license_revision = license_revision + 1
    WHERE id = v_device.id RETURNING * INTO v_device;

    INSERT INTO public.audit_history (
        shop_id, device_id, admin_user_id, entity_type, entity_id,
        action, before_data, after_data
    ) VALUES (
        v_shop.id, v_device.id, p_admin_user_id, 'shop_device', v_device.id,
        'offline_license_grant',
        jsonb_build_object('revision', v_previous_revision),
        jsonb_build_object('revision', v_device.license_revision,
                           'subscription_id', v_subscription.id,
                           'expires_at', v_subscription.expires_at)
    );

    RETURN jsonb_build_object('grant', jsonb_build_object(
        'shop_id', v_shop.id,
        'device_id', v_device.id,
        'installation_id', v_device.installation_id,
        'connectivity_mode', v_shop.connectivity_mode,
        'revision', v_device.license_revision,
        'issued_at', v_now,
        'starts_at', v_subscription.starts_at,
        'expires_at', v_subscription.expires_at,
        'grace_period_days', 7
    ));
END;
$$;

REVOKE ALL ON FUNCTION public.issue_offline_license(uuid, uuid)
FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.issue_offline_license(uuid, uuid)
TO service_role;
