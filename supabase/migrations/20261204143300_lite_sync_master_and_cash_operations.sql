create function lite_private.create_shop_owner() returns trigger language plpgsql security definer set search_path='' as $$
begin
 insert into public.workers(id,shop_id,name,phone,role) values(new.id,new.id,new.owner_name,new.phone,'owner');
 return new;
end; $$;
revoke all on function lite_private.create_shop_owner() from public,anon,authenticated;
create trigger lite_create_owner after insert on public.shops for each row execute function lite_private.create_shop_owner();
create function public.lite_sync_push(p_installation_id uuid,p_operation_id uuid,p_operation_type text,p_entity_id uuid,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare d public.shop_devices%rowtype; stored public.processed_operations%rowtype; fingerprint text; result jsonb; t text; v bigint; n text; ph text; a bigint; method text; day date; party uuid; expected bigint; ts timestamptz; description text; b boolean; changed integer; unit_id uuid; brand_id uuid; cat_id uuid; product_id uuid; lookup_id uuid; lookup_name text; lookup_table text;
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
 unit_id:=(p_payload->>'unit_id')::uuid; brand_id:=(p_payload->>'brand_id')::uuid; cat_id:=(p_payload->>'category_id')::uuid; product_id:=(p_payload->>'product_id')::uuid;
 a:=(p_payload->>'sale_rate')::bigint; b:=(p_payload->>'is_active')::boolean;
 if unit_id is null or product_id is null or n is null or length(n) not between 1 and 120 or b is null or (a is not null and (a<=0 or a>99999999999)) then raise exception 'INVALID_PRODUCT'; end if;
 for lookup_table,lookup_id,lookup_name in select * from (values ('product_units',unit_id,trim(p_payload->>'unit')),('product_brands',brand_id,trim(p_payload->>'brand')),('product_categories',cat_id,trim(p_payload->>'category'))) as x(t,id,n) loop
 if lookup_id is null then continue; end if;
 if lookup_name is null or length(lookup_name) not between 1 and 120 then raise exception 'INVALID_CATALOGUE'; end if;
 execute format('insert into public.%I(id,shop_id,name) values($1,$2,$3) on conflict(id) do nothing',lookup_table) using lookup_id,d.shop_id,lookup_name;
 execute format('select count(*) from public.%I where id=$1 and shop_id=$2 and lower(trim(name))=lower(trim($3))',lookup_table) into changed using lookup_id,d.shop_id,lookup_name;
 if changed<>1 then raise exception 'CATALOGUE_CONFLICT'; end if;
 end loop;
 insert into public.products(id,shop_id,name,brand_id,category_id) values(product_id,d.shop_id,n,brand_id,cat_id) on conflict(id) do nothing;
 if not exists(select 1 from public.products x where x.id=product_id and x.shop_id=d.shop_id and lower(trim(x.name))=lower(n) and x.brand_id is not distinct from brand_id and x.category_id is not distinct from cat_id) then raise exception 'CATALOGUE_CONFLICT'; end if;
 if exists(select 1 from public.product_variants x where x.shop_id=d.shop_id and x.id<>p_entity_id and x.product_id=product_id and x.unit_id=unit_id and lower(trim(coalesce(x.size,'')))=lower(trim(coalesce(p_payload->>'size',''))) and lower(trim(coalesce(x.color,'')))=lower(trim(coalesce(p_payload->>'color',''))) and lower(trim(coalesce(x.grade,'')))=lower(trim(coalesce(p_payload->>'grade',''))) and x.packing_value_milli is null) then raise exception 'DUPLICATE_PRODUCT'; end if;
 if p_operation_type='create_product' and v=1 then
 insert into public.product_variants(id,shop_id,product_id,unit_id,size,color,grade,sale_rate,is_active) values(p_entity_id,d.shop_id,product_id,unit_id,p_payload->>'size',p_payload->>'color',p_payload->>'grade',a,b);
 elsif p_operation_type='edit_product' and v>=2 then
 update public.product_variants x set product_id=lite_sync_push.product_id,unit_id=lite_sync_push.unit_id,size=p_payload->>'size',color=p_payload->>'color',grade=p_payload->>'grade',sale_rate=a,is_active=b,updated_at=ts,version=v where x.shop_id=d.shop_id and x.id=p_entity_id and x.version=v-1;
 get diagnostics changed=row_count; if changed<>1 then raise exception 'VERSION_CONFLICT'; end if;
 else raise exception 'INVALID_VERSION'; end if;
 when p_operation_type in ('create_expense','add_previous_due','recover_customer','pay_painter') then
 a:=(p_payload->>'amount')::bigint; method:=p_payload->>'payment_method'; day:=(p_payload->>'business_date')::date;
 if a is null or a<1 or a>99999999999 or day is null or day>(now() at time zone 'Asia/Karachi')::date or (p_operation_type<>'add_previous_due' and (method is null or method not in ('cash','online'))) then raise exception 'INVALID_TRANSACTION'; end if;
 if p_operation_type='create_expense' then
 description:=trim(p_payload->>'description'); if description is null or length(description) not between 1 and 300 then raise exception 'INVALID_EXPENSE'; end if;
 insert into public.expenses(id,shop_id,device_id,amount,description,payment_method,business_date,status) values(p_entity_id,d.shop_id,d.id,a,description,method,day,'confirmed');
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
 expected:=(p_payload->>'expected_version')::bigint; description:=trim(p_payload->'changes'->>'description');
 if expected is null or expected<1 or description is null or length(description) not between 1 and 300 then raise exception 'INVALID_EXPENSE'; end if;
 update public.expenses set description=lite_sync_push.description,updated_at=ts,version=expected+1 where shop_id=d.shop_id and id=p_entity_id and version=expected and status='confirmed';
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
revoke all on function public.lite_sync_push(uuid,uuid,text,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.lite_sync_push(uuid,uuid,text,uuid,jsonb) to authenticated;