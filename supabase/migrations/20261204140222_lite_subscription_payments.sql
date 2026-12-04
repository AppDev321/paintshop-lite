alter table public.shop_subscriptions add column paid_at timestamptz, add column purchased_months integer not null default 1 check(purchased_months>=0), add column billing_anchor_day integer check(billing_anchor_day between 1 and 31);
create function public.admin_record_plan_payment(p_shop uuid,p_operation uuid,p_paid_date date,p_amount bigint,p_months integer,p_plan text,p_method text,p_reference text) returns void language plpgsql security definer set search_path='' as $$
declare v_previous public.shop_subscriptions%rowtype; v_existing public.shop_subscriptions%rowtype; v_start date; v_end date; v_anchor integer; v_month date; v_today date:=(now() at time zone 'Asia/Karachi')::date;
begin
 if auth.uid() is null or not exists(select 1 from public.super_admins where user_id=auth.uid() and is_active) or coalesce(auth.jwt()->>'aal','')<>'aal2' or coalesce(auth.jwt()->>'is_anonymous','false')='true' then raise exception 'ACCESS_DENIED' using errcode='42501'; end if;
 if p_operation is null or p_paid_date is null or p_paid_date>v_today or p_paid_date<date '2020-01-01' or p_amount is null or p_amount<0 or p_amount>99999999999 or p_plan is null or p_plan not in ('monthly','lifetime') or p_months is null or (p_plan='monthly' and p_months not in (1,2,3,6,12)) or (p_plan='lifetime' and p_months<>0) or p_method is null or p_method not in ('Cash','Bank','JazzCash','Easypaisa','Other') or length(coalesce(p_reference,''))>200 then raise exception 'INVALID_REQUEST'; end if;
 perform 1 from public.shops where id=p_shop for update;
 if not found then raise exception 'SHOP_NOT_FOUND'; end if;
 select * into v_existing from public.shop_subscriptions where renewal_operation_id=p_operation;
 if found then
 if v_existing.shop_id<>p_shop or v_existing.paid_amount<>p_amount or v_existing.plan<>p_plan or v_existing.purchased_months<>p_months or (v_existing.paid_at at time zone 'Asia/Karachi')::date<>p_paid_date or v_existing.payment_method is distinct from p_method or v_existing.payment_reference is distinct from nullif(trim(coalesce(p_reference,'')),'') then raise exception 'OPERATION_CONFLICT'; end if;
 return; end if;
 select * into v_previous from public.shop_subscriptions where shop_id=p_shop and status='active' order by created_at desc,id desc limit 1;
 if v_previous.paid_at is not null and p_paid_date<(v_previous.paid_at at time zone 'Asia/Karachi')::date then raise exception 'PAYMENT_DATE_CONFLICT'; end if;
 v_start:=p_paid_date; v_anchor:=extract(day from p_paid_date)::integer;
 if p_plan='monthly' then
 if v_previous.plan='monthly' and v_previous.expires_on>=p_paid_date then v_start:=v_previous.expires_on; v_anchor:=coalesce(v_previous.billing_anchor_day,extract(day from v_start)::integer); end if;
 v_month:=(date_trunc('month',v_start)::date+make_interval(months=>p_months))::date;
 v_end:=v_month+least(v_anchor,extract(day from (v_month+interval '1 month - 1 day'))::integer)-1;
 else v_end:=null; end if;
 insert into public.shop_subscriptions(shop_id,plan,starts_on,expires_on,paid_amount,paid_at,purchased_months,billing_anchor_day,payment_method,payment_reference,renewal_operation_id,status) values(p_shop,p_plan,v_start,v_end,p_amount,p_paid_date::timestamp at time zone 'Asia/Karachi',p_months,v_anchor,p_method,nullif(trim(coalesce(p_reference,'')),''),p_operation,'active');
end; $$;
revoke all on function public.admin_record_plan_payment(uuid,uuid,date,bigint,integer,text,text,text) from public,anon,authenticated;
grant execute on function public.admin_record_plan_payment(uuid,uuid,date,bigint,integer,text,text,text) to authenticated;