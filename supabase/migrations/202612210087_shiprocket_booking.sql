begin;

create table public.shiprocket_settings (
  singleton boolean primary key default true check(singleton),
  enabled boolean not null default false,
  booking boolean not null default false,
  cod boolean not null default false,
  manual_fallback boolean not null default true,
  pickup_name text not null default '',
  pickup_pin text not null default '' check(pickup_pin='' or pickup_pin ~ '^[1-9][0-9]{5}$'),
  methods text[] not null default '{}',
  couriers integer[] not null default '{}',
  mode text not null default 'manual' check(mode in ('manual','advisory')),
  estimated_grams integer check(estimated_grams between 1 and 30000),
  reverse_enabled boolean not null default false,
  cod_reconciliation boolean not null default false
);
insert into public.shiprocket_settings default values;

alter table public.core_shipment_provider_records
  add column merchant_reference text unique,
  add column pickup_reference text,
  add column provider_status text,
  add column provider_occurred_at timestamptz,
  add column shipping_cost_paise integer,
  add column cod_cost_paise integer,
  add column final_cost_paise integer,
  add column final_tax_paise integer,
  add column final_cod_cost_paise integer,
  add column declared_paise integer,
  add column cod_expected_paise integer,
  add column booking_state text,
  add column label_url text,
  add column manifest_url text,
  add column exception text,
  add column confirmed_tracking_at timestamptz;

create unique index shiprocket_awb_unique on public.core_shipment_provider_records(awb)
  where provider_code='shiprocket' and awb is not null;
create sequence public.shiprocket_merchant_reference start 1000000001;
create table public.shiprocket_operations (
  shipment_id uuid not null references public.core_shipment_provider_records(shipment_id),
  action text not null check(action in ('create','awb','label','pickup','manifest','cancel')),
  actor_id uuid not null references auth.users(id),
  requested_at timestamptz not null default now(),
  completed_at timestamptz,
  primary key(shipment_id,action)
);
alter table public.shiprocket_settings enable row level security;
alter table public.shiprocket_operations enable row level security;
revoke all on public.shiprocket_settings,public.shiprocket_operations from public,anon,authenticated;

create function public.shiprocket_settings(change jsonb default null) returns jsonb
language plpgsql security definer set search_path='' as $$
begin
  if not public.is_administrator() or not coalesce(auth.jwt()->>'aal'='aal2',false) then
    raise exception 'Administrator MFA required' using errcode='42501';
  end if;
  if change is not null then
    if jsonb_typeof(change)<>'object' or octet_length(change::text)>4000
      or length(coalesce(change->>'pickup_name',''))>80 then raise exception 'Invalid carrier settings'; end if;
    update public.shiprocket_settings set enabled=coalesce((change->>'enabled')::boolean,false),
      booking=coalesce((change->>'booking')::boolean,false),cod=coalesce((change->>'cod')::boolean,false),
      manual_fallback=coalesce((change->>'manual_fallback')::boolean,true),
      pickup_name=trim(coalesce(change->>'pickup_name','')),pickup_pin=coalesce(change->>'pickup_pin',''),
      methods=array(select code from public.shipping_methods where code in (
        select jsonb_array_elements_text(coalesce(change->'methods','[]')))),
      couriers=array(select distinct val::integer from jsonb_array_elements_text(coalesce(change->'couriers','[]')) val
        where val ~ '^[1-9][0-9]{0,7}$'),mode=coalesce(change->>'mode','manual'),
      estimated_grams=(change->>'estimated_grams')::integer,
      reverse_enabled=coalesce((change->>'reverse_enabled')::boolean,false),
      cod_reconciliation=coalesce((change->>'cod_reconciliation')::boolean,false);
  end if;
  return (select to_jsonb(s)-'singleton' from public.shiprocket_settings s);
end
$$;

create function public.shiprocket_staff() returns boolean language sql stable security definer set search_path='' as $$
  select public.core_can_manage_orders()
$$;

create function public.shiprocket_package(target uuid, package uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare o public.orders; p public.core_packages; cfg public.shiprocket_settings;
  items jsonb; cost bigint; ship integer; cod boolean;
begin
  select * into o from public.orders where id=target for update;
  select * into p from public.core_packages where id=package and order_id=target and voided_at is null;
  select * into cfg from public.shiprocket_settings;
  cod:=o.payment_method='cod';
  if o.id is null or p.id is null or o.status<>'packed' or o.inventory_released_at is not null
    or not public.core_order_dispatch_payment(o)
    or exists(select 1 from public.vendor_orders where catalog_order_id=target and status<>'cancelled')
    or o.payment_method not in ('cod','cashfree')
    or (o.payment_method='cashfree' and exists(select 1 from public.cashfree_exceptions where order_id=o.id))
    or exists(select 1 from public.cashfree_refund_requests where order_id=o.id and return_id is null
      and state in ('requested','processing','succeeded')) then raise exception 'Order, payment or package is ineligible'; end if;
  if not cfg.enabled or cfg.pickup_name='' or cfg.pickup_pin='' or not (o.delivery_method=any(cfg.methods))
    or (cod and not cfg.cod) or not exists(select 1 from public.core_shipping_pins
    where method_code=o.delivery_method and pin=o.shipping_address->>'postal_code' and (not cod or cod_enabled))
    then raise exception 'Carrier policy or destination is ineligible'; end if;
  if p.grams>30000 or least(p.length_mm,p.width_mm,p.height_mm)<=5 or greatest(p.length_mm,p.width_mm,p.height_mm)>2000
    then raise exception 'Measured package is out of range'; end if;
  if cod and (select count(*) from public.core_packages where order_id=o.id and voided_at is null)<>1
    then raise exception 'Multi-package COD requires manual fulfilment'; end if;

  with allocated as (
    select pi.quantity,oi.product_name,oi.sku,oi.unit_price_paise,
      (oi.unit_price_paise::bigint*oi.quantity-oi.discount_paise+coalesce((oi.product_snapshot->>'tax_paise')::integer,0)) as original_net,
      oi.quantity as original_units,oi.id,
      coalesce((select sum(earlier.quantity) from public.core_package_items earlier
        join public.core_packages ep on ep.id=earlier.package_id
        where earlier.item_id=pi.item_id and ep.voided_at is null and (ep.packed_at,ep.id)<(p.packed_at,p.id)),0) as prior
    from public.core_package_items pi join public.order_items oi on oi.id=pi.item_id
      join public.core_fulfilment_lines l on l.item_id=oi.id and l.qc='passed'
      join public.core_parcel_quantities(target) q on q.item_id=oi.id and l.picked=q.active and q.active=q.packed
    where pi.package_id=package and oi.order_id=o.id and oi.variant_id is not null and oi.cancelled_at is null
      and oi.product_snapshot->>'fulfilment_owner'='platform'
  ), priced as (
    select *,original_net*(prior+quantity)/original_units-original_net*prior/original_units as net
    from allocated
  ) select jsonb_agg(jsonb_build_object('name',product_name,'sku',sku,'units',quantity,'net_paise',net)
    order by id),sum(net) into items,cost from priced;
  if items is null or jsonb_array_length(items)<>(select count(*) from public.core_package_items where package_id=package)
    then raise exception 'Passed inspection and packed lines required'; end if;
  ship:=case when p.id=(select id from public.core_packages where order_id=o.id and voided_at is null
    order by packed_at,id limit 1) then o.shipping_paise else 0 end;
  if cost<=0 or (cod and cost+ship<>o.total_paise) then
    raise exception 'Retained parcel value needs review'; end if;

  return jsonb_build_object('pickup_name',cfg.pickup_name,'pickup_pin',cfg.pickup_pin,'couriers',cfg.couriers,
    'address',o.shipping_address,'billing',coalesce(o.billing_address,o.shipping_address),'email',o.email,
    'cod',cod,'net_paise',cost,'shipping_paise',ship,'date',to_char(o.created_at at time zone 'Asia/Kolkata','YYYY-MM-DD HH24:MI'),
    'grams',p.grams,'length',p.length_mm,'width',p.width_mm,'height',p.height_mm,'items',items);
end
$$;

create function public.shiprocket_claim(target uuid, package uuid, actor uuid, task text, quote jsonb default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare r public.core_shipment_provider_records; s public.shipments; o public.orders;
  cfg public.shiprocket_settings; parcel jsonb; merchant text; fresh boolean; n integer;
begin
  select * into cfg from public.shiprocket_settings;
  select * into strict o from public.orders where id=target for update;
  select * into s from public.shipments where order_id=target and package_id=package;
  select * into r from public.core_shipment_provider_records where shipment_id=s.id and provider_code='shiprocket';
  if task='create' and r.shipment_id is null then
    if not cfg.booking or s.id is not null then raise exception 'Booking is unavailable or a manual shipment exists'; end if;
    parcel:=public.shiprocket_package(target,package);
    if (quote->>'courier_id')::integer is null or (
      cardinality(cfg.couriers)>0 and not ((quote->>'courier_id')::integer=any(cfg.couriers))
    ) then raise exception 'Select an approved courier'; end if;
    merchant:=nextval('public.shiprocket_merchant_reference')::text;
    perform set_config('fact18.shiprocket_apply','true',true);
    insert into public.shipments(order_id,package_id,provider,status,manual_status)
      values(target,package,'Shiprocket','processing','created') returning * into s;
    perform set_config('fact18.shiprocket_apply','false',true);
    insert into public.core_shipment_provider_records(shipment_id,provider_code,provider_shipment_reference,
      merchant_reference,courier_id,booking_state,shipping_cost_paise,cod_cost_paise,declared_paise,cod_expected_paise)
      values(s.id,'shiprocket','pending:'||merchant,merchant,quote->>'courier_id','creating',
        (quote->>'rate_paise')::integer,(quote->>'cod_paise')::integer,
        (parcel->>'net_paise')::integer+(parcel->>'shipping_paise')::integer,
        case when (parcel->>'cod')::boolean then o.total_paise else 0 end) returning * into r;
  end if;
  if r.shipment_id is null then raise exception 'Carrier booking unavailable'; end if;
  if task in ('status','refresh') then return to_jsonb(r)||jsonb_build_object('shipped_at',s.shipped_at); end if;
  if task='create' and r.booking_state<>'creating' then return to_jsonb(r)||jsonb_build_object('send',false); end if;
  if task in ('awb','pickup') then
    if not cfg.enabled or not cfg.booking or r.booking_state<>'booked' or s.shipped_at is not null then
      raise exception 'Carrier mutation unavailable'; end if;
    perform public.shiprocket_package(target,package);
  end if;
  if task='cancel' and (s.shipped_at is not null or r.booking_state not in ('booked','cancellation_pending')
    or r.provider_status in ('handed_over','in_transit','out_for_delivery','delivered','rto_initiated','returned_to_origin')) then
    raise exception 'Carrier cancellation requires eligible pre-handover state'; end if;
  if task<>'create' and r.external_order_id is null then raise exception 'Resolve the remote booking first'; end if;
  if task in ('label','pickup','manifest') and r.awb is null then raise exception 'Assign an AWB first'; end if;
  if task='manifest' and r.pickup_reference is null then raise exception 'Confirm pickup first'; end if;
  if r.booking_state in ('cancelled','cancellation_pending') and task<>'cancel' then raise exception 'Booking is cancelled or pending cancellation'; end if;
  insert into public.shiprocket_operations(shipment_id,action,actor_id) values(s.id,task,actor)
  on conflict do nothing;
  get diagnostics n=row_count;
  fresh:=n=1;
  if task='cancel' and fresh then
    update public.core_shipment_provider_records set booking_state='cancellation_pending' where shipment_id=s.id;
  end if;
  return to_jsonb(r)||jsonb_build_object('send',fresh,'parcel',parcel,'shipped_at',s.shipped_at);
end
$$;

create function public.shiprocket_guard_fallback() returns trigger
language plpgsql security definer set search_path='' as $$
declare r public.core_shipment_provider_records;
begin
  if tg_table_name='orders' then
    if new.status='cancelled' and new.status<>old.status and exists(
      select 1 from public.core_shipment_provider_records pr join public.shipments s on s.id=pr.shipment_id
      where s.order_id=old.id and pr.provider_code='shiprocket' and pr.booking_state is distinct from 'cancelled'
    ) then raise exception 'Confirm carrier cancellation first'; end if;
  elsif tg_table_name='core_packages' then
    if new.voided_at is not null and old.voided_at is null and exists(
      select 1 from public.core_shipment_provider_records pr join public.shipments s on s.id=pr.shipment_id
      where s.package_id=old.id and pr.provider_code='shiprocket' and pr.booking_state is distinct from 'cancelled'
    ) then raise exception 'Resolve the carrier booking before voiding the package'; end if;
  elsif tg_op='INSERT' then
    if current_setting('fact18.shiprocket_apply',true) is distinct from 'true' and new.package_id is not null and exists(
      select 1 from public.shiprocket_settings cfg join public.orders o on o.id=new.order_id
      where cfg.enabled and not cfg.manual_fallback and o.delivery_method=any(cfg.methods)
    ) then raise exception 'Manual fallback is disabled'; end if;
  else
    select * into r from public.core_shipment_provider_records where shipment_id=old.id and provider_code='shiprocket';
    if found and current_setting('fact18.shiprocket_apply',true) is distinct from 'true' then
      if (new.provider,new.tracking_number,new.tracking_url) is distinct from (old.provider,old.tracking_number,old.tracking_url)
        then raise exception 'Use carrier reconciliation for provider identifiers'; end if;
      if new.shipped_at is not null and old.shipped_at is null and
        (r.awb is null or r.booking_state<>'booked') then raise exception 'Active carrier AWB required'; end if;
    end if;
  end if;
  return new;
end
$$;
create trigger shiprocket_guard_order before update of status on public.orders
  for each row execute function public.shiprocket_guard_fallback();
create trigger shiprocket_guard_package before update of voided_at on public.core_packages
  for each row execute function public.shiprocket_guard_fallback();
create trigger shiprocket_guard_shipment before insert or update on public.shipments
  for each row execute function public.shiprocket_guard_fallback();

revoke all on function public.shiprocket_settings(jsonb),public.shiprocket_staff(),public.shiprocket_package(uuid,uuid),
  public.shiprocket_claim(uuid,uuid,uuid,text,jsonb),public.shiprocket_guard_fallback() from public,anon,authenticated;
grant execute on function public.shiprocket_settings(jsonb),public.shiprocket_staff() to authenticated;
grant execute on function public.shiprocket_package(uuid,uuid),public.shiprocket_claim(uuid,uuid,uuid,text,jsonb) to service_role;
grant select on public.shiprocket_settings,public.core_shipment_provider_records,public.core_shipment_provider_events to service_role;
commit;
