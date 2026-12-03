-- Draft: apply only after matching license server/client integration is ready.
BEGIN;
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
COMMIT;
