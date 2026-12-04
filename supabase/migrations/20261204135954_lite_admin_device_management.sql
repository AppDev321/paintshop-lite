create function public.admin_manage_shop_access(p_shop uuid,p_status text,p_mode text,p_limit integer) returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not exists(select 1 from public.super_admins where user_id=auth.uid() and is_active) or coalesce(auth.jwt()->>'aal','') <> 'aal2' or coalesce(auth.jwt()->>'is_anonymous','false')='true' then raise exception 'ACCESS_DENIED' using errcode='42501'; end if;
 if p_status is null or p_status not in ('active','suspended','inactive') or p_mode is null or p_mode not in ('offline_only','online_offline') or p_limit is null or p_limit<1 or (p_mode='offline_only' and p_limit<>1) then raise exception 'INVALID_REQUEST'; end if;
 perform 1 from public.shops where id=p_shop for update;
 if not found then raise exception 'SHOP_NOT_FOUND'; end if;
 if (select count(*) from public.shop_devices where shop_id=p_shop and status='active')>p_limit then raise exception 'DEVICE_LIMIT'; end if;
 update public.shops set status=p_status,connectivity_mode=p_mode,max_devices=p_limit,updated_at=now(),version=version+1 where id=p_shop;
end; $$;
create function public.admin_create_activation_code(p_shop uuid) returns text language plpgsql security definer set search_path='' as $$
declare v_code text; v_bytes bytea; v_chars constant text:='ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; v_limit integer;
begin
 if auth.uid() is null or not exists(select 1 from public.super_admins where user_id=auth.uid() and is_active) or coalesce(auth.jwt()->>'aal','') <> 'aal2' or coalesce(auth.jwt()->>'is_anonymous','false')='true' then raise exception 'ACCESS_DENIED' using errcode='42501'; end if;
 select max_devices into v_limit from public.shops where id=p_shop and status='active' for update;
 if not found then raise exception 'SHOP_INACTIVE'; end if;
 if (select count(*) from public.shop_devices where shop_id=p_shop and status='active')>=v_limit then raise exception 'DEVICE_LIMIT'; end if;
 v_bytes:=extensions.gen_random_bytes(12); v_code:='';
 for i in 0..11 loop v_code:=v_code||substr(v_chars,1+get_byte(v_bytes,i)%32,1); end loop;
 update public.device_activation_codes set expires_at=now(),updated_at=now(),version=version+1 where shop_id=p_shop and used_at is null and expires_at>now();
 insert into public.device_activation_codes(shop_id,code_hash,expires_at) values(p_shop,encode(extensions.digest(v_code,'sha256'),'hex'),now()+interval '24 hours');
 return v_code;
end; $$;
create function public.admin_revoke_shop_device(p_device uuid) returns void language plpgsql security definer set search_path='' as $$
declare v_shop uuid;
begin
 if auth.uid() is null or not exists(select 1 from public.super_admins where user_id=auth.uid() and is_active) or coalesce(auth.jwt()->>'aal','') <> 'aal2' or coalesce(auth.jwt()->>'is_anonymous','false')='true' then raise exception 'ACCESS_DENIED' using errcode='42501'; end if;
 select shop_id into v_shop from public.shop_devices where id=p_device;
 if not found then raise exception 'DEVICE_NOT_FOUND'; end if;
 perform 1 from public.shops where id=v_shop for update;
 update public.shop_devices set status='revoked',revoked_at=now(),license_revision=license_revision+1,updated_at=now(),version=version+1 where id=p_device and status='active';
end; $$;
create function public.admin_reactivate_shop_device(p_device uuid) returns void language plpgsql security definer set search_path='' as $$
declare v_shop uuid; v_limit integer; v_status text;
begin
 if auth.uid() is null or not exists(select 1 from public.super_admins where user_id=auth.uid() and is_active) or coalesce(auth.jwt()->>'aal','') <> 'aal2' or coalesce(auth.jwt()->>'is_anonymous','false')='true' then raise exception 'ACCESS_DENIED' using errcode='42501'; end if;
 select shop_id into v_shop from public.shop_devices where id=p_device;
 if not found then raise exception 'DEVICE_NOT_FOUND'; end if;
 select max_devices into v_limit from public.shops where id=v_shop and status='active' for update;
 if not found then raise exception 'SHOP_INACTIVE'; end if;
 select status into v_status from public.shop_devices where id=p_device for update;
 if v_status='active' then return; end if;
 if (select count(*) from public.shop_devices where shop_id=v_shop and status='active')>=v_limit then raise exception 'DEVICE_LIMIT'; end if;
 update public.shop_devices set status='active',revoked_at=null,license_revision=license_revision+1,updated_at=now(),version=version+1 where id=p_device;
end; $$;
revoke all on function public.admin_manage_shop_access(uuid,text,text,integer) from public,anon,authenticated; grant execute on function public.admin_manage_shop_access(uuid,text,text,integer) to authenticated;
revoke all on function public.admin_create_activation_code(uuid) from public,anon,authenticated; grant execute on function public.admin_create_activation_code(uuid) to authenticated;
revoke all on function public.admin_revoke_shop_device(uuid) from public,anon,authenticated; grant execute on function public.admin_revoke_shop_device(uuid) to authenticated;
revoke all on function public.admin_reactivate_shop_device(uuid) from public,anon,authenticated; grant execute on function public.admin_reactivate_shop_device(uuid) to authenticated;