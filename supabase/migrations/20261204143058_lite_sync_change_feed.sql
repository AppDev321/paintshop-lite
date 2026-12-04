create schema if not exists lite_private;
revoke all on schema lite_private from public,anon,authenticated;
alter table public.change_log add column row_data jsonb, add column transaction_group text;
create index lite_change_log_shop_cursor on public.change_log(shop_id,sequence);
create function lite_private.sync_device(p_installation uuid) returns public.shop_devices language plpgsql security invoker set search_path='' as $$
declare d public.shop_devices%rowtype; s public.shops%rowtype; sub public.shop_subscriptions%rowtype;
begin
 if auth.uid() is null or coalesce(auth.jwt()->>'is_anonymous','false')<>'true' then raise exception 'SYNC_ACCESS_DENIED' using errcode='42501'; end if;
 select * into d from public.shop_devices where auth_user_id=auth.uid() and installation_id=p_installation;
 if not found then raise exception 'SYNC_ACCESS_DENIED' using errcode='42501'; end if;
 select * into s from public.shops where id=d.shop_id for update;
 if not found or s.status<>'active' or s.connectivity_mode<>'online_offline' then raise exception 'SYNC_ACCESS_DENIED' using errcode='42501'; end if;
 select * into d from public.shop_devices where id=d.id and auth_user_id=auth.uid() and installation_id=p_installation and status='active';
 if not found then raise exception 'SYNC_ACCESS_DENIED' using errcode='42501'; end if;
 select * into sub from public.shop_subscriptions where shop_id=s.id and status='active' order by created_at desc,id desc limit 1;
 if not found or (sub.plan='monthly' and (sub.expires_on is null or (now() at time zone 'Asia/Karachi')::date>=sub.expires_on+7)) then raise exception 'SUBSCRIPTION_REQUIRED' using errcode='42501'; end if;
 return d;
end; $$;
revoke all on function lite_private.sync_device(uuid) from public,anon,authenticated;
create function lite_private.record_change() returns trigger language plpgsql security definer set search_path='' as $$
declare r jsonb; sid uuid; eid uuid;
begin
 if tg_op='DELETE' then r:=to_jsonb(old); else r:=to_jsonb(new); end if;
 sid:=(r->>'shop_id')::uuid; eid:=coalesce((r->>'id')::uuid,sid);
 perform 1 from public.shops where id=sid for update;
 insert into public.change_log(shop_id,entity_type,entity_id,action,entity_version,row_data,transaction_group)
 values(sid,tg_table_name,eid,case when tg_op='DELETE' then 'delete' else 'upsert' end,coalesce((r->>'version')::bigint,1),case when tg_op='DELETE' then null else r end,pg_current_xact_id()::text);
 if tg_op='DELETE' then return old; end if; return new;
end; $$;
revoke all on function lite_private.record_change() from public,anon,authenticated;
create trigger lite_record_change after insert or update or delete on public.shop_settings for each row execute function lite_private.record_change();
create trigger lite_record_change after insert or update or delete on public.workers for each row execute function lite_private.record_change();
create trigger lite_record_change after insert or update or delete on public.product_brands for each row execute function lite_private.record_change();
create trigger lite_record_change after insert or update or delete on public.product_categories for each row execute function lite_private.record_change();
create trigger lite_record_change after insert or update or delete on public.product_units for each row execute function lite_private.record_change();
create trigger lite_record_change after insert or update or delete on public.products for each row execute function lite_private.record_change();
create trigger lite_record_change after insert or update or delete on public.product_variants for each row execute function lite_private.record_change();
create trigger lite_record_change after insert or update or delete on public.customers for each row execute function lite_private.record_change();
create trigger lite_record_change after insert or update or delete on public.painters for each row execute function lite_private.record_change();
create trigger lite_record_change after insert or update or delete on public.bills for each row execute function lite_private.record_change();
create trigger lite_record_change after insert or update or delete on public.bill_items for each row execute function lite_private.record_change();
create trigger lite_record_change after insert or update or delete on public.bill_payments for each row execute function lite_private.record_change();
create trigger lite_record_change after insert or update or delete on public.customer_previous_dues for each row execute function lite_private.record_change();
create trigger lite_record_change after insert or update or delete on public.customer_payments for each row execute function lite_private.record_change();
create trigger lite_record_change after insert or update or delete on public.painter_commissions for each row execute function lite_private.record_change();
create trigger lite_record_change after insert or update or delete on public.painter_payments for each row execute function lite_private.record_change();
create trigger lite_record_change after insert or update or delete on public.expenses for each row execute function lite_private.record_change();
create trigger lite_record_change after insert or update or delete on public.returns for each row execute function lite_private.record_change();
create trigger lite_record_change after insert or update or delete on public.return_items for each row execute function lite_private.record_change();
create trigger lite_record_change after insert or update or delete on public.refunds for each row execute function lite_private.record_change();
create trigger lite_record_change after insert or update or delete on public.audit_history for each row execute function lite_private.record_change();
create function public.lite_sync_pull(p_installation_id uuid,p_cursor bigint default 0,p_limit integer default 100) returns jsonb language plpgsql security definer set search_path='' as $$
declare d public.shop_devices%rowtype; boundary bigint; grp text; changes jsonb; next_cursor bigint;
begin
 if p_cursor is null or p_cursor<0 or p_limit is null or p_limit<1 or p_limit>200 then raise exception 'INVALID_CURSOR'; end if;
 d:=lite_private.sync_device(p_installation_id);
 select sequence,transaction_group into boundary,grp from (select sequence,transaction_group from public.change_log where shop_id=d.shop_id and sequence>p_cursor order by sequence limit p_limit) page order by sequence desc limit 1;
 if boundary is not null and grp is not null then select max(sequence) into boundary from public.change_log where shop_id=d.shop_id and transaction_group=grp; end if;
 select coalesce(jsonb_agg(jsonb_build_object('sequence',sequence,'entity_type',entity_type,'entity_id',entity_id,'action',action,'version',entity_version,'row',row_data,'transaction_group',transaction_group) order by sequence),'[]'::jsonb),coalesce(max(sequence),p_cursor) into changes,next_cursor from public.change_log where shop_id=d.shop_id and sequence>p_cursor and sequence<=boundary;
 return jsonb_build_object('shop_id',d.shop_id,'cursor',next_cursor,'has_more',exists(select 1 from public.change_log where shop_id=d.shop_id and sequence>next_cursor),'changes',changes,'shop',(select to_jsonb(s) from public.shops s where s.id=d.shop_id),'devices',(select coalesce(jsonb_agg(to_jsonb(sd)-'auth_user_id'-'installation_id' order by sd.device_code),'[]'::jsonb) from public.shop_devices sd where sd.shop_id=d.shop_id));
end; $$;
revoke all on function public.lite_sync_pull(uuid,bigint,integer) from public,anon,authenticated;
grant execute on function public.lite_sync_pull(uuid,bigint,integer) to authenticated;