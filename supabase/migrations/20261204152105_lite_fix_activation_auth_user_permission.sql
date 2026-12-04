create function lite_private.is_anonymous_device_user(p_user_id uuid) returns boolean language sql stable security definer set search_path='' as $$
select exists(select 1 from auth.users where id=p_user_id and is_anonymous);
$$;
revoke all on function lite_private.is_anonymous_device_user(uuid) from public,anon,authenticated;
grant usage on schema lite_private to service_role;
grant execute on function lite_private.is_anonymous_device_user(uuid) to service_role;
CREATE OR REPLACE FUNCTION public.activate_shop_device(p_auth_user_id uuid, p_installation_id uuid, p_code_hash text, p_device_name text, p_platform text, p_app_version text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare c public.device_activation_codes%rowtype; d public.shop_devices%rowtype; s public.shops%rowtype; g jsonb; n integer;
begin
 if not lite_private.is_anonymous_device_user(p_auth_user_id) or p_installation_id is null or p_code_hash is null or p_code_hash!~'^[0-9a-f]{64}$' or p_device_name is null or length(trim(p_device_name)) not between 1 and 100 or p_platform is null or p_platform not in ('android','windows') or length(coalesce(p_app_version,''))>40 then return jsonb_build_object('error','INVALID_IDENTITY'); end if;
 select * into c from public.device_activation_codes where code_hash=p_code_hash;
 if not found then return jsonb_build_object('error','ACTIVATION_DENIED'); end if;
 select * into s from public.shops where id=c.shop_id for update;
 if not found or s.status<>'active' then return jsonb_build_object('error','ACTIVATION_DENIED'); end if;
 select * into c from public.device_activation_codes where id=c.id for update;
 select * into d from public.shop_devices where auth_user_id=p_auth_user_id or installation_id=p_installation_id limit 1;
 if found then
 if d.auth_user_id is distinct from p_auth_user_id or d.installation_id is distinct from p_installation_id or d.shop_id<>s.id or c.used_by_device_id is distinct from d.id or d.status<>'active' then return jsonb_build_object('error','ACTIVATION_DENIED'); end if;
 g:=public.lite_license_grant(d.id,true); return g||jsonb_build_object('device_code',d.device_code);
 end if;
 if c.used_at is not null or c.expires_at<=now() then return jsonb_build_object('error','ACTIVATION_DENIED'); end if;
 if (select count(*) from public.shop_devices where shop_id=s.id and status='active')>=s.max_devices then return jsonb_build_object('error','DEVICE_LIMIT'); end if;
 if not exists(select 1 from public.shop_subscriptions where shop_id=s.id and status='active') then return jsonb_build_object('error','SUBSCRIPTION_REQUIRED'); end if;
 select coalesce(max(substring(device_code from 3)::integer),0)+1 into n from public.shop_devices where shop_id=s.id;
 insert into public.shop_devices(shop_id,auth_user_id,installation_id,device_name,platform,device_code,app_version) values(s.id,p_auth_user_id,p_installation_id,trim(p_device_name),p_platform,'PC'||lpad(n::text,greatest(2,length(n::text)),'0'),p_app_version) returning * into d;
 g:=public.lite_license_grant(d.id,true);
 if g?'error' then
 delete from public.shop_devices where id=d.id;
 return g; end if;
 update public.device_activation_codes set used_at=now(),used_by_device_id=d.id,updated_at=now(),version=version+1 where id=c.id;
 return g||jsonb_build_object('device_code',d.device_code);
end; $function$
;
revoke all on function public.activate_shop_device(uuid,uuid,text,text,text,text) from public,anon,authenticated;
grant execute on function public.activate_shop_device(uuid,uuid,text,text,text,text) to service_role;