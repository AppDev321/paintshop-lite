create or replace function lite_private.delete_shop_permanently(p_shop uuid, p_shop_name text, p_confirmation text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_name text;
  v_users uuid[];
begin
  if auth.uid() is null
     or coalesce(auth.jwt()->>'aal','') <> 'aal2'
     or coalesce(auth.jwt()->>'is_anonymous','false') <> 'false'
     or not exists (select 1 from public.super_admins where user_id=auth.uid() and is_active)
     or not exists (select 1 from auth.sessions where user_id=auth.uid() and id::text=auth.jwt()->>'session_id')
  then
    raise exception 'ACCESS_DENIED' using errcode='42501';
  end if;
  if p_shop is null or p_confirmation is distinct from 'DELETE' then
    raise exception 'CONFIRMATION_REQUIRED' using errcode='22023';
  end if;
  select name into v_name from public.shops where id=p_shop for update;
  if not found then raise exception 'SHOP_NOT_FOUND'; end if;
  if v_name is distinct from p_shop_name then raise exception 'SHOP_CHANGED'; end if;

  select coalesce(array_agg(distinct auth_user_id),array[]::uuid[]) into v_users
    from public.shop_devices where shop_id=p_shop and auth_user_id is not null;

  delete from public.audit_history where shop_id=p_shop;
  delete from public.processed_operations where shop_id=p_shop;
  delete from public.refunds where shop_id=p_shop;
  delete from public.return_items where shop_id=p_shop;
  delete from public.returns where shop_id=p_shop;
  delete from public.bill_payments where shop_id=p_shop;
  delete from public.customer_payments where shop_id=p_shop;
  delete from public.customer_previous_dues where shop_id=p_shop;
  delete from public.painter_commissions where shop_id=p_shop;
  delete from public.painter_payments where shop_id=p_shop;
  delete from public.expenses where shop_id=p_shop;
  delete from public.bill_items where shop_id=p_shop;
  delete from public.bills where shop_id=p_shop;
  delete from public.product_variants where shop_id=p_shop;
  delete from public.products where shop_id=p_shop;
  delete from public.product_brands where shop_id=p_shop;
  delete from public.product_categories where shop_id=p_shop;
  delete from public.product_units where shop_id=p_shop;
  delete from public.customers where shop_id=p_shop;
  delete from public.painters where shop_id=p_shop;
  delete from public.workers where shop_id=p_shop;
  delete from public.shop_settings where shop_id=p_shop;
  delete from public.device_activation_codes where shop_id=p_shop;
  delete from public.shop_devices where shop_id=p_shop;
  delete from public.shop_subscriptions where shop_id=p_shop;
  delete from public.change_log where shop_id=p_shop;
  delete from public.shops where id=p_shop;

  delete from auth.users u
    where u.id=any(v_users) and u.is_anonymous
      and not exists (select 1 from public.shop_devices d where d.auth_user_id=u.id)
      and not exists (select 1 from public.super_admins a where a.user_id=u.id)
      and not exists (select 1 from public.audit_history a where a.admin_user_id=u.id)
      and not exists (select 1 from storage.objects o where o.owner=u.id or o.owner_id=u.id::text);
end;
$$;

revoke all on function lite_private.delete_shop_permanently(uuid,text,text) from public, anon, authenticated, service_role;
grant execute on function lite_private.delete_shop_permanently(uuid,text,text) to authenticated;

create or replace function public.admin_delete_shop_permanently(p_shop uuid, p_shop_name text, p_confirmation text)
returns void
language sql
security invoker
set search_path = ''
begin atomic
  select lite_private.delete_shop_permanently(p_shop,p_shop_name,p_confirmation);
end;

revoke all on function public.admin_delete_shop_permanently(uuid,text,text) from public, anon, authenticated, service_role;
grant execute on function public.admin_delete_shop_permanently(uuid,text,text) to authenticated;
