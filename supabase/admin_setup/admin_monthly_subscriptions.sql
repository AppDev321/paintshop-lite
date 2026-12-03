-- Draft migration. Apply after admin_access_and_shops.
BEGIN;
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
COMMIT;
