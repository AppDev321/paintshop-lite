create or replace function public.lite_sync_push(p_installation_id uuid,p_operation_id uuid,p_operation_type text,p_entity_id uuid,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare d public.shop_devices%rowtype; stored public.processed_operations%rowtype; fingerprint text; result jsonb; t text; v bigint; n text; ph text; a bigint; method text; day date; party uuid; expected bigint; ts timestamptz; v_description text; b boolean; changed integer; v_unit_id uuid; v_brand_id uuid; cat_id uuid; v_product_id uuid; lookup_id uuid; lookup_name text; lookup_table text;
begin
 d:=lite_private.sync_device(p_installation_id);
 if p_operation_id is null or p_entity_id is null or p_operation_type is null or jsonb_typeof(p_payload) is distinct from 'object' or octet_length(p_payload::text)>262144 then raise exception 'INVALID_OPERATION'; end if;
 fingerprint:=encode(extensions.digest(jsonb_build_array(p_operation_type,p_entity_id,p_payload)::text,'sha256'),'hex');
 select * into stored from public.processed_operations where shop_id=d.shop_id and operation_id=p_operation_id;
 if found then
 if stored.device_id<>d.id or stored.result->>'fingerprint' is distinct from fingerprint then return jsonb_build_object('status','conflict','reason','OPERATION_ID_CONFLICT'); end if;
 return stored.result-'fingerprint'; end if;
 if p_payload?'shop_id' and (p_payload->>'shop_id')::uuid is distinct from d.shop_id then raise exception 'SHOP_MISMATCH'; end if;
 if p_payload?'device_id' and (p_payload->>'device_id')::uuid is distinct from d.id then raise exception 'DEVICE_MISMATCH'; end if;
 if p_payload?'id' and (p_payload->>'id')::uuid is distinct from p_entity_id then raise exception 'ENTITY_MISMATCH'; end if;
 v:=coalesce((p_payload->>'version')::bigint,1);
 ts:=now();
 n:=trim(p_payload->>'name'); ph:=nullif(trim(p_payload->>'phone'),'');
 begin
 case
 when p_operation_type in ('create_customer','edit_customer','create_painter','edit_painter','create_worker','edit_worker','worker_status') then
 t:=case when p_operation_type like '%customer' then 'customers' when p_operation_type like '%painter' then 'painters' else 'workers' end;
 if p_operation_type<>'worker_status' and (n is null or length(n) not between 1 and 120 or (ph is not null and length(ph)>40) or (t='customers' and (ph is null or ph!~'^03[0-9]{9}$'))) then raise exception 'INVALID_PERSON'; end if;
 if p_operation_type='worker_status' then
 if p_payload->>'status' not in ('active','inactive') or p_payload->>'status' is null or v<2 then raise exception 'INVALID_STATUS'; end if;
 update public.workers set is_active=(p_payload->>'status'='active'),updated_at=ts,version=v where shop_id=d.shop_id and id=p_entity_id and version=v-1 and role='worker';
 get diagnostics changed=row_count;
 elsif p_operation_type like 'create_%' then
 if v<>1 then raise exception 'INVALID_VERSION'; end if;
 if t='workers' then
 if p_payload->>'role' is distinct from 'worker' or p_payload->>'status' is distinct from 'active' then raise exception 'INVALID_WORKER'; end if;
 insert into public.workers(id,shop_id,name,phone,role) values(p_entity_id,d.shop_id,n,ph,'worker');
 else
 if ph is not null then
 execute format('select count(*) from public.%I where shop_id=$1 and phone=$2',t) into changed using d.shop_id,ph;
 if changed>0 then raise exception 'DUPLICATE_PERSON'; end if;
 end if;
 execute format('insert into public.%I(id,shop_id,name,phone) values($1,$2,$3,$4)',t) using p_entity_id,d.shop_id,n,ph;
 end if; changed:=1;
 else
 if v<2 then raise exception 'INVALID_VERSION'; end if;
 if t<>'workers' and ph is not null then
 execute format('select count(*) from public.%I where shop_id=$1 and phone=$2 and id<>$3',t) into changed using d.shop_id,ph,p_entity_id;
 if changed>0 then raise exception 'DUPLICATE_PERSON'; end if;
 end if;
 execute format('update public.%I set name=$1,phone=$2,updated_at=$3,version=$4 where shop_id=$5 and id=$6 and version=$4-1 and is_active',t) using n,ph,ts,v,d.shop_id,p_entity_id;
 get diagnostics changed=row_count;
 end if;
 if changed<>1 then raise exception 'VERSION_CONFLICT'; end if;
 when p_operation_type in ('create_product','edit_product') then
 v_unit_id:=(p_payload->>'unit_id')::uuid; v_brand_id:=(p_payload->>'brand_id')::uuid; cat_id:=(p_payload->>'category_id')::uuid; v_product_id:=(p_payload->>'product_id')::uuid;
 a:=(p_payload->>'sale_rate')::bigint; b:=(p_payload->>'is_active')::boolean;
 if v_unit_id is null or v_product_id is null or n is null or length(n) not between 1 and 120 or b is null or (a is not null and (a<=0 or a>99999999999)) then raise exception 'INVALID_PRODUCT'; end if;
 for lookup_table,lookup_id,lookup_name in select * from (values ('product_units',v_unit_id,trim(p_payload->>'unit')),('product_brands',v_brand_id,trim(p_payload->>'brand')),('product_categories',cat_id,trim(p_payload->>'category'))) as x(t,id,n) loop
 if lookup_id is null then continue; end if;
 if lookup_name is null or length(lookup_name) not between 1 and 120 then raise exception 'INVALID_CATALOGUE'; end if;
 execute format('insert into public.%I(id,shop_id,name) values($1,$2,$3) on conflict(id) do nothing',lookup_table) using lookup_id,d.shop_id,lookup_name;
 execute format('select count(*) from public.%I where id=$1 and shop_id=$2 and lower(trim(name))=lower(trim($3))',lookup_table) into changed using lookup_id,d.shop_id,lookup_name;
 if changed<>1 then raise exception 'CATALOGUE_CONFLICT'; end if;
 end loop;
 insert into public.products(id,shop_id,name,brand_id,category_id) values(v_product_id,d.shop_id,n,v_brand_id,cat_id) on conflict(id) do nothing;
 if not exists(select 1 from public.products x where x.id=v_product_id and x.shop_id=d.shop_id and lower(trim(x.name))=lower(n) and x.brand_id is not distinct from v_brand_id and x.category_id is not distinct from cat_id) then raise exception 'CATALOGUE_CONFLICT'; end if;
 if exists(select 1 from public.product_variants x where x.shop_id=d.shop_id and x.id<>p_entity_id and x.product_id=v_product_id and x.unit_id=v_unit_id and lower(trim(coalesce(x.size,'')))=lower(trim(coalesce(p_payload->>'size',''))) and lower(trim(coalesce(x.color,'')))=lower(trim(coalesce(p_payload->>'color',''))) and lower(trim(coalesce(x.grade,'')))=lower(trim(coalesce(p_payload->>'grade',''))) and x.packing_value_milli is null) then raise exception 'DUPLICATE_PRODUCT'; end if;
 if p_operation_type='create_product' and v=1 then
 insert into public.product_variants(id,shop_id,product_id,unit_id,size,color,grade,sale_rate,is_active) values(p_entity_id,d.shop_id,v_product_id,v_unit_id,p_payload->>'size',p_payload->>'color',p_payload->>'grade',a,b);
 elsif p_operation_type='edit_product' and v>=2 then
 update public.product_variants x set product_id=v_product_id,unit_id=v_unit_id,size=p_payload->>'size',color=p_payload->>'color',grade=p_payload->>'grade',sale_rate=a,is_active=b,updated_at=ts,version=v where x.shop_id=d.shop_id and x.id=p_entity_id and x.version=v-1;
 get diagnostics changed=row_count; if changed<>1 then raise exception 'VERSION_CONFLICT'; end if;
 else raise exception 'INVALID_VERSION'; end if;
 when p_operation_type in ('create_expense','add_previous_due','recover_customer','pay_painter') then
 a:=(p_payload->>'amount')::bigint; method:=p_payload->>'payment_method'; day:=(p_payload->>'business_date')::date;
 if a is null or a<1 or a>99999999999 or day is null or day>(now() at time zone 'Asia/Karachi')::date or (p_operation_type<>'add_previous_due' and (method is null or method not in ('cash','online'))) then raise exception 'INVALID_TRANSACTION'; end if;
 if p_operation_type='create_expense' then
 v_description:=trim(p_payload->>'description'); if v_description is null or length(v_description) not between 1 and 300 then raise exception 'INVALID_EXPENSE'; end if;
 insert into public.expenses(id,shop_id,device_id,amount,description,payment_method,business_date,status) values(p_entity_id,d.shop_id,d.id,a,v_description,method,day,'confirmed');
 elsif p_operation_type='pay_painter' then
 party:=(p_payload->>'painter_id')::uuid;
 if not exists(select 1 from public.painters where shop_id=d.shop_id and id=party and is_active) then raise exception 'PAINTER_NOT_FOUND'; end if;
 if a>coalesce((select sum(amount) from public.painter_commissions where shop_id=d.shop_id and painter_id=party and status='confirmed'),0)-coalesce((select sum(amount) from public.painter_payments where shop_id=d.shop_id and painter_id=party and status='confirmed'),0) then raise exception 'BALANCE_CONFLICT'; end if;
 insert into public.painter_payments(id,shop_id,device_id,painter_id,amount,payment_method,business_date,notes,status) values(p_entity_id,d.shop_id,d.id,party,a,method,day,p_payload->>'notes','confirmed');
 else
 party:=(p_payload->>'customer_id')::uuid;
 if not exists(select 1 from public.customers where shop_id=d.shop_id and id=party and is_active) then raise exception 'CUSTOMER_NOT_FOUND'; end if;
 if p_operation_type='recover_customer' then
 if a>coalesce((select sum(amount) from public.customer_previous_dues where shop_id=d.shop_id and customer_id=party and status='confirmed'),0)+coalesce((select sum(total) from public.bills where shop_id=d.shop_id and customer_id=party and status='confirmed'),0)-coalesce((select sum(bp.amount) from public.bill_payments bp join public.bills b on b.shop_id=bp.shop_id and b.id=bp.bill_id where b.shop_id=d.shop_id and b.customer_id=party and b.status='confirmed' and bp.status='confirmed'),0)-coalesce((select sum(amount) from public.customer_payments where shop_id=d.shop_id and customer_id=party and status='confirmed'),0)-coalesce((select sum(r.credit_offset) from public.returns r join public.bills b on b.shop_id=r.shop_id and b.id=r.bill_id where b.shop_id=d.shop_id and b.customer_id=party and b.status='confirmed' and r.status='confirmed'),0) then raise exception 'BALANCE_CONFLICT'; end if;
 insert into public.customer_payments(id,shop_id,device_id,customer_id,amount,payment_method,business_date,notes,status) values(p_entity_id,d.shop_id,d.id,party,a,method,day,p_payload->>'notes','confirmed');
 else
 insert into public.customer_previous_dues(id,shop_id,device_id,customer_id,amount,business_date,notes,status) values(p_entity_id,d.shop_id,d.id,party,a,day,p_payload->>'notes','confirmed');
 end if; end if;
 when p_operation_type='edit_expense' then
 expected:=(p_payload->>'expected_version')::bigint; v_description:=trim(p_payload->'changes'->>'description');
 if expected is null or expected<1 or v_description is null or length(v_description) not between 1 and 300 then raise exception 'INVALID_EXPENSE'; end if;
 update public.expenses set description=v_description,updated_at=ts,version=expected+1 where shop_id=d.shop_id and id=p_entity_id and version=expected and status='confirmed';
 get diagnostics changed=row_count; if changed<>1 then raise exception 'VERSION_CONFLICT'; end if;
 else return jsonb_build_object('status','unsupported','reason','OPERATION_NOT_IMPLEMENTED');
 end case;
 exception when unique_violation or foreign_key_violation or check_violation or not_null_violation or invalid_text_representation or raise_exception then
 return jsonb_build_object('status','conflict','reason',case when sqlstate='P0001' then sqlerrm else 'DATA_CONFLICT' end);
 end;
 result:=jsonb_build_object('status','synced','operation_id',p_operation_id,'entity_id',p_entity_id);
 insert into public.processed_operations(shop_id,device_id,operation_id,result) values(d.shop_id,d.id,p_operation_id,result||jsonb_build_object('fingerprint',fingerprint));
 return result;
end; $$;

create or replace function public.lite_sync_sales_push(p_installation_id uuid,p_operation_id uuid,p_operation_type text,p_entity_id uuid,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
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
 if exists(select 1 from public.returns where shop_id=d.shop_id and bill_id=bid and status='confirmed') or exists(select 1 from public.refunds where shop_id=d.shop_id and bill_id=bid and status='confirmed') or exists(select 1 from public.painter_commissions where shop_id=d.shop_id and bill_id=bid and status='confirmed' and amount>0) then raise exception 'LINKED_TRANSACTION_CONFLICT'; end if;
 select coalesce(sum(amount),0) into paid from public.bill_payments where shop_id=d.shop_id and bill_id=bid and status='confirmed';
 before_row:=to_jsonb(bill); stamp:=now();
 if p_operation_type='cancel_bill' then
 if paid<>0 or length(coalesce(trim(p_payload->>'reason'),'')) not between 1 and 300 then raise exception 'INVALID_CANCELLATION'; end if;
 total:=0;
 else
 discount:=(ch->>'discount')::bigint; total:=bill.subtotal-discount;
 if discount is null or discount<0 or total<paid or (ch->>'total')::bigint is distinct from total or (bill.customer_id is null and total<>paid) then raise exception 'INVALID_CORRECTION'; end if;
 end if;
 if bill.customer_id is not null and total<bill.total and bill.total-total>lite_private.customer_due(d.shop_id,bill.customer_id) then raise exception 'BALANCE_CONFLICT'; end if;
 if p_operation_type='cancel_bill' then
 update public.bills set status='cancelled',cancelled_at=stamp,cancellation_reason=trim(p_payload->>'reason'),updated_at=stamp,version=expected+1 where shop_id=d.shop_id and id=bid;
 else
 update public.bills set discount=sale_values.discount,total=sale_values.total,updated_at=stamp,version=expected+1 where shop_id=d.shop_id and id=bid;
 end if;
 insert into public.audit_history(id,shop_id,device_id,entity_type,entity_id,action,before_data,after_data,reason) values((p_payload->>'audit_id')::uuid,d.shop_id,d.id,'bill',bid,p_operation_type,before_row,ch,p_payload->>'reason');
 else
 h:=p_payload->'return'; rid:=p_entity_id; bid:=(h->>'bill_id')::uuid; expected:=(p_payload->>'expected_bill_version')::bigint; day:=(h->>'business_date')::date; stamp:=(h->>'created_at')::timestamptz; total:=(h->>'total')::bigint; credit:=(h->>'credit_offset')::bigint;
 select * into bill from public.bills where shop_id=d.shop_id and id=bid and status='confirmed' for update;
 if not found or expected is distinct from bill.version then raise exception 'VERSION_CONFLICT'; end if;
 if (h->>'id')::uuid is distinct from rid or (h->>'shop_id')::uuid is distinct from d.shop_id or (h->>'device_id')::uuid is distinct from d.id or day is null or day<bill.business_date or day>(now() at time zone 'Asia/Karachi')::date or stamp is null or (stamp at time zone 'Asia/Karachi')::date<>day or total is null or total not between 0 and 99999999999 or credit is null or credit not between 0 and total or jsonb_typeof(p_payload->'items') is distinct from 'array' or jsonb_array_length(p_payload->'items') not between 1 and 100 or jsonb_typeof(p_payload->'refunds') is distinct from 'array' or jsonb_array_length(p_payload->'refunds')>2 then raise exception 'INVALID_RETURN'; end if;
 if exists(select 1 from public.painter_commissions where shop_id=d.shop_id and bill_id=bid and status='confirmed' and amount>0) then raise exception 'COMMISSION_RETURN_UNSUPPORTED'; end if;
 select coalesce(sum(amount),0) into paid from public.bill_payments where shop_id=d.shop_id and bill_id=bid and status='confirmed';
 select coalesce(sum(credit_offset),0) into credited from public.returns where shop_id=d.shop_id and bill_id=bid and status='confirmed';
 select coalesce(sum(amount),0) into refunded from public.refunds where shop_id=d.shop_id and bill_id=bid and status='confirmed';
 if credit>greatest(0,bill.total-paid-credited) or (credit>0 and (bill.customer_id is null or credit>lite_private.customer_due(d.shop_id,bill.customer_id))) then raise exception 'BALANCE_CONFLICT'; end if;
 gross:=0;
 for r in select value from jsonb_array_elements(p_payload->'refunds') loop
 a:=(r->>'amount')::bigint;
 if a is null or a not between 1 and 99999999999 or coalesce(r->>'payment_method','') not in ('cash','online') or (r->>'shop_id')::uuid is distinct from d.shop_id or (r->>'device_id')::uuid is distinct from d.id or (r->>'return_id')::uuid is distinct from rid or (r->>'bill_id')::uuid is distinct from bid or (r->>'business_date')::date is distinct from day then raise exception 'INVALID_REFUND'; end if;
 gross:=gross+a;
 end loop;
 if gross+credit<>total or gross>paid-refunded then raise exception 'REFUND_CONFLICT'; end if;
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
end; $$;
