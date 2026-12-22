begin;

create function public.core_logistics_preferences_admin(change jsonb default null) returns jsonb
language plpgsql security definer set search_path='' as $$
declare method text;
begin
  if auth.uid() is null or coalesce(auth.jwt()->>'aal','')<>'aal2'
    or not (public.is_administrator() or public.has_permission('settings.manage')) then
    raise exception 'Settings authorization and MFA required' using errcode='42501';
  end if;
  if change is not null then
    if jsonb_typeof(change)<>'object' or octet_length(change::text)>4000 then raise exception 'Invalid logistics preferences'; end if;
    method:=nullif(change->>'default_method','');
    perform 1 from public.core_logistics_preferences where singleton for update;
    if method is not null then
      perform 1 from public.shipping_methods where code=method and is_active for update;
      if not found then raise exception 'Select an active default shipping method'; end if;
    end if;
    update public.shipping_methods set logistics_default=false where logistics_default and code is distinct from method;
    if method is not null then update public.shipping_methods set logistics_default=true where code=method; end if;
    update public.core_logistics_preferences set tracking_prefix=upper(btrim(change->>'tracking_prefix')),
      default_packaging_paise=(change->>'default_packaging_paise')::integer,
      require_handover_evidence=(change->>'require_handover_evidence')::boolean,
      require_delivery_evidence=(change->>'require_delivery_evidence')::boolean where singleton;
    insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'logistics.preferences','core_logistics_preferences','default',change);
  end if;
  return (select to_jsonb(p)-'singleton'||jsonb_build_object('default_method',
    (select m.code from public.shipping_methods m where m.logistics_default)) from public.core_logistics_preferences p where p.singleton);
end
$$;

create function public.core_logistics_evidence_rule() returns trigger
language plpgsql security definer set search_path='' as $$
declare config public.core_logistics_preferences; required_kind text;
begin
  select * into strict config from public.core_logistics_preferences where singleton;
  if tg_op='INSERT' then
    insert into public.core_logistics_parcel_costs(shipment_id,packaging_paise)
    values(new.shipment_id,config.default_packaging_paise) on conflict(shipment_id) do nothing;
  elsif old.milestone is distinct from new.milestone then
    required_kind:=case when new.milestone='handed_over' and config.require_handover_evidence then 'handover'
      when new.milestone='delivered' and config.require_delivery_evidence then 'delivery' end;
    if required_kind is not null and not exists(select from public.core_logistics_evidence
      where shipment_id=new.shipment_id and kind=required_kind) then
      raise exception 'Upload required % evidence before recording this milestone',required_kind;
    end if;
  end if;
  return new;
end
$$;
create trigger core_logistics_evidence_rule after insert or update of milestone on public.core_manual_shipment_details
for each row execute function public.core_logistics_evidence_rule();

alter function public.core_schedule_local_return(uuid,uuid,text,timestamptz) rename to core_logistics_schedule_return_base;
revoke all on function public.core_logistics_schedule_return_base(uuid,uuid,text,timestamptz) from public,anon,authenticated,service_role;
create function public.core_schedule_local_return(target uuid, partner uuid, reference text default null,pickup_at timestamptz default null)
returns void language plpgsql security definer set search_path='' as $$
begin
  perform public.core_logistics_schedule_return_base(target,partner,reference,pickup_at);
  insert into public.core_logistics_reverse(return_id,partner_id,recorded_by) values(target,partner,auth.uid())
  on conflict(return_id) do update set partner_id=excluded.partner_id,recorded_by=excluded.recorded_by;
end
$$;

create function public.core_logistics_reverse_admin(target uuid,change jsonb default null) returns jsonb
language plpgsql security definer set search_path='' as $$
declare current_case public.return_requests; file_path text;
begin
  perform public.require_vendor_admin();
  select * into strict current_case from public.return_requests where id=target;
  if change is not null then
    if jsonb_typeof(change)<>'object' or octet_length(change::text)>6000 then raise exception 'Invalid reverse pickup details'; end if;
    perform 1 from public.orders where id=current_case.order_id for update;
    select * into strict current_case from public.return_requests where id=target for update;
    if current_case.reverse_scheduled_at is null or current_case.status not in ('approved','received','completed') then
      raise exception 'Approve and schedule the return before recording courier evidence';
    end if;
    foreach file_path in array array[nullif(change->>'receipt_path',''),nullif(change->>'collection_path','')] loop
      if file_path is not null and not exists(select from storage.objects where bucket_id='logistics-evidence' and name=file_path
        and (storage.foldername(name))[1]=auth.uid()::text and (storage.foldername(name))[2]='returns'
        and (storage.foldername(name))[3]=target::text) then raise exception 'Upload evidence for this return first'; end if;
    end loop;
    if exists(select from public.core_logistics_settlement_reverse_lines where return_id=target) then
      raise exception 'Reverse pickup is already included in a settlement';
    end if;
    insert into public.core_logistics_reverse(return_id,courier,tracking_url,charge_paise,receipt_path,collection_path,note,recorded_by)
    values(target,nullif(btrim(change->>'courier'),''),nullif(btrim(change->>'tracking_url'),''),(change->>'charge_paise')::integer,
      nullif(change->>'receipt_path',''),nullif(change->>'collection_path',''),nullif(btrim(change->>'note'),''),auth.uid())
    on conflict(return_id) do update set courier=excluded.courier,tracking_url=excluded.tracking_url,charge_paise=excluded.charge_paise,
      receipt_path=coalesce(excluded.receipt_path,core_logistics_reverse.receipt_path),
      collection_path=coalesce(excluded.collection_path,core_logistics_reverse.collection_path),note=excluded.note,recorded_by=excluded.recorded_by;
    insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'logistics.reverse_evidence','return_requests',target::text,jsonb_build_object('charge_paise',change->'charge_paise'));
  end if;
  return coalesce((select to_jsonb(r) from public.core_logistics_reverse r where r.return_id=target),'{}');
end
$$;
revoke all on function public.core_logistics_preferences_admin(jsonb),public.core_logistics_evidence_rule(),
  public.core_schedule_local_return(uuid,uuid,text,timestamptz),public.core_logistics_reverse_admin(uuid,jsonb)
  from public,anon,authenticated,service_role;
grant execute on function public.core_logistics_preferences_admin(jsonb),public.core_schedule_local_return(uuid,uuid,text,timestamptz),
  public.core_logistics_reverse_admin(uuid,jsonb) to authenticated;
commit;
