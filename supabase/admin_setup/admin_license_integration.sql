-- Draft: apply after lifetime and device migrations. Deploy updated signer first.
BEGIN;
create or replace function public.activate_shop_device(
  p_auth_user_id uuid,
  p_installation_id uuid,
  p_code_hash text,
  p_device_name text,
  p_platform text,
  p_app_version text default null
) returns jsonb
language plpgsql security invoker set search_path = '' as $$
declare
  v_now timestamptz := clock_timestamp();
  v_code public.device_activation_codes%rowtype;
  v_shop public.shops%rowtype;
  v_device public.shop_devices%rowtype;
  v_subscription public.shop_subscriptions%rowtype;
  v_bucket text;
  v_attempts integer;
  v_limit integer;
  v_number integer;
  v_retry boolean := false;
  v_device_code text;
begin
  if p_auth_user_id is null or p_installation_id is null
    or p_code_hash is null or p_code_hash !~ '^[0-9a-f]{64}$'
    or p_platform is null or p_platform not in ('android','windows')
    or p_device_name is null or length(btrim(p_device_name)) not between 1 and 100
    or length(coalesce(p_app_version,'')) > 40 then
    return jsonb_build_object('error','INVALID_REQUEST');
  end if;
  -- Only the verified anonymous identity supplied by the trusted server is accepted.
  if not exists(select 1 from auth.users where id=p_auth_user_id and is_anonymous) then
    return jsonb_build_object('error','INVALID_IDENTITY');
  end if;
  -- A bounded global bucket also limits attempts made with fresh identities.
  foreach v_bucket in array array['global','user:'||p_auth_user_id::text,'installation:'||p_installation_id::text] loop
    v_limit := case when v_bucket='global' then 120 else 5 end;
    insert into public.activation_rate_limits as r(bucket,window_start,attempts)
      values(v_bucket,v_now,1)
      on conflict(bucket) do update set
      attempts=case when r.window_start <= v_now - interval '1 minute' then 1 else least(r.attempts+1,121) end,
      window_start=case when r.window_start <= v_now - interval '1 minute' then v_now else r.window_start end
      returning attempts into v_attempts;
    if v_attempts > v_limit then return jsonb_build_object('error','RATE_LIMITED'); end if;
  end loop;
  delete from public.activation_rate_limits where window_start < v_now - interval '1 day';

  select * into v_code from public.device_activation_codes where code_hash=p_code_hash;
  if not found then return jsonb_build_object('error','ACTIVATION_DENIED'); end if;
  -- Every device allocation for this shop must take this lock, including future admin operations.
  select * into v_shop from public.shops where id=v_code.shop_id for update;
  if not found or v_shop.status <> 'active' then return jsonb_build_object('error','ACTIVATION_DENIED'); end if;
  select * into v_code from public.device_activation_codes where id=v_code.id and shop_id=v_shop.id and code_hash=p_code_hash for update;
  if not found then return jsonb_build_object('error','ACTIVATION_DENIED'); end if;
  v_now := clock_timestamp();
  if v_code.used_at is not null then
    select * into v_device from public.shop_devices where id=v_code.used_by_device_id and shop_id=v_shop.id
      and auth_user_id=p_auth_user_id and installation_id=p_installation_id and platform=p_platform and status='active' for update;
    if not found then return jsonb_build_object('error','ACTIVATION_DENIED'); end if;
    v_retry := true;
  elsif v_code.expires_at <= v_now then
    return jsonb_build_object('error','ACTIVATION_DENIED');
  end if;
  select * into v_subscription from public.shop_subscriptions
    where shop_id=v_shop.id and status='active' and starts_at<=v_now and grace_period_days=7
      AND (plan_type = 'lifetime' OR expires_at + interval '168 hours' > v_now)
    order by expires_at desc,id limit 1 for share;
  if not found then return jsonb_build_object('error','SUBSCRIPTION_REQUIRED'); end if;
  if not v_retry then
    if exists(select 1 from public.shop_devices where installation_id=p_installation_id or auth_user_id=p_auth_user_id) then
      return jsonb_build_object('error','ACTIVATION_DENIED');
    end if;
    v_limit := case when v_shop.connectivity_mode='offline_only' then 1 else v_shop.max_devices end;
    if (select count(*) from public.shop_devices where shop_id=v_shop.id and status='active') >= v_limit then
      return jsonb_build_object('error','DEVICE_LIMIT');
    end if;
    -- Keep revoked device codes reserved so historical bill numbers cannot collide.
    select coalesce(max(substring(device_code from 3)::integer),0)+1 into v_number
      from public.shop_devices where shop_id=v_shop.id and device_code ~ '^PC[0-9]{2,8}$';
    v_device_code := 'PC'||lpad(v_number::text,greatest(2,length(v_number::text)),'0');
    insert into public.shop_devices(shop_id,auth_user_id,device_name,device_code,installation_id,platform,app_version,license_revision)
      values(v_shop.id,p_auth_user_id,btrim(p_device_name),v_device_code,p_installation_id,p_platform,p_app_version,1)
      returning * into v_device;
    update public.device_activation_codes set used_at=v_now,used_by_device_id=v_device.id where id=v_code.id;
  else
    update public.shop_devices set license_revision=license_revision+1,last_seen_at=v_now where id=v_device.id returning * into v_device;
  end if;
  return jsonb_build_object('grant',jsonb_build_object(
    'shop_id',v_shop.id,'device_id',v_device.id,'installation_id',v_device.installation_id,
    'connectivity_mode',v_shop.connectivity_mode,'revision',v_device.license_revision,
    'issued_at',v_now,'starts_at',v_subscription.starts_at,'expires_at', v_subscription.expires_at, 'plan_type', v_subscription.plan_type, 'grace_period_days',7),
    'device_code',v_device.device_code,'shop_name',v_shop.name);
end; $$;
revoke all on function public.activate_shop_device(uuid,uuid,text,text,text,text) from public,anon,authenticated;
grant execute on function public.activate_shop_device(uuid,uuid,text,text,text,text) to service_role;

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
      AND (plan_type = 'lifetime' OR expires_at + interval '168 hours' > v_now)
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
            'expires_at', v_subscription.expires_at, 'plan_type', v_subscription.plan_type, 'grace_period_days', 7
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
      AND (plan_type = 'lifetime' OR expires_at + interval '168 hours' > v_now)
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
        'expires_at', v_subscription.expires_at, 'plan_type', v_subscription.plan_type, 'grace_period_days', 7
    ));
END;
$$;

REVOKE ALL ON FUNCTION public.issue_offline_license(uuid, uuid)
FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.issue_offline_license(uuid, uuid)
TO service_role;

COMMIT;
