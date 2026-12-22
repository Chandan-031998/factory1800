begin;

create table public.shiprocket_rto_inspections (
  package_id uuid not null,
  item_id uuid not null,
  saleable integer not null,
  damaged integer not null,
  quarantine integer not null,
  missing integer not null,
  evidence text not null,
  actor_id uuid not null references auth.users(id),
  inspected_at timestamptz not null default now(),
  primary key(package_id,item_id),
  foreign key(package_id,item_id) references public.core_package_items(package_id,item_id)
);
alter table public.shiprocket_rto_inspections enable row level security;
revoke all on public.shiprocket_rto_inspections from public,anon,authenticated;

create function public.shiprocket_inspect_rto(target uuid,item uuid,inspection jsonb) returns void
language plpgsql security definer set search_path='' as $$
declare s public.shipments; i public.order_items; parcel public.core_package_items; prior public.shiprocket_rto_inspections;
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
  if s.shipped_at is null or s.delivered_at is not null or not exists(select 1 from public.core_shipment_provider_records
    where shipment_id=s.id and provider_code='shiprocket' and provider_status='returned_to_origin' and confirmed_tracking_at is not null)
    or good::bigint+damaged+quarantine+missing<>parcel.quantity then raise exception 'Reconcile the exact dispatched RTO quantities'; end if;
  select * into prior from public.shiprocket_rto_inspections where package_id=target and item_id=item;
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
        'shiprocket:rto:'||target||':'||item,'Physically inspected carrier return',auth.uid());
  end if;
  insert into public.shiprocket_rto_inspections(package_id,item_id,saleable,damaged,quarantine,missing,evidence,actor_id)
    values(target,item,good,damaged,quarantine,missing,evidence,auth.uid());
  if not exists(select 1 from public.core_package_items pi left join public.shiprocket_rto_inspections settled
    on settled.package_id=pi.package_id and settled.item_id=pi.item_id
    where pi.package_id=target and settled.item_id is null) then
    update public.core_shipment_provider_records set exception=case when exists(
      select 1 from public.shiprocket_rto_inspections inspected where inspected.package_id=target and inspected.missing>0
    ) then 'warehouse_rto_missing_items' end where shipment_id=s.id;
  end if;
end
$$;

alter table public.shiprocket_operations drop constraint shiprocket_operations_action_check;
alter table public.shiprocket_operations add constraint shiprocket_operations_action_check check(action in (
  'create','awb','label','pickup','manifest','cancel','ndr_reattempt','ndr_return'));

create function public.shiprocket_claim_ndr(target uuid, actor uuid, action_name text, note text) returns boolean
language plpgsql security definer set search_path='' as $$
declare s public.shipments; count_inserted integer;
begin
  if action_name not in ('ndr_reattempt','ndr_return') or length(coalesce(trim(note),'')) not between 5 and 350
    then raise exception 'Record authorized carrier instructions'; end if;
  select * into strict s from public.shipments where id=target;
  perform 1 from public.orders where id=s.order_id for update;
  if s.shipped_at is null or not exists(select 1 from public.core_shipment_provider_records
    where shipment_id=s.id and provider_code='shiprocket' and provider_status='delivery_exception' and awb is not null)
    then raise exception 'Verified active delivery exception required'; end if;
  insert into public.shiprocket_operations(shipment_id,action,actor_id) values(target,action_name,actor) on conflict do nothing;
  get diagnostics count_inserted=row_count;
  if count_inserted=1 then
    insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
      values(actor,'shiprocket.'||action_name,'shipments',target::text,jsonb_build_object('instructions',trim(note)));
  end if;
  return count_inserted=1;
end
$$;
revoke all on function public.shiprocket_inspect_rto(uuid,uuid,jsonb),
  public.shiprocket_claim_ndr(uuid,uuid,text,text) from public,anon,authenticated;
grant execute on function public.shiprocket_inspect_rto(uuid,uuid,jsonb) to authenticated;
grant execute on function public.shiprocket_claim_ndr(uuid,uuid,text,text) to service_role;
commit;
