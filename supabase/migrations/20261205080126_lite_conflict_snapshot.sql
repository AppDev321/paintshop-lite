CREATE OR REPLACE FUNCTION public.lite_sync_conflict_snapshot(
  p_installation_id uuid, p_operation_type text, p_entity_id uuid,
  p_bill_id uuid DEFAULT NULL, p_related jsonb DEFAULT '{}'::jsonb
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  d public.shop_devices%rowtype;
  target_table text;
  bid uuid;
  t text;
  link text;
  result_rows jsonb := '{}'::jsonb;
  deps jsonb := '{}'::jsonb;
  batch jsonb;
  head bigint;
  variant_ids uuid[];
  product_ids uuid[];
  unit_ids uuid[];
  brand_ids uuid[];
  category_ids uuid[];
BEGIN
  d := lite_private.sync_device(p_installation_id);
  IF p_entity_id IS NULL OR p_operation_type IS NULL
     OR jsonb_typeof(p_related) IS DISTINCT FROM 'object'
     OR octet_length(p_related::text) > 1024 THEN
    RAISE EXCEPTION 'INVALID_SNAPSHOT';
  END IF;
  target_table := CASE p_operation_type
    WHEN 'confirm_bill' THEN 'bills' WHEN 'correct_bill' THEN 'bills'
    WHEN 'cancel_bill' THEN 'bills' WHEN 'create_return' THEN 'bills'
    WHEN 'create_expense' THEN 'expenses' WHEN 'edit_expense' THEN 'expenses'
    WHEN 'create_customer' THEN 'customers' WHEN 'edit_customer' THEN 'customers'
    WHEN 'create_painter' THEN 'painters' WHEN 'edit_painter' THEN 'painters'
    WHEN 'create_worker' THEN 'workers' WHEN 'edit_worker' THEN 'workers'
    WHEN 'worker_status' THEN 'workers'
    WHEN 'recover_customer' THEN 'customer_payments'
    WHEN 'add_previous_due' THEN 'customer_previous_dues'
    WHEN 'pay_painter' THEN 'painter_payments'
    WHEN 'create_product' THEN 'product_variants' WHEN 'edit_product' THEN 'product_variants'
    ELSE NULL END;
  IF target_table IS NULL THEN RAISE EXCEPTION 'INVALID_SNAPSHOT'; END IF;
  IF target_table = 'bills' THEN
    bid := CASE WHEN p_operation_type='create_return' THEN p_bill_id ELSE p_entity_id END;
    IF bid IS NULL OR (p_operation_type='create_return' AND EXISTS(
      SELECT 1 FROM public.returns r WHERE r.shop_id=d.shop_id AND r.id=p_entity_id AND r.bill_id<>bid
    )) THEN RAISE EXCEPTION 'INVALID_SNAPSHOT'; END IF;
    FOR t,link IN SELECT * FROM (VALUES
      ('bills','id'),('bill_items','bill_id'),('bill_payments','bill_id'),
      ('customer_payments','source_bill_id'),('painter_commissions','bill_id'),
      ('returns','bill_id'),('return_items','bill_id'),('refunds','bill_id')
    ) AS x(t,l) LOOP
      EXECUTE format('SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.id),''[]''::jsonb) FROM (SELECT * FROM public.%I WHERE shop_id=$1 AND %I=$2 ORDER BY id LIMIT 2001) x',t,link)
        INTO batch USING d.shop_id,bid;
      IF jsonb_array_length(batch)>2000 THEN RAISE EXCEPTION 'SNAPSHOT_LIMIT'; END IF;
      result_rows := result_rows || jsonb_build_object(t,batch);
    END LOOP;
    SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.id),'[]'::jsonb)
      INTO batch FROM (SELECT * FROM public.audit_history
        WHERE shop_id=d.shop_id AND entity_type='bill' AND entity_id=bid ORDER BY id LIMIT 2001) x;
    IF jsonb_array_length(batch)>2000 THEN RAISE EXCEPTION 'SNAPSHOT_LIMIT'; END IF;
    result_rows := result_rows || jsonb_build_object('audit_history',batch);
    SELECT coalesce(array_agg(DISTINCT variant_id),ARRAY[]::uuid[]) INTO variant_ids
      FROM public.bill_items WHERE shop_id=d.shop_id AND bill_id=bid AND variant_id IS NOT NULL;
    deps := jsonb_build_object(
      'workers',(SELECT coalesce(jsonb_agg(to_jsonb(w) ORDER BY w.id),'[]'::jsonb) FROM public.workers w
        WHERE w.shop_id=d.shop_id AND EXISTS(SELECT 1 FROM public.bills b WHERE b.shop_id=d.shop_id AND b.id=bid AND b.worker_id=w.id)),
      'customers',(SELECT coalesce(jsonb_agg(to_jsonb(c) ORDER BY c.id),'[]'::jsonb) FROM public.customers c
        WHERE c.shop_id=d.shop_id AND (EXISTS(SELECT 1 FROM public.bills b WHERE b.shop_id=d.shop_id AND b.id=bid AND b.customer_id=c.id)
          OR EXISTS(SELECT 1 FROM public.customer_payments p WHERE p.shop_id=d.shop_id AND p.source_bill_id=bid AND p.customer_id=c.id))),
      'painters',(SELECT coalesce(jsonb_agg(to_jsonb(p) ORDER BY p.id),'[]'::jsonb) FROM public.painters p
        WHERE p.shop_id=d.shop_id AND EXISTS(SELECT 1 FROM public.painter_commissions c WHERE c.shop_id=d.shop_id AND c.bill_id=bid AND c.painter_id=p.id)),
      'product_variants',(SELECT coalesce(jsonb_agg(to_jsonb(v) ORDER BY v.id),'[]'::jsonb) FROM public.product_variants v WHERE v.shop_id=d.shop_id AND v.id=ANY(variant_ids))
    );
  ELSE
    EXECUTE format('SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.id),''[]''::jsonb) FROM public.%I t WHERE shop_id=$1 AND id=$2',target_table)
      INTO batch USING d.shop_id,p_entity_id;
    result_rows := jsonb_build_object(target_table,batch);
    IF target_table='product_variants' THEN
      variant_ids := ARRAY[p_entity_id];
    END IF;
  END IF;
  IF variant_ids IS NOT NULL THEN
    SELECT coalesce(array_agg(DISTINCT v.product_id),ARRAY[]::uuid[]),
      coalesce(array_agg(DISTINCT v.unit_id),ARRAY[]::uuid[]) ||
      coalesce(array_agg(DISTINCT v.packing_unit_id) FILTER (WHERE v.packing_unit_id IS NOT NULL),ARRAY[]::uuid[])
      INTO product_ids,unit_ids FROM public.product_variants v WHERE v.shop_id=d.shop_id AND v.id=ANY(variant_ids);
    IF target_table='product_variants' THEN
      product_ids := product_ids || ARRAY[(p_related->>'product_id')::uuid];
      unit_ids := unit_ids || ARRAY[(p_related->>'unit_id')::uuid,(p_related->>'packing_unit_id')::uuid];
    END IF;
    SELECT coalesce(array_agg(DISTINCT p.brand_id) FILTER (WHERE p.brand_id IS NOT NULL),ARRAY[]::uuid[]),
      coalesce(array_agg(DISTINCT p.category_id) FILTER (WHERE p.category_id IS NOT NULL),ARRAY[]::uuid[])
      INTO brand_ids,category_ids FROM public.products p WHERE p.shop_id=d.shop_id AND p.id=ANY(product_ids);
    IF target_table='product_variants' THEN
      brand_ids := brand_ids || ARRAY[(p_related->>'brand_id')::uuid];
      category_ids := category_ids || ARRAY[(p_related->>'category_id')::uuid];
    END IF;
    deps := deps || jsonb_build_object(
      'products',(SELECT coalesce(jsonb_agg(to_jsonb(p) ORDER BY p.id),'[]'::jsonb) FROM public.products p WHERE p.shop_id=d.shop_id AND p.id=ANY(product_ids)),
      'product_units',(SELECT coalesce(jsonb_agg(to_jsonb(u) ORDER BY u.id),'[]'::jsonb) FROM public.product_units u WHERE u.shop_id=d.shop_id AND u.id=ANY(unit_ids)),
      'product_brands',(SELECT coalesce(jsonb_agg(to_jsonb(b) ORDER BY b.id),'[]'::jsonb) FROM public.product_brands b WHERE b.shop_id=d.shop_id AND b.id=ANY(brand_ids)),
      'product_categories',(SELECT coalesce(jsonb_agg(to_jsonb(c) ORDER BY c.id),'[]'::jsonb) FROM public.product_categories c WHERE c.shop_id=d.shop_id AND c.id=ANY(category_ids))
    );
  END IF;
  SELECT coalesce(max(sequence),0) INTO head FROM public.change_log WHERE shop_id=d.shop_id;
  IF octet_length(result_rows::text)+octet_length(deps::text)>2097152 THEN RAISE EXCEPTION 'SNAPSHOT_LIMIT'; END IF;
  RETURN jsonb_build_object('shop_id',d.shop_id,'device_id',d.id,'cursor',head,
    'operation_type',p_operation_type,'entity_id',p_entity_id,'scope_id',coalesce(bid,p_entity_id),
    'target_table',target_table,'rows',result_rows,'dependencies',deps);
END;
$function$;
REVOKE ALL ON FUNCTION public.lite_sync_conflict_snapshot(uuid,text,uuid,uuid,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.lite_sync_conflict_snapshot(uuid,text,uuid,uuid,jsonb) TO authenticated;