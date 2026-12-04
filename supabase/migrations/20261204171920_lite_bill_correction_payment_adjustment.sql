CREATE OR REPLACE FUNCTION lite_private.customer_due(s uuid, c uuid)
 RETURNS bigint
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
select coalesce((select sum(amount) from public.customer_previous_dues where shop_id=s and customer_id=c and status='confirmed'),0)+coalesce((select sum(total) from public.bills where shop_id=s and customer_id=c and status='confirmed'),0)-coalesce((select sum(p.amount) from public.bill_payments p join public.bills b on b.shop_id=p.shop_id and b.id=p.bill_id where b.shop_id=s and b.customer_id=c and b.status='confirmed' and p.status='confirmed'),0)+coalesce((select sum(f.amount) from public.refunds f join public.bills b on b.shop_id=f.shop_id and b.id=f.bill_id where b.shop_id=s and b.customer_id=c and b.status='confirmed' and f.return_id is null and f.status='confirmed'),0)-coalesce((select sum(amount) from public.customer_payments where shop_id=s and customer_id=c and status='confirmed'),0)-coalesce((select sum(r.credit_offset) from public.returns r join public.bills b on b.shop_id=r.shop_id and b.id=r.bill_id where b.shop_id=s and b.customer_id=c and b.status='confirmed' and r.status='confirmed'),0)
$function$;
CREATE OR REPLACE FUNCTION public.lite_sync_sales_push(p_installation_id uuid, p_operation_id uuid, p_operation_type text, p_entity_id uuid, p_payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
<<sale_values>>
declare d public.shop_devices%rowtype; oldop public.processed_operations%rowtype; fp text; result jsonb; h jsonb; r jsonb; ch jsonb; bill public.bills%rowtype; item public.bill_items%rowtype; bid uuid; cid uuid; wid uuid; rid uuid; day date; stamp timestamptz; subtotal bigint; discount bigint; total bigint; prior bigint; paid bigint; recovered bigint; credit bigint; refunded bigint; credited bigint; a bigint; gross bigint; net bigint; remaining bigint; qty numeric; remaining_qty numeric; expected bigint; action text; before_row jsonb; changed integer; i integer;
begin
 d:=lite_private.sync_device(p_installation_id);
 if p_operation_id is null or p_entity_id is null or p_operation_type not in ('confirm_bill','correct_bill','cancel_bill','create_return') or jsonb_typeof(p_payload) is distinct from 'object' or octet_length(p_payload::text)>262144 then raise exception 'INVALID_OPERATION'; end if;
 fp:=encode(extensions.digest(jsonb_build_array(p_operation_type,p_entity_id,p_payload)::text,'sha256'),'hex');
 select * into oldop from public.processed_operations where shop_id=d.shop_id and operation_id=p_operation_id;
 if found then
 if oldop.device_id<>d.id or oldop.result->>'fingerprint' is distinct from fp then return jsonb_build_object('status','conflict','reason','OPERATION_ID_CONFLICT'); end if;
 return oldop.result-'fingerprint'; end if;
 begin
 if p_operation_type='confirm_bill' then
 h:=p_payload->'bill'; bid:=p_entity_id; cid:=(h->>'customer_id')::uuid; wid:=(h->>'worker_id')::uuid;
 day:=(h->>'business_date')::date; stamp:=(h->>'confirmed_at')::timestamptz;
 subtotal:=(h->>'subtotal')::bigint; discount:=(h->>'discount')::bigint; total:=(h->>'total')::bigint; prior:=(h->>'previous_due')::bigint;
 if (h->>'id')::uuid is distinct from bid or (h->>'shop_id')::uuid is distinct from d.shop_id or (h->>'device_id')::uuid is distinct from d.id or h->>'status' is distinct from 'confirmed' or day is null or day>(now() at time zone 'Asia/Karachi')::date or stamp is null or (stamp at time zone 'Asia/Karachi')::date<>day or subtotal is null or discount is null or total is null or prior is null or subtotal not between 0 and 99999999999 or discount<0 or total<>subtotal-discount or total<0 or prior<0 or coalesce(h->>'bill_number','') !~ ('^'||d.device_code||'-[0-9]{6,12}$') then raise exception 'INVALID_BILL'; end if;
 if not exists(select 1 from public.workers where shop_id=d.shop_id and id=wid) or length(coalesce(trim(h->>'worker_name'),'')) not between 1 and 120 then raise exception 'WORKER_NOT_FOUND'; end if;
 if cid is not null and not exists(select 1 from public.customers where shop_id=d.shop_id and id=cid) then raise exception 'CUSTOMER_NOT_FOUND'; end if;
 if jsonb_typeof(p_payload->'items') is distinct from 'array' or jsonb_array_length(p_payload->'items') not between 1 and 1000 or jsonb_typeof(p_payload->'payments') is distinct from 'array' or jsonb_typeof(p_payload->'recoveries') is distinct from 'array' or jsonb_typeof(p_payload->'commissions') is distinct from 'array' then raise exception 'INVALID_PAYLOAD'; end if;
 if jsonb_array_length(p_payload->'payments')>2 or jsonb_array_length(p_payload->'recoveries')>2 or jsonb_array_length(p_payload->'commissions')>100 then raise exception 'INVALID_PAYLOAD'; end if;
 gross:=0; i:=0;
 for r in select value from jsonb_array_elements(p_payload->'items') loop
 qty:=(r->>'quantity_milli')::bigint/1000.0; a:=(r->>'sale_rate')::bigint;
 if (r->>'shop_id')::uuid is distinct from d.shop_id or (r->>'bill_id')::uuid is distinct from bid or qty is null or qty<=0 or qty>999999.999 or a is null or a not between 1 and 999999999 or length(coalesce(trim(r->>'product_name'),'')) not between 1 and 300 or length(coalesce(trim(r->>'unit_name'),'')) not between 1 and 120 or (r->>'sort_order')::integer is distinct from i or (r->>'total_amount')::bigint is distinct from round(qty*a)::bigint then raise exception 'INVALID_ITEM'; end if;
 gross:=gross+round(qty*a)::bigint; i:=i+1;
 end loop;
 if gross<>subtotal then raise exception 'BILL_TOTAL_MISMATCH'; end if;
 paid:=0; recovered:=0;
 for r in select value from jsonb_array_elements(p_payload->'payments') loop
 a:=(r->>'amount')::bigint;
 if a is null or a not between 1 and 99999999999 or coalesce(r->>'payment_method','') not in ('cash','online') or (r->>'bill_id')::uuid is distinct from bid or (r->>'shop_id')::uuid is distinct from d.shop_id or (r->>'device_id')::uuid is distinct from d.id or (r->>'business_date')::date is distinct from day then raise exception 'INVALID_PAYMENT'; end if;
 paid:=paid+a;
 end loop;
 for r in select value from jsonb_array_elements(p_payload->'recoveries') loop
 a:=(r->>'amount')::bigint;
 if a is null or a not between 1 and 99999999999 or coalesce(r->>'payment_method','') not in ('cash','online') or cid is null or (r->>'customer_id')::uuid is distinct from cid or (r->>'source_bill_id')::uuid is distinct from bid or (r->>'shop_id')::uuid is distinct from d.shop_id or (r->>'device_id')::uuid is distinct from d.id or (r->>'business_date')::date is distinct from day then raise exception 'INVALID_RECOVERY'; end if;
 recovered:=recovered+a;
 end loop;
 if paid>total or (cid is null and (paid<>total or prior<>0 or recovered<>0)) or (recovered>0 and (paid<>total or recovered>prior or recovered>lite_private.customer_due(d.shop_id,cid))) then raise exception 'BALANCE_CONFLICT'; end if;
 insert into public.bills(id,shop_id,device_id,worker_id,worker_name,business_date,bill_number,customer_id,customer_name,customer_phone,subtotal,discount,total,previous_due,status,confirmed_at,created_at,updated_at) values(bid,d.shop_id,d.id,wid,h->>'worker_name',day,h->>'bill_number',cid,h->>'customer_name',h->>'customer_phone',subtotal,discount,total,prior,'confirmed',stamp,stamp,stamp);
 for r in select value from jsonb_array_elements(p_payload->'items') loop
 insert into public.bill_items(id,shop_id,bill_id,variant_id,product_name,unit_name,brand_name,size,color,grade,quantity,unit_rate,line_total,sort_order,created_at,updated_at) values((r->>'id')::uuid,d.shop_id,bid,(r->>'product_variant_id')::uuid,r->>'product_name',r->>'unit_name',r->>'brand_name',r->>'size',r->>'color',r->>'grade',(r->>'quantity_milli')::bigint/1000.0,(r->>'sale_rate')::bigint,(r->>'total_amount')::bigint,(r->>'sort_order')::integer,stamp,stamp);
 end loop;
 for r in select value from jsonb_array_elements(p_payload->'payments') loop
 insert into public.bill_payments(id,shop_id,bill_id,device_id,business_date,amount,payment_method,status,created_at,updated_at) values((r->>'id')::uuid,d.shop_id,bid,d.id,day,(r->>'amount')::bigint,r->>'payment_method','confirmed',stamp,stamp);
 end loop;
 for r in select value from jsonb_array_elements(p_payload->'recoveries') loop
 insert into public.customer_payments(id,shop_id,customer_id,source_bill_id,device_id,business_date,amount,payment_method,status,created_at,updated_at) values((r->>'id')::uuid,d.shop_id,cid,bid,d.id,day,(r->>'amount')::bigint,r->>'payment_method','confirmed',stamp,stamp);
 end loop;
 for r in select value from jsonb_array_elements(p_payload->'commissions') loop
 a:=(r->>'amount')::bigint;
 if a is null or a not between 1 and 99999999999 or (r->>'bill_id')::uuid is distinct from bid or (r->>'shop_id')::uuid is distinct from d.shop_id or (r->>'device_id')::uuid is distinct from d.id or (r->>'business_date')::date is distinct from day then raise exception 'INVALID_COMMISSION'; end if;
 insert into public.painter_commissions(id,shop_id,bill_id,painter_id,device_id,business_date,amount,status,created_at,updated_at) values((r->>'id')::uuid,d.shop_id,bid,(r->>'painter_id')::uuid,d.id,day,a,'confirmed',stamp,stamp);
 end loop;
 elsif p_operation_type in ('correct_bill','cancel_bill') then
 bid:=p_entity_id; expected:=(p_payload->>'expected_version')::bigint; ch:=p_payload->'changes';
 select * into bill from public.bills where shop_id=d.shop_id and id=bid and status='confirmed' for update;
 if not found or expected is distinct from bill.version or (p_payload->>'bill_id')::uuid is distinct from bid then raise exception 'VERSION_CONFLICT'; end if;
 if exists(select 1 from public.returns where shop_id=d.shop_id and bill_id=bid) or exists(select 1 from public.refunds where shop_id=d.shop_id and bill_id=bid and return_id is not null) or (p_operation_type='cancel_bill' and exists(select 1 from public.painter_commissions where shop_id=d.shop_id and bill_id=bid and status='confirmed' and amount>0)) then raise exception 'LINKED_TRANSACTION_CONFLICT'; end if;
 select coalesce(sum(amount),0) into paid from public.bill_payments where shop_id=d.shop_id and bill_id=bid and status='confirmed';
 before_row:=to_jsonb(bill); stamp:=now();
 recovered:=0; credit:=0;
 if p_operation_type='cancel_bill' then
 if paid<>0 or p_payload?'additional_payment' or p_payload?'correction_refund' or p_payload?'items' or length(coalesce(trim(p_payload->>'reason'),'')) not between 1 and 300 then raise exception 'INVALID_CANCELLATION'; end if;
 total:=0;
 else
 if jsonb_typeof(ch) is distinct from 'object' or length(coalesce(p_payload->>'reason',''))>300 then raise exception 'INVALID_CORRECTION'; end if;
 subtotal:=bill.subtotal;
 if p_payload?'items' then
 if jsonb_typeof(p_payload->'items') is distinct from 'array' or jsonb_array_length(p_payload->'items') not between 1 and 1000 then raise exception 'INVALID_ITEMS'; end if;
 gross:=0; i:=0;
 for r in select value from jsonb_array_elements(p_payload->'items') loop
 qty:=(r->>'quantity_milli')::bigint/1000.0; a:=(r->>'sale_rate')::bigint;
 if (r->>'id')::uuid is null or exists(select 1 from public.bill_items bi where bi.id=(r->>'id')::uuid) or (r->>'shop_id')::uuid is distinct from d.shop_id or (r->>'bill_id')::uuid is distinct from bid or qty is null or qty<=0 or qty>999999.999 or a is null or a not between 1 and 999999999 or length(coalesce(trim(r->>'product_name'),'')) not between 1 and 300 or length(coalesce(trim(r->>'unit_name'),'')) not between 1 and 120 or (r->>'sort_order')::integer is distinct from i or (r->>'total_amount')::bigint is distinct from round(qty*a)::bigint then raise exception 'INVALID_ITEM'; end if;
 gross:=gross+round(qty*a)::bigint; i:=i+1;
 end loop;
 if gross not between 0 and 99999999999 or (ch->>'subtotal')::bigint is distinct from gross then raise exception 'BILL_TOTAL_MISMATCH'; end if;
 subtotal:=gross;
 before_row:=before_row||jsonb_build_object('items',(select coalesce(jsonb_agg(to_jsonb(bi) order by bi.sort_order,bi.id),'[]'::jsonb) from public.bill_items bi where bi.shop_id=d.shop_id and bi.bill_id=bid));
 elsif ch?'subtotal' and (ch->>'subtotal')::bigint is distinct from subtotal then raise exception 'INVALID_CORRECTION'; end if;
 discount:=(ch->>'discount')::bigint; total:=subtotal-discount;
 if discount is null or discount<0 or total<0 or (ch->>'total')::bigint is distinct from total then raise exception 'INVALID_CORRECTION'; end if;
 select sale_values.paid-coalesce(sum(f.amount),0) into paid from public.refunds f where f.shop_id=d.shop_id and f.bill_id=bid and f.return_id is null and f.status='confirmed';
 if p_payload?'additional_payment' and p_payload?'correction_refund' then raise exception 'INVALID_ADJUSTMENT'; end if;
 if p_payload?'additional_payment' or p_payload?'correction_refund' then
 h:=coalesce(p_payload->'additional_payment',p_payload->'correction_refund');
 a:=(h->>'amount')::bigint; day:=(h->>'business_date')::date;
 if jsonb_typeof(h) is distinct from 'object' or (h->>'id')::uuid is null or a is null or a not between 1 and 99999999999 or (h->>'shop_id')::uuid is distinct from d.shop_id or (h->>'device_id')::uuid is distinct from d.id or (h->>'bill_id')::uuid is distinct from bid or coalesce(h->>'payment_method','') not in ('cash','online') or day is null or day<bill.business_date or day>(now() at time zone 'Asia/Karachi')::date or (h->>'created_at')::timestamptz is null or ((h->>'created_at')::timestamptz at time zone 'Asia/Karachi')::date<>day then raise exception 'INVALID_ADJUSTMENT'; end if;
 if p_payload?'additional_payment' then recovered:=a; else credit:=a; end if;
 end if;
 if paid<0 or credit<>greatest(0,paid-total) or recovered>greatest(0,total-paid) or (bill.customer_id is null and total<>paid+recovered-credit) then raise exception 'INVALID_ADJUSTMENT'; end if;
 end if;
 if bill.customer_id is not null and lite_private.customer_due(d.shop_id,bill.customer_id)+total-bill.total-recovered+credit<0 then raise exception 'BALANCE_CONFLICT'; end if;
 if p_operation_type='cancel_bill' then
 update public.bills set status='cancelled',cancelled_at=stamp,cancellation_reason=trim(p_payload->>'reason'),updated_at=stamp,version=expected+1 where shop_id=d.shop_id and id=bid;
 else
 if p_payload?'items' then
 delete from public.bill_items where shop_id=d.shop_id and bill_id=bid;
 for r in select value from jsonb_array_elements(p_payload->'items') loop
 insert into public.bill_items(id,shop_id,bill_id,variant_id,product_name,unit_name,brand_name,size,color,grade,quantity,unit_rate,line_total,sort_order,created_at,updated_at) values((r->>'id')::uuid,d.shop_id,bid,(r->>'product_variant_id')::uuid,r->>'product_name',r->>'unit_name',r->>'brand_name',r->>'size',r->>'color',r->>'grade',(r->>'quantity_milli')::bigint/1000.0,(r->>'sale_rate')::bigint,(r->>'total_amount')::bigint,(r->>'sort_order')::integer,stamp,stamp);
 end loop;
 ch:=ch||jsonb_build_object('items',p_payload->'items');
 end if;
 if recovered>0 then
 insert into public.bill_payments(id,shop_id,bill_id,device_id,business_date,amount,payment_method,notes,status,created_at,updated_at) values((h->>'id')::uuid,d.shop_id,bid,d.id,day,recovered,h->>'payment_method','Sale correction','confirmed',(h->>'created_at')::timestamptz,stamp);
 ch:=ch||jsonb_build_object('additional_payment',h);
 end if;
 if credit>0 then
 insert into public.refunds(id,shop_id,bill_id,return_id,device_id,business_date,amount,payment_method,notes,status,created_at,updated_at) values((h->>'id')::uuid,d.shop_id,bid,null,d.id,day,credit,h->>'payment_method','Sale correction','confirmed',(h->>'created_at')::timestamptz,stamp);
 ch:=ch||jsonb_build_object('correction_refund',h);
 end if;
 update public.bills set subtotal=sale_values.subtotal,discount=sale_values.discount,total=sale_values.total,updated_at=stamp,version=expected+1 where shop_id=d.shop_id and id=bid;
 end if;
 insert into public.audit_history(id,shop_id,device_id,entity_type,entity_id,action,before_data,after_data,reason) values((p_payload->>'audit_id')::uuid,d.shop_id,d.id,'bill',bid,p_operation_type,before_row,ch,p_payload->>'reason'); else
 h:=p_payload->'return'; rid:=p_entity_id; bid:=(h->>'bill_id')::uuid; expected:=(p_payload->>'expected_bill_version')::bigint; day:=(h->>'business_date')::date; stamp:=(h->>'created_at')::timestamptz; total:=(h->>'total')::bigint; credit:=(h->>'credit_offset')::bigint;
 select * into bill from public.bills where shop_id=d.shop_id and id=bid and status='confirmed' for update;
 if not found or expected is distinct from bill.version then raise exception 'VERSION_CONFLICT'; end if;
 if (h->>'id')::uuid is distinct from rid or (h->>'shop_id')::uuid is distinct from d.shop_id or (h->>'device_id')::uuid is distinct from d.id or day is null or day<bill.business_date or day>(now() at time zone 'Asia/Karachi')::date or stamp is null or (stamp at time zone 'Asia/Karachi')::date<>day or total is null or total not between 0 and 99999999999 or credit is null or credit not between 0 and total or jsonb_typeof(p_payload->'items') is distinct from 'array' or jsonb_array_length(p_payload->'items') not between 1 and 100 or jsonb_typeof(p_payload->'refunds') is distinct from 'array' or jsonb_array_length(p_payload->'refunds')>2 then raise exception 'INVALID_RETURN'; end if;
 if exists(select 1 from public.painter_commissions where shop_id=d.shop_id and bill_id=bid and status='confirmed' and amount>0) then raise exception 'COMMISSION_RETURN_UNSUPPORTED'; end if;
 select coalesce(sum(amount),0) into paid from public.bill_payments where shop_id=d.shop_id and bill_id=bid and status='confirmed';
 select coalesce(sum(credit_offset),0) into credited from public.returns where shop_id=d.shop_id and bill_id=bid and status='confirmed';
 select coalesce(sum(amount),0) into refunded from public.refunds where shop_id=d.shop_id and bill_id=bid and status='confirmed';
 if credit>greatest(0,bill.total-paid-credited+coalesce((select sum(f.amount) from public.refunds f where f.shop_id=d.shop_id and f.bill_id=bid and f.return_id is null and f.status='confirmed'),0)) or (credit>0 and (bill.customer_id is null or credit>lite_private.customer_due(d.shop_id,bill.customer_id))) then raise exception 'BALANCE_CONFLICT'; end if;
 gross:=0;
 for r in select value from jsonb_array_elements(p_payload->'refunds') loop
 a:=(r->>'amount')::bigint;
 if a is null or a not between 1 and 99999999999 or coalesce(r->>'payment_method','') not in ('cash','online') or (r->>'shop_id')::uuid is distinct from d.shop_id or (r->>'device_id')::uuid is distinct from d.id or (r->>'return_id')::uuid is distinct from rid or (r->>'bill_id')::uuid is distinct from bid or (r->>'business_date')::date is distinct from day then raise exception 'INVALID_REFUND'; end if;
 gross:=gross+a;
 end loop;
 if gross+credit>total or gross>paid-refunded then raise exception 'REFUND_CONFLICT'; end if;
 if (select count(distinct value->>'bill_item_id') from jsonb_array_elements(p_payload->'items'))<>jsonb_array_length(p_payload->'items') then raise exception 'DUPLICATE_RETURN_ITEM'; end if;
 insert into public.returns(id,shop_id,bill_id,device_id,business_date,total,credit_offset,notes,status,created_at,updated_at) values(rid,d.shop_id,bid,d.id,day,total,credit,h->>'notes','confirmed',stamp,stamp);
 gross:=0;
 for r in select value from jsonb_array_elements(p_payload->'items') loop
 select * into item from public.bill_items where shop_id=d.shop_id and bill_id=bid and id=(r->>'bill_item_id')::uuid;
 if not found or (r->>'shop_id')::uuid is distinct from d.shop_id or (r->>'bill_id')::uuid is distinct from bid or (r->>'return_id')::uuid is distinct from rid then raise exception 'INVALID_RETURN_ITEM'; end if;
 qty:=(r->>'quantity_milli')::bigint/1000.0;
 select coalesce(sum(line_total),0) into net from public.bill_items where shop_id=d.shop_id and bill_id=bid and (sort_order,id)<(item.sort_order,item.id);
 remaining:=case when bill.subtotal=0 then 0 else floor((net+item.line_total)::numeric*bill.total/bill.subtotal)-floor(net::numeric*bill.total/bill.subtotal) end;
 select item.quantity-coalesce(sum(ri.quantity),0),remaining-coalesce(sum(ri.amount),0) into remaining_qty,remaining from public.return_items ri join public.returns rr on rr.shop_id=ri.shop_id and rr.id=ri.return_id where ri.shop_id=d.shop_id and ri.bill_item_id=item.id and rr.status='confirmed';
 if qty is null or qty<=0 or qty>remaining_qty or remaining<0 then raise exception 'RETURN_QUANTITY_CONFLICT'; end if;
 a:=floor(remaining::numeric*qty/remaining_qty);
 if (r->>'amount')::bigint is distinct from a then raise exception 'RETURN_AMOUNT_CONFLICT'; end if;
 insert into public.return_items(id,shop_id,return_id,bill_id,bill_item_id,quantity,amount,created_at,updated_at) values((r->>'id')::uuid,d.shop_id,rid,bid,item.id,qty,a,stamp,stamp);
 gross:=gross+a;
 end loop;
 if gross<>total then raise exception 'RETURN_TOTAL_MISMATCH'; end if;
 for r in select value from jsonb_array_elements(p_payload->'refunds') loop
 insert into public.refunds(id,shop_id,bill_id,return_id,device_id,business_date,amount,payment_method,status,created_at,updated_at) values((r->>'id')::uuid,d.shop_id,bid,rid,d.id,day,(r->>'amount')::bigint,r->>'payment_method','confirmed',stamp,stamp);
 end loop;
 update public.bills set version=expected+1,updated_at=stamp where shop_id=d.shop_id and id=bid;
 end if;
 exception when unique_violation or foreign_key_violation or check_violation or not_null_violation or invalid_text_representation or numeric_value_out_of_range or datetime_field_overflow or invalid_datetime_format or raise_exception then return jsonb_build_object('status','conflict','reason',case when sqlstate='P0001' then sqlerrm else 'DATA_CONFLICT' end);
 end;
 result:=jsonb_build_object('status','synced','operation_id',p_operation_id,'entity_id',p_entity_id);
 insert into public.processed_operations(shop_id,device_id,operation_id,result) values(d.shop_id,d.id,p_operation_id,result||jsonb_build_object('fingerprint',fp));
 return result;
end; $function$;
