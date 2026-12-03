BEGIN;
-- Draft migration: generate a CLI migration and copy this file before applying.
-- Self-only membership lookup; no client can modify membership.
GRANT SELECT (user_id,is_active) ON public.super_admins TO authenticated;
CREATE POLICY admin_self_read ON public.super_admins FOR SELECT TO authenticated
USING (user_id = (SELECT auth.uid()) AND coalesce((SELECT auth.jwt()->>'is_anonymous'),'true') = 'false');
CREATE FUNCTION public.admin_access() RETURNS jsonb
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
SELECT jsonb_build_object('status', CASE
WHEN auth.uid() IS NULL OR coalesce(auth.jwt()->>'is_anonymous','true') <> 'false' THEN 'denied'
WHEN NOT EXISTS (SELECT 1 FROM public.super_admins WHERE user_id = auth.uid() AND is_active) THEN 'denied'
WHEN coalesce(auth.jwt()->>'aal','') <> 'aal2' THEN 'mfa_required'
ELSE 'authorized' END);
$$;
REVOKE ALL ON FUNCTION public.admin_access() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_access() TO authenticated;
GRANT SELECT ON public.shops, public.shop_subscriptions TO authenticated;
CREATE POLICY admin_shop_read ON public.shops FOR SELECT TO authenticated
USING ((SELECT public.admin_access()->>'status') = 'authorized');
CREATE POLICY admin_subscription_read ON public.shop_subscriptions FOR SELECT TO authenticated
USING ((SELECT public.admin_access()->>'status') = 'authorized');
-- Only safe shop fields are writable; activation and mode transitions are separate.
GRANT INSERT (name,owner_name,phone,address,connectivity_mode,max_devices) ON public.shops TO authenticated;
GRANT UPDATE (name,owner_name,phone,address) ON public.shops TO authenticated;
CREATE POLICY admin_shop_insert ON public.shops FOR INSERT TO authenticated
WITH CHECK ((SELECT public.admin_access()->>'status') = 'authorized'
AND length(trim(name)) > 0 AND length(trim(owner_name)) > 0 AND length(trim(phone)) > 0
AND (connectivity_mode <> 'offline_only' OR max_devices = 1));
CREATE POLICY admin_shop_update ON public.shops FOR UPDATE TO authenticated
USING ((SELECT public.admin_access()->>'status') = 'authorized')
WITH CHECK ((SELECT public.admin_access()->>'status') = 'authorized'
AND length(trim(name)) > 0 AND length(trim(owner_name)) > 0 AND length(trim(phone)) > 0);
CREATE FUNCTION public.touch_admin_shop() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
BEGIN NEW.updated_at := now(); NEW.version := OLD.version + 1; RETURN NEW; END;
$$;
CREATE TRIGGER admin_shop_touch BEFORE UPDATE ON public.shops
FOR EACH ROW EXECUTE FUNCTION public.touch_admin_shop();
REVOKE ALL ON FUNCTION public.touch_admin_shop() FROM PUBLIC, anon, authenticated;
-- Draft migration. Apply after admin_access_and_shops.
ALTER TABLE public.shop_subscriptions ADD COLUMN paid_at timestamptz;
ALTER TABLE public.shop_subscriptions ADD COLUMN billing_anchor_day integer CHECK (billing_anchor_day BETWEEN 1 AND 31);
-- Existing rows have unknown actual payment dates; do not fabricate them.
CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA private TO authenticated;
CREATE FUNCTION private.record_monthly_payment(p_shop uuid,p_operation uuid,p_paid_date date,p_amount bigint,p_months integer,p_method text,p_reference text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_old public.shop_subscriptions%ROWTYPE;
  v_existing public.shop_subscriptions%ROWTYPE;
  v_paid timestamptz;
  v_start timestamptz;
  v_base date;
  v_target date;
  v_anchor integer;
  v_expiry timestamptz;
  v_id uuid;
BEGIN
  IF public.admin_access()->>'status' IS DISTINCT FROM 'authorized' OR auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Access denied';
  END IF;
  IF p_shop IS NULL OR p_operation IS NULL OR p_paid_date IS NULL OR p_amount IS NULL OR p_amount < 0
    OR p_months IS NULL OR p_months NOT BETWEEN 1 AND 12
    OR p_method IS NULL OR p_method NOT IN ('Cash','Bank','JazzCash','Easypaisa','Other')
    OR p_paid_date > (now() AT TIME ZONE 'Asia/Karachi')::date THEN
    RAISE EXCEPTION 'Invalid payment';
  END IF;
  PERFORM 1 FROM public.shops WHERE id=p_shop FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Shop not found'; END IF;
  v_paid := p_paid_date::timestamp AT TIME ZONE 'Asia/Karachi';
  SELECT * INTO v_existing FROM public.shop_subscriptions WHERE renewal_operation_id=p_operation;
  IF FOUND THEN
    IF v_existing.shop_id <> p_shop OR v_existing.amount <> p_amount OR v_existing.paid_at IS DISTINCT FROM v_paid
      OR v_existing.payment_method IS DISTINCT FROM p_method OR v_existing.payment_reference IS DISTINCT FROM nullif(trim(p_reference),'') THEN
      RAISE EXCEPTION 'Operation already used';
    END IF;
    RETURN v_existing.id;
  END IF;
  SELECT * INTO v_old FROM public.shop_subscriptions
    WHERE shop_id=p_shop AND status='active' ORDER BY expires_at DESC,id LIMIT 1 FOR UPDATE;
  IF FOUND AND v_old.paid_at IS NOT NULL AND v_paid < v_old.paid_at THEN
    RAISE EXCEPTION 'Payment precedes latest recorded payment';
  END IF;
  IF v_old.id IS NOT NULL AND v_paid < v_old.expires_at THEN
    v_base := (v_old.expires_at AT TIME ZONE 'Asia/Karachi')::date;
    v_anchor := coalesce(v_old.billing_anchor_day,extract(day from v_old.starts_at AT TIME ZONE 'Asia/Karachi')::integer);
    v_start := least(v_paid,v_old.starts_at);
  ELSE
    v_base := p_paid_date;
    v_anchor := extract(day from p_paid_date)::integer;
    v_start := v_paid;
  END IF;
  v_target := (date_trunc('month',v_base::timestamp) + make_interval(months=>p_months))::date;
  v_expiry := (v_target + (least(v_anchor,extract(day from (v_target + interval '1 month - 1 day'))::integer)-1))::timestamp AT TIME ZONE 'Asia/Karachi';
  -- Earlier subscription records remain intact as payment history.
  INSERT INTO public.shop_subscriptions(shop_id,amount,starts_at,expires_at,grace_period_days,payment_method,payment_reference,renewal_operation_id,paid_at,billing_anchor_day)
  VALUES(p_shop,p_amount,v_start,v_expiry,7,p_method,nullif(trim(p_reference),''),p_operation,v_paid,v_anchor)
  RETURNING id INTO v_id;
  INSERT INTO public.audit_history(shop_id,admin_user_id,entity_type,entity_id,action,after_data)
  VALUES(p_shop,auth.uid(),'subscription',v_id,'monthly_payment',jsonb_build_object('amount',p_amount,'paid_at',v_paid,'expires_at',v_expiry,'months',p_months));
  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION private.record_monthly_payment(uuid,uuid,date,bigint,integer,text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION private.record_monthly_payment(uuid,uuid,date,bigint,integer,text,text) TO authenticated;
CREATE FUNCTION public.admin_record_monthly_payment(p_shop uuid,p_operation uuid,p_paid_date date,p_amount bigint,p_months integer,p_method text,p_reference text)
RETURNS uuid LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$
 SELECT private.record_monthly_payment(p_shop,p_operation,p_paid_date,p_amount,p_months,p_method,p_reference);
$$;
REVOKE ALL ON FUNCTION public.admin_record_monthly_payment(uuid,uuid,date,bigint,integer,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.admin_record_monthly_payment(uuid,uuid,date,bigint,integer,text,text) TO authenticated;
-- Draft: apply only after matching license server/client integration is ready.
ALTER TABLE public.shop_subscriptions ADD COLUMN plan_type text NOT NULL DEFAULT 'monthly' CHECK (plan_type IN ('monthly','lifetime'));
ALTER TABLE public.shop_subscriptions ADD COLUMN purchased_months integer;
ALTER TABLE public.shop_subscriptions ALTER COLUMN expires_at DROP NOT NULL;
ALTER TABLE public.shop_subscriptions ADD CONSTRAINT subscription_plan_expiry CHECK (
 (plan_type='monthly' AND expires_at IS NOT NULL AND expires_at>starts_at)
 OR (plan_type='lifetime' AND expires_at IS NULL)
);
ALTER TABLE public.shop_subscriptions ADD CONSTRAINT subscription_purchased_months CHECK (
 purchased_months IS NULL OR (plan_type='monthly' AND purchased_months BETWEEN 1 AND 12) OR (plan_type='lifetime' AND purchased_months=0)
);
CREATE FUNCTION private.record_plan_payment(p_shop uuid,p_operation uuid,p_paid_date date,p_amount bigint,p_months integer,p_method text,p_reference text,p_plan text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_old public.shop_subscriptions%ROWTYPE;
  v_existing public.shop_subscriptions%ROWTYPE;
  v_paid timestamptz;
  v_start timestamptz;
  v_base date;
  v_target date;
  v_anchor integer;
  v_expiry timestamptz;
  v_id uuid;
BEGIN
  IF public.admin_access()->>'status' IS DISTINCT FROM 'authorized' OR auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Access denied';
  END IF;
  IF p_shop IS NULL OR p_operation IS NULL OR p_paid_date IS NULL OR p_amount IS NULL OR p_amount < 0
    OR p_plan IS NULL OR p_plan NOT IN ('monthly','lifetime')
    OR p_months IS NULL OR (p_plan='monthly' AND p_months NOT BETWEEN 1 AND 12) OR (p_plan='lifetime' AND p_months<>0)
    OR p_method IS NULL OR p_method NOT IN ('Cash','Bank','JazzCash','Easypaisa','Other')
    OR p_paid_date > (now() AT TIME ZONE 'Asia/Karachi')::date THEN
    RAISE EXCEPTION 'Invalid payment';
  END IF;
  PERFORM 1 FROM public.shops WHERE id=p_shop FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Shop not found'; END IF;
  v_paid := p_paid_date::timestamp AT TIME ZONE 'Asia/Karachi';
  SELECT * INTO v_existing FROM public.shop_subscriptions WHERE renewal_operation_id=p_operation;
  IF FOUND THEN
    IF v_existing.plan_type IS DISTINCT FROM p_plan OR v_existing.purchased_months IS DISTINCT FROM p_months OR v_existing.shop_id <> p_shop OR v_existing.amount <> p_amount OR v_existing.paid_at IS DISTINCT FROM v_paid
      OR v_existing.payment_method IS DISTINCT FROM p_method OR v_existing.payment_reference IS DISTINCT FROM nullif(trim(p_reference),'') THEN
      RAISE EXCEPTION 'Operation already used';
    END IF;
    RETURN v_existing.id;
  END IF;
  SELECT * INTO v_old FROM public.shop_subscriptions
    WHERE shop_id=p_shop AND status='active' ORDER BY created_at DESC,id LIMIT 1 FOR UPDATE;
  IF FOUND AND v_old.paid_at IS NOT NULL AND v_paid < v_old.paid_at THEN
    RAISE EXCEPTION 'Payment precedes latest recorded payment';
  END IF;
  IF p_plan='lifetime' THEN
    v_start := v_paid;
    v_expiry := NULL;
    v_anchor := NULL;
  ELSIF v_old.id IS NOT NULL AND v_old.plan_type='monthly' AND v_paid < v_old.expires_at THEN
    v_base := (v_old.expires_at AT TIME ZONE 'Asia/Karachi')::date;
    v_anchor := coalesce(v_old.billing_anchor_day,extract(day from v_old.starts_at AT TIME ZONE 'Asia/Karachi')::integer);
    v_start := least(v_paid,v_old.starts_at);
  ELSE
    v_base := p_paid_date;
    v_anchor := extract(day from p_paid_date)::integer;
    v_start := v_paid;
  END IF;
  IF p_plan='monthly' THEN
  v_target := (date_trunc('month',v_base::timestamp) + make_interval(months=>p_months))::date;
  v_expiry := (v_target + (least(v_anchor,extract(day from (v_target + interval '1 month - 1 day'))::integer)-1))::timestamp AT TIME ZONE 'Asia/Karachi';
  END IF;
  -- Cancel all previously active entitlements; retain every payment record.
  UPDATE public.shop_subscriptions SET status='cancelled',updated_at=now() WHERE shop_id=p_shop AND status='active';
  INSERT INTO public.shop_subscriptions(shop_id,amount,starts_at,expires_at,grace_period_days,payment_method,payment_reference,renewal_operation_id,paid_at,billing_anchor_day,plan_type,purchased_months)
  VALUES(p_shop,p_amount,v_start,v_expiry,7,p_method,nullif(trim(p_reference),''),p_operation,v_paid,v_anchor,p_plan,p_months)
  RETURNING id INTO v_id;
  INSERT INTO public.audit_history(shop_id,admin_user_id,entity_type,entity_id,action,after_data)
  VALUES(p_shop,auth.uid(),'subscription',v_id,CASE WHEN v_old.id IS NOT NULL AND v_old.plan_type<>p_plan THEN 'plan_conversion' ELSE 'plan_payment' END,jsonb_build_object('amount',p_amount,'paid_at',v_paid,'expires_at',v_expiry,'months',p_months,'plan_type',p_plan,'previous_plan',v_old.plan_type));
  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION private.record_plan_payment(uuid,uuid,date,bigint,integer,text,text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION private.record_plan_payment(uuid,uuid,date,bigint,integer,text,text,text) TO authenticated;
CREATE FUNCTION public.admin_record_plan_payment(p_shop uuid,p_operation uuid,p_paid_date date,p_amount bigint,p_months integer,p_method text,p_reference text,p_plan text)
RETURNS uuid LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$
 SELECT private.record_plan_payment(p_shop,p_operation,p_paid_date,p_amount,p_months,p_method,p_reference,p_plan);
$$;
REVOKE ALL ON FUNCTION public.admin_record_plan_payment(uuid,uuid,date,bigint,integer,text,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.admin_record_plan_payment(uuid,uuid,date,bigint,integer,text,text,text) TO authenticated;
-- Old RPC must not bypass plan conversion rules.
REVOKE EXECUTE ON FUNCTION public.admin_record_monthly_payment(uuid,uuid,date,bigint,integer,text,text) FROM authenticated;
REVOKE EXECUTE ON FUNCTION private.record_monthly_payment(uuid,uuid,date,bigint,integer,text,text) FROM authenticated;
-- Draft migration, after admin_lifetime_subscriptions. Deploy with updated licensing.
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
-- Draft: apply after lifetime and device migrations. Deploy updated signer first.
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

    -- A verified device may receive the current mode on an explicit renewal.
    -- Cloud sync authorization remains separate from license renewal.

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
    -- Admin may issue a device-specific file for either mode, including mode changes.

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
