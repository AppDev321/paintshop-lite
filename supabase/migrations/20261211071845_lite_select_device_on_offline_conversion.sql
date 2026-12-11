create or replace function lite_private.convert_shop_offline(p_shop uuid, p_status text, p_keep_device uuid, p_expected_devices uuid[], p_sync_confirmed boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_mode text;
  v_active uuid[];
  v_expected uuid[];
begin
  if auth.uid() is null
    or coalesce(auth.jwt()->>'aal','') <> 'aal2'
    or coalesce(auth.jwt()->>'is_anonymous','false') <> 'false'
    or not exists (select 1 from public.super_admins where user_id=auth.uid() and is_active)
    or not exists (select 1 from auth.sessions where user_id=auth.uid() and id::text=auth.jwt()->>'session_id')
  then
    raise exception 'ACCESS_DENIED' using errcode='42501';
  end if;
  if p_sync_confirmed is distinct from true then raise exception 'SYNC_CONFIRMATION_REQUIRED'; end if;
  if p_status is null or p_status not in ('active','suspended','inactive') or p_expected_devices is null then
    raise exception 'INVALID_REQUEST';
  end if;
  select connectivity_mode into v_mode from public.shops where id=p_shop for update;
  if not found then raise exception 'SHOP_NOT_FOUND'; end if;
  if v_mode <> 'online_offline' then raise exception 'SHOP_MODE_CHANGED'; end if;
  select coalesce(array_agg(id order by id),array[]::uuid[]) into v_active
    from public.shop_devices where shop_id=p_shop and status='active';
  select coalesce(array_agg(x order by x),array[]::uuid[]) into v_expected
    from unnest(p_expected_devices) as t(x);
  if v_active is distinct from v_expected then raise exception 'DEVICE_LIST_CHANGED'; end if;
  if (cardinality(v_active)>0 and (p_keep_device is null or not (p_keep_device=any(v_active))))
    or (cardinality(v_active)=0 and p_keep_device is not null) then
    raise exception 'INVALID_KEEP_DEVICE';
  end if;
  update public.shop_devices set status='revoked',revoked_at=now(),
    license_revision=license_revision+1,updated_at=now(),version=version+1
    where shop_id=p_shop and status='active' and id is distinct from p_keep_device;
  perform public.admin_manage_shop_access(p_shop,p_status,'offline_only',1);
end;
$$;
revoke all on function lite_private.convert_shop_offline(uuid,text,uuid,uuid[],boolean) from public,anon,authenticated,service_role;
grant execute on function lite_private.convert_shop_offline(uuid,text,uuid,uuid[],boolean) to authenticated;

create or replace function public.admin_convert_shop_offline(p_shop uuid,p_status text,p_keep_device uuid,p_expected_devices uuid[],p_sync_confirmed boolean)
returns void
language sql
security invoker
set search_path = ''
begin atomic
  select lite_private.convert_shop_offline(p_shop,p_status,p_keep_device,p_expected_devices,p_sync_confirmed);
end;
revoke all on function public.admin_convert_shop_offline(uuid,text,uuid,uuid[],boolean) from public,anon,authenticated,service_role;
grant execute on function public.admin_convert_shop_offline(uuid,text,uuid,uuid[],boolean) to authenticated;
