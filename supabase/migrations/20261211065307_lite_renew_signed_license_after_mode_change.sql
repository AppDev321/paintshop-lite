create or replace function public.request_device_license_renewal(p_auth_user_id uuid, p_installation_id uuid)
returns jsonb
language plpgsql
set search_path = ''
as $function$
declare d uuid;
begin
  select id into d from public.shop_devices
  where auth_user_id=p_auth_user_id and installation_id=p_installation_id;
  if d is null then return jsonb_build_object('error','DEVICE_NOT_FOUND'); end if;
  return public.lite_license_grant(d,true);
end;
$function$;
revoke all on function public.request_device_license_renewal(uuid,uuid) from public,anon,authenticated;
grant execute on function public.request_device_license_renewal(uuid,uuid) to service_role;
