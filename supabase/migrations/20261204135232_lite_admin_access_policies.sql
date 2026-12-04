grant select (user_id,is_active) on public.super_admins to authenticated;
create policy lite_admin_self on public.super_admins for select to authenticated using (user_id=(select auth.uid()) and is_active and coalesce((select auth.jwt())->>'is_anonymous','false')='false');
create function public.admin_access() returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object('status',case when auth.uid() is null then 'signed_out' when not exists(select 1 from public.super_admins where user_id=auth.uid() and is_active) then 'denied' when coalesce(auth.jwt()->>'aal','') <> 'aal2' then 'mfa_required' else 'authorized' end);
$$;
revoke all on function public.admin_access() from public,anon;
grant execute on function public.admin_access() to authenticated;
grant select on public.shops,public.shop_devices,public.shop_subscriptions to authenticated;
grant insert(name,owner_name,phone,address,connectivity_mode,max_devices),update(name,owner_name,phone,address) on public.shops to authenticated;
create policy lite_admin_read_shops on public.shops for select to authenticated using ((select public.admin_access()->>'status')='authorized');
create policy lite_admin_insert_shops on public.shops for insert to authenticated with check ((select public.admin_access()->>'status')='authorized' and status='active' and length(trim(name)) between 1 and 120 and length(trim(owner_name)) between 1 and 120 and phone ~ '^(03[0-9]{9}|[+]923[0-9]{9})$' and length(coalesce(address,''))<=300 and (connectivity_mode<>'offline_only' or max_devices=1));
create policy lite_admin_update_shops on public.shops for update to authenticated using ((select public.admin_access()->>'status')='authorized') with check ((select public.admin_access()->>'status')='authorized' and length(trim(name)) between 1 and 120 and length(trim(owner_name)) between 1 and 120 and phone ~ '^(03[0-9]{9}|[+]923[0-9]{9})$' and length(coalesce(address,''))<=300);
create policy lite_admin_read_devices on public.shop_devices for select to authenticated using ((select public.admin_access()->>'status')='authorized');
create policy lite_admin_read_subscriptions on public.shop_subscriptions for select to authenticated using ((select public.admin_access()->>'status')='authorized');