begin;

create table public.shiprocket_reverse_bookings (
  return_id uuid primary key references public.return_requests(id),
  merchant_reference text not null unique,
  actor_id uuid not null references auth.users(id),
  requested_at timestamptz not null default now(),
  external_order_id text unique,
  external_shipment_id text unique,
  awb text unique,
  pickup_reference text,
  provider_status integer,
  provider_occurred_at timestamptz,
  exception text,
  items jsonb not null
);
alter table public.shiprocket_reverse_bookings enable row level security;
revoke all on public.shiprocket_reverse_bookings from public,anon,authenticated;
grant select on public.shiprocket_reverse_bookings to service_role;

create function public.shiprocket_reverse_claim(target uuid, actor uuid, measurements jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare r public.return_requests; o public.orders; cfg public.shiprocket_settings;
  booking public.shiprocket_reverse_bookings; items jsonb; grams integer:=(measurements->>'grams')::integer;
  len integer:=(measurements->>'length')::integer; width integer:=(measurements->>'width')::integer;
  height integer:=(measurements->>'height')::integer;
begin
  select * into strict r from public.return_requests where id=target;
  select * into strict o from public.orders where id=r.order_id for update;
  select * into strict r from public.return_requests where id=target for update;
  select * into cfg from public.shiprocket_settings;
  select * into booking from public.shiprocket_reverse_bookings where return_id=target;
  if found then return to_jsonb(booking)||jsonb_build_object('send',false); end if;
  if not cfg.enabled or not cfg.reverse_enabled or cfg.pickup_pin='' or cfg.pickup_name='' or r.status<>'approved'
    or r.request_type<>'return' or r.reverse_scheduled_at is not null or r.reverse_picked_up_at is not null
    or o.inventory_committed_at is null or o.shipping_address->>'postal_code' !~ '^[1-9][0-9]{5}$'
    or not exists(select 1 from public.core_fulfilments where order_id=o.id)
    or not exists(select 1 from public.shipments where order_id=o.id and status='delivered' and delivered_at is not null)
    or not coalesce(grams between 1 and 30000 and len between 6 and 2000 and width between 6 and 2000 and height between 6 and 2000,false)
    then raise exception 'Approved return, verified warehouse and plausible parcel measurements required'; end if;
  select jsonb_agg(jsonb_build_object('name',oi.product_name,'sku',oi.sku,
    'units',line.quantity,'net_paise',(oi.line_total_paise+coalesce((oi.product_snapshot->>'tax_paise')::integer,0))::bigint
      *line.quantity/oi.quantity) order by oi.id) into items
    from public.core_return_lines line join public.order_items oi on oi.id=line.item_id and oi.order_id=o.id
    where line.return_id=target and line.quantity>0 and line.disposition is null;
  if items is null or jsonb_array_length(items)<>(select count(*) from public.core_return_lines where return_id=target)
    then raise exception 'Approved return quantities are unavailable'; end if;
  insert into public.shiprocket_reverse_bookings(return_id,merchant_reference,actor_id,items)
    values(target,nextval('public.shiprocket_merchant_reference')::text,actor,items) returning * into booking;
  return to_jsonb(booking)||jsonb_build_object('send',true,'address',o.shipping_address,'email',o.email,
    'pickup_name',cfg.pickup_name,'pickup_pin',cfg.pickup_pin,'date',to_char(now() at time zone 'Asia/Kolkata','YYYY-MM-DD HH24:MI'));
end
$$;

create function public.shiprocket_reverse_update(target uuid, verified jsonb) returns void
language plpgsql security definer set search_path='' as $$
begin
  update public.shiprocket_reverse_bookings set
    external_order_id=coalesce(external_order_id,verified->>'order_id'),
    external_shipment_id=coalesce(external_shipment_id,verified->>'shipment_id'),
    awb=coalesce(awb,verified->>'awb'),pickup_reference=coalesce(pickup_reference,verified->>'pickup_reference'),
    provider_status=coalesce((verified->>'status')::integer,provider_status),
    provider_occurred_at=coalesce((verified->>'occurred')::timestamptz,provider_occurred_at),exception=verified->>'exception'
    where return_id=target and (external_order_id is null or verified->>'order_id' is null or external_order_id=verified->>'order_id')
      and (external_shipment_id is null or verified->>'shipment_id' is null or external_shipment_id=verified->>'shipment_id')
      and (provider_occurred_at is null or verified->>'occurred' is null
        or provider_occurred_at<=(verified->>'occurred')::timestamptz)
      and (provider_status is distinct from 7 or verified->>'status' is null or verified->>'status'='7');
end
$$;

create function public.shiprocket_guard_manual_return() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if new.reverse_scheduled_at is distinct from old.reverse_scheduled_at and exists(
    select 1 from public.shiprocket_reverse_bookings where return_id=new.id
  ) then raise exception 'Reconcile the existing carrier reverse booking first'; end if;
  return new;
end
$$;
create trigger shiprocket_guard_manual_return before update of reverse_scheduled_at on public.return_requests
  for each row execute function public.shiprocket_guard_manual_return();

revoke all on function public.shiprocket_reverse_claim(uuid,uuid,jsonb),public.shiprocket_reverse_update(uuid,jsonb),
  public.shiprocket_guard_manual_return() from public,anon,authenticated;
grant execute on function public.shiprocket_reverse_claim(uuid,uuid,jsonb),
  public.shiprocket_reverse_update(uuid,jsonb) to service_role;
commit;
