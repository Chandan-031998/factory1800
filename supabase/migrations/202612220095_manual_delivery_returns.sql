begin;
alter table public.shiprocket_rto_inspections rename to core_parcel_return_inspections;

-- Approved quantities, receipt, inspection and refund stay with the existing return case.
create function public.core_delivery_return_options(target uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  perform public.require_vendor_admin();
  return coalesce((select jsonb_agg(to_jsonb(options) order by options.name) from (
    select distinct m.partner_id id,s.provider name from public.return_requests r
      join public.core_return_lines l on l.return_id=r.id
      join public.core_package_items pi on pi.item_id=l.item_id join public.shipments s on s.package_id=pi.package_id
      join public.core_manual_shipment_details m on m.shipment_id=s.id join public.delivery_partners p on p.id=m.partner_id
    where r.id=target and s.order_id=r.order_id and s.delivered_at is not null and p.active
  ) options),'[]');
end
$$;

create function public.core_schedule_local_return(target uuid, partner uuid, reference text default null, pickup_at timestamptz default null)
returns void language plpgsql security definer set search_path='' as $$
declare r public.return_requests; partner_name text; tracking text;
begin
  perform public.require_vendor_admin();
  select * into strict r from public.return_requests where id=target;
  perform 1 from public.orders where id=r.order_id for update;
  select * into strict r from public.return_requests where id=target for update;
  select opt->>'name' into partner_name from jsonb_array_elements(public.core_delivery_return_options(target)) opt
    where opt->>'id'=partner::text;
  if partner_name is null then raise exception 'Choose an eligible partner from the delivered parcels'; end if;
  tracking:=coalesce(nullif(trim(reference),''),r.reverse_tracking_reference,'F18-R-'||upper(replace(target::text,'-','')));
  perform public.admin_catalog_return_pickup(target,'schedule',partner_name,tracking,pickup_at);
end
$$;
create function public.core_inspect_returned_parcel(target uuid,item uuid,inspection jsonb) returns void
language plpgsql security definer set search_path='' as $$
declare s public.shipments; i public.order_items; parcel public.core_package_items; prior public.core_parcel_return_inspections;
  good integer:=(inspection->>'saleable')::integer; damaged integer:=(inspection->>'damaged')::integer;
  quarantine integer:=(inspection->>'quarantine')::integer; missing integer:=(inspection->>'missing')::integer;
  evidence text:=trim(inspection->>'evidence');
begin
  if not public.core_can_manage_orders() then raise exception 'Warehouse MFA required' using errcode='42501'; end if;
  if not coalesce(inspection->>'received'='true' and least(good,damaged,quarantine,missing)>=0 and
      good is not null and damaged is not null and quarantine is not null and missing is not null
      and length(evidence) between 5 and 1200,false) then raise exception 'Record inspected quantities and physical receipt evidence'; end if;
  select * into strict s from public.shipments where package_id=target;
  perform 1 from public.orders where id=s.order_id for update;
  select * into strict parcel from public.core_package_items where package_id=target and item_id=item;
  select * into strict i from public.order_items where id=item and order_id=s.order_id;
  if s.shipped_at is null or s.delivered_at is not null or s.manual_status is distinct from 'returned_to_origin'
    or exists(select 1 from public.core_shipment_provider_records pr where pr.shipment_id=s.id
      and (pr.provider_status is distinct from 'returned_to_origin' or pr.confirmed_tracking_at is null))
    or good::bigint+damaged+quarantine+missing<>parcel.quantity then raise exception 'Reconcile the exact dispatched RTO quantities'; end if;
  select * into prior from public.core_parcel_return_inspections where package_id=target and item_id=item;
  if found then
    if (prior.saleable,prior.damaged,prior.quarantine,prior.missing,prior.evidence) is distinct from
      (good,damaged,quarantine,missing,evidence) then raise exception 'RTO inspection already recorded'; end if;
    return;
  end if;
  if good>0 then
    perform 1 from public.products where id=i.product_id for share;
    if not exists(select 1 from public.product_variants where id=i.variant_id and is_active)
      or exists(select 1 from public.catalog_vendor_assignments where product_id=i.product_id and ended_at is null)
      or exists(select 1 from public.core_return_lines l join public.return_requests r on r.id=l.return_id
        where l.item_id=i.id and r.status not in ('rejected','cancelled')) then
      raise exception 'Use quarantine and reconcile the stock or related return first';
    end if;
    update public.inventory set quantity_on_hand=quantity_on_hand+good where variant_id=i.variant_id;
    if not found then raise exception 'Inventory unavailable'; end if;
    insert into public.inventory_transactions(variant_id,transaction_type,quantity_delta,reference_type,reference_id,
      idempotency_key,note,created_by) values(i.variant_id,'return',good,'core_package',target,
        'core:parcel-return:'||target||':'||item,'Physically inspected warehouse return',auth.uid());
  end if;
  insert into public.core_parcel_return_inspections(package_id,item_id,saleable,damaged,quarantine,missing,evidence,actor_id)
    values(target,item,good,damaged,quarantine,missing,evidence,auth.uid());
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'core.inspect_returned_parcel','shipments',s.id::text,
      jsonb_build_object('item_id',item,'saleable',good,'damaged',damaged,'quarantine',quarantine,'missing',missing));
end
$$;

revoke all on function public.core_delivery_return_options(uuid),public.core_schedule_local_return(uuid,uuid,text,timestamptz),
  public.core_inspect_returned_parcel(uuid,uuid,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.core_delivery_return_options(uuid),public.core_schedule_local_return(uuid,uuid,text,timestamptz),
  public.core_inspect_returned_parcel(uuid,uuid,jsonb) to authenticated;
commit;
