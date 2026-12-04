create function public.lite_license_grant(p_device uuid,p_allow_offline boolean) returns jsonb language plpgsql security invoker set search_path='' as $$
declare d public.shop_devices%rowtype; s public.shops%rowtype; sub public.shop_subscriptions%rowtype; v_start date; v_end date; v_today date:=(now() at time zone 'Asia/Karachi')::date;
begin
 select * into d from public.shop_devices where id=p_device;
 if not found or d.status<>'active' then return jsonb_build_object('error','DEVICE_NOT_FOUND'); end if;
 select * into s from public.shops where id=d.shop_id for update;
 if not found or s.status<>'active' then return jsonb_build_object('error','SHOP_INACTIVE'); end if;
 select * into d from public.shop_devices where id=p_device for update;
 if d.status<>'active' then return jsonb_build_object('error','DEVICE_NOT_FOUND'); end if;
 if not p_allow_offline and s.connectivity_mode='offline_only' then return jsonb_build_object('error','OFFLINE_LICENSE_REQUIRED'); end if;
 select * into sub from public.shop_subscriptions where shop_id=s.id and status='active' order by created_at desc,id desc limit 1;
 if not found or (sub.plan='monthly' and (sub.expires_on is null or v_today>=sub.expires_on+7)) then return jsonb_build_object('error','SUBSCRIPTION_REQUIRED'); end if;
 v_start:=least(sub.starts_on,v_today); v_end:=sub.expires_on;
 if sub.starts_on>v_today and not exists(select 1 from public.shop_subscriptions where shop_id=s.id and status='active' and starts_on<=v_today and (plan='lifetime' or expires_on>=v_today) and id<>sub.id) then return jsonb_build_object('error','SUBSCRIPTION_REQUIRED'); end if;
 update public.shop_devices set license_revision=license_revision+1,last_seen_at=now(),updated_at=now(),version=version+1 where id=d.id returning * into d;
 return jsonb_build_object('grant',jsonb_build_object('shop_id',s.id,'device_id',d.id,'installation_id',d.installation_id,'connectivity_mode',s.connectivity_mode,'revision',d.license_revision,'issued_at',now(),'starts_at',v_start::timestamp at time zone 'Asia/Karachi','expires_at',case when sub.plan='lifetime' then null else v_end::timestamp at time zone 'Asia/Karachi' end,'plan_type',sub.plan,'grace_period_days',7));
end; $$;
create function public.activate_shop_device(p_auth_user_id uuid,p_installation_id uuid,p_code_hash text,p_device_name text,p_platform text,p_app_version text) returns jsonb language plpgsql security invoker set search_path='' as $$
declare c public.device_activation_codes%rowtype; d public.shop_devices%rowtype; s public.shops%rowtype; g jsonb; n integer;
begin
 if not exists(select 1 from auth.users where id=p_auth_user_id and is_anonymous) or p_installation_id is null or p_code_hash is null or p_code_hash!~'^[0-9a-f]{64}$' or p_device_name is null or length(trim(p_device_name)) not between 1 and 100 or p_platform is null or p_platform not in ('android','windows') or length(coalesce(p_app_version,''))>40 then return jsonb_build_object('error','INVALID_IDENTITY'); end if;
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
end; $$;
create function public.request_device_license_renewal(p_auth_user_id uuid,p_installation_id uuid) returns jsonb language plpgsql security invoker set search_path='' as $$
declare d uuid;
begin
 select id into d from public.shop_devices where auth_user_id=p_auth_user_id and installation_id=p_installation_id;
 if d is null then return jsonb_build_object('error','DEVICE_NOT_FOUND'); end if;
 return public.lite_license_grant(d,false);
end; $$;
create function public.issue_offline_license(p_admin_user_id uuid,p_device_id uuid) returns jsonb language plpgsql security invoker set search_path='' as $$
begin
 if not exists(select 1 from public.super_admins where user_id=p_admin_user_id and is_active) then return jsonb_build_object('error','ADMIN_REQUIRED'); end if;
 return public.lite_license_grant(p_device_id,true);
end; $$;
revoke all on function public.lite_license_grant(uuid,boolean) from public,anon,authenticated; grant execute on function public.lite_license_grant(uuid,boolean) to service_role;
revoke all on function public.activate_shop_device(uuid,uuid,text,text,text,text) from public,anon,authenticated; grant execute on function public.activate_shop_device(uuid,uuid,text,text,text,text) to service_role;
revoke all on function public.request_device_license_renewal(uuid,uuid) from public,anon,authenticated; grant execute on function public.request_device_license_renewal(uuid,uuid) to service_role;
revoke all on function public.issue_offline_license(uuid,uuid) from public,anon,authenticated; grant execute on function public.issue_offline_license(uuid,uuid) to service_role;