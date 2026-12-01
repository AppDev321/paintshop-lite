create or replace function public.request_device_license_renewal(p_auth_user_id uuid, p_installation_id uuid)
returns jsonb language plpgsql security invoker set search_path = '' as $$
declare
  v_now timestamptz := clock_timestamp();
  v_bucket text;
  v_attempts integer;
begin
  if p_auth_user_id is null or p_installation_id is null then
    return jsonb_build_object('error','INVALID_REQUEST');
  end if;
  if not exists(select 1 from auth.users where id=p_auth_user_id and is_anonymous) then
    return jsonb_build_object('error','INVALID_IDENTITY');
  end if;
  foreach v_bucket in array array['renew:global','renew:user:'||p_auth_user_id::text] loop
    insert into public.activation_rate_limits as r(bucket,window_start,attempts)
    values(v_bucket,v_now,1)
    on conflict(bucket) do update set
      attempts=case when r.window_start <= v_now-interval '1 minute' then 1 else least(r.attempts+1,121) end,
      window_start=case when r.window_start <= v_now-interval '1 minute' then v_now else r.window_start end
    returning attempts into v_attempts;
if v_attempts > (case when v_bucket='renew:global' then 120 else 5 end) then
      return jsonb_build_object('error','RATE_LIMITED');
    end if;
  end loop;
  delete from public.activation_rate_limits where window_start < v_now-interval '1 day';
  return public.renew_device_license(p_auth_user_id,p_installation_id);
end;
$$;
revoke all on function public.request_device_license_renewal(uuid,uuid) from public,anon,authenticated;
grant execute on function public.request_device_license_renewal(uuid,uuid) to service_role;
