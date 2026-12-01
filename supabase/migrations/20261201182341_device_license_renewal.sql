CREATE OR REPLACE FUNCTION public.renew_device_license(
    p_auth_user_id uuid,
    p_installation_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
    v_now timestamptz := clock_timestamp();
    v_shop public.shops%ROWTYPE;
    v_device public.shop_devices%ROWTYPE;
    v_subscription public.shop_subscriptions%ROWTYPE;
BEGIN
    IF p_auth_user_id IS NULL
        OR p_installation_id IS NULL THEN
        RETURN jsonb_build_object(
            'error', 'INVALID_REQUEST'
        );
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM auth.users
        WHERE id = p_auth_user_id
          AND is_anonymous = true
    ) THEN
        RETURN jsonb_build_object(
            'error', 'INVALID_IDENTITY'
        );
    END IF;

    SELECT *
    INTO v_device
    FROM public.shop_devices
    WHERE auth_user_id = p_auth_user_id
      AND installation_id = p_installation_id
      AND status = 'active';

    IF NOT FOUND THEN
        RETURN jsonb_build_object(
            'error', 'DEVICE_NOT_FOUND'
        );
    END IF;

    SELECT *
    INTO v_shop
    FROM public.shops
    WHERE id = v_device.shop_id
    FOR UPDATE;

    IF NOT FOUND OR v_shop.status <> 'active' THEN
        RETURN jsonb_build_object(
            'error', 'SHOP_INACTIVE'
        );
    END IF;

    SELECT *
    INTO v_device
    FROM public.shop_devices
    WHERE id = v_device.id
      AND shop_id = v_shop.id
      AND auth_user_id = p_auth_user_id
      AND installation_id = p_installation_id
      AND status = 'active'
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN jsonb_build_object(
            'error', 'DEVICE_NOT_FOUND'
        );
    END IF;

    IF v_shop.connectivity_mode <> 'online_offline' THEN
        RETURN jsonb_build_object(
            'error', 'OFFLINE_LICENSE_REQUIRED'
        );
    END IF;

    v_now := clock_timestamp();

    SELECT *
    INTO v_subscription
    FROM public.shop_subscriptions
    WHERE shop_id = v_shop.id
      AND status = 'active'
      AND starts_at <= v_now
      AND grace_period_days = 7
      AND expires_at + interval '168 hours' > v_now
    ORDER BY expires_at DESC, id
    LIMIT 1
    FOR SHARE;

    IF NOT FOUND THEN
        RETURN jsonb_build_object(
            'error', 'SUBSCRIPTION_REQUIRED'
        );
    END IF;

    UPDATE public.shop_devices
    SET
        license_revision = license_revision + 1,
        last_seen_at = v_now
    WHERE id = v_device.id
    RETURNING * INTO v_device;

    RETURN jsonb_build_object(
        'grant', jsonb_build_object(
            'shop_id', v_shop.id,
            'device_id', v_device.id,
            'installation_id', v_device.installation_id,
            'connectivity_mode', v_shop.connectivity_mode,
            'revision', v_device.license_revision,
            'issued_at', v_now,
            'starts_at', v_subscription.starts_at,
            'expires_at', v_subscription.expires_at,
            'grace_period_days', 7
        )
    );
END;
$$;

REVOKE ALL
ON FUNCTION public.renew_device_license(uuid, uuid)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE
ON FUNCTION public.renew_device_license(uuid, uuid)
TO service_role;