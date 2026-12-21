begin;

create table public.core_fulfilment_config (
  singleton boolean primary key default true check (singleton),
  enabled boolean not null default false
);
insert into public.core_fulfilment_config default values;

create table public.core_fulfilment_products (
  product_id uuid primary key references public.products(id) on delete cascade
);

create table public.core_shipping_pins (
  method_code text not null references public.shipping_methods(code),
  pin text not null check (pin ~ '^[1-9][0-9]{5}$'),
  cod_enabled boolean not null default false,
  primary key (method_code,pin)
);

create table public.core_fulfilments (
  order_id uuid primary key references public.orders(id),
  created_at timestamptz not null default now()
);

create table public.core_item_cancellations (
  item_id uuid primary key references public.order_items(id),
  quantity integer not null check (quantity>0)
);

create table public.core_fulfilment_lines (
  item_id uuid primary key references public.order_items(id),
  picked integer not null default 0 check (picked>=0),
  issue text,
  qc text not null default 'pending' check (qc in ('pending','failed','reinspection_required','passed'))
);

create table public.core_packages (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.core_fulfilments(order_id),
  package_type text not null,
  grams integer not null check (grams>0),
  length_mm integer not null check (length_mm>0),
  width_mm integer not null check (width_mm>0),
  height_mm integer not null check (height_mm>0),
  packed_by uuid not null,
  packed_at timestamptz not null default now(),
  voided_at timestamptz,
  unique (order_id,id)
);

create table public.core_package_items (
  package_id uuid not null references public.core_packages(id),
  item_id uuid not null references public.order_items(id),
  quantity integer not null check (quantity>0),
  primary key (package_id,item_id)
);

alter table public.shipments add column package_id uuid,
  add column manual_status text check (manual_status in ('created','ready_for_handover','handed_over',
    'in_transit','out_for_delivery','delivered','delivery_exception','returned_to_origin','cancelled')),
  add constraint shipments_core_package_fk foreign key(order_id,package_id) references public.core_packages(order_id,id),
  add constraint shipments_core_manual_status check ((package_id is null)=(manual_status is null));
drop index public.shipments_one_per_order_idx;
create unique index shipments_one_per_order_idx on public.shipments(order_id) where package_id is null;
create unique index shipments_one_per_package_idx on public.shipments(package_id) where package_id is not null;

create table public.core_shipment_provider_records (
  shipment_id uuid primary key references public.shipments(id),
  provider_code text not null,
  provider_shipment_reference text not null,
  external_order_id text,
  awb text,
  courier_id text,
  unique(provider_code,provider_shipment_reference)
);

create table public.core_shipment_provider_events (
  shipment_id uuid not null references public.core_shipment_provider_records(shipment_id),
  provider_event_id text not null,
  occurred_at timestamptz not null,
  event_data jsonb not null,
  primary key(shipment_id,provider_event_id)
);

create table public.core_fulfilment_events (
  operation_id uuid primary key,
  order_id uuid not null references public.orders(id),
  actor_id uuid not null,
  action text not null,
  occurred_at timestamptz not null default now(),
  previous_state text,
  new_state text,
  details jsonb not null,
  result jsonb not null
);
create index core_fulfilment_events_order on public.core_fulfilment_events(order_id,occurred_at,operation_id);
create index core_packages_order on public.core_packages(order_id);

do $$
declare relation text;
begin
  foreach relation in array array['core_fulfilment_config','core_fulfilment_products','core_shipping_pins',
    'core_fulfilments','core_item_cancellations','core_fulfilment_lines','core_packages','core_package_items','core_fulfilment_events',
    'core_shipment_provider_records','core_shipment_provider_events']
  loop
    execute format('alter table public.%I enable row level security',relation);
    execute format('revoke all on public.%I from public,anon,authenticated',relation);
  end loop;
end
$$;

create function public.core_enrol_fulfilment_order() returns trigger
language plpgsql security definer set search_path='' as $$
declare pilot boolean;
begin
  if new.checkout_intent is null then return new; end if;
  select enabled into pilot from public.core_fulfilment_config where singleton for share;
  if not pilot then return new; end if;
  if not exists (
    select 1 from public.core_shipping_pins p join public.shipping_methods m on m.code=p.method_code
    where m.is_active and p.method_code=new.delivery_method and p.pin=new.shipping_address->>'postal_code'
      and (new.payment_method<>'cod' or p.cod_enabled)
  ) then raise exception 'Delivery is unavailable for this PIN and payment method'; end if;
  if exists (
    select 1 from jsonb_array_elements(new.checkout_intent#>'{terms,items}') i
    where i->>'fulfilment_owner' is distinct from 'platform'
      or not exists (select 1 from public.core_fulfilment_products p where p.product_id=(i->>'product_id')::uuid)
  ) then raise exception 'This cart contains products outside the platform delivery pilot'; end if;
  insert into public.core_fulfilments(order_id) values(new.id);
  return new;
end
$$;
create trigger core_enrol_fulfilment_order after insert on public.orders
for each row execute function public.core_enrol_fulfilment_order();

-- Recheck supplier ownership at allocation, within the original checkout transaction.
create function public.core_prevent_pilot_vendor_child() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if exists(select 1 from public.core_fulfilments where order_id=new.catalog_order_id) then
    raise exception 'This order requires platform-owned stock';
  end if;
  return new;
end
$$;
create trigger core_prevent_pilot_vendor_child before insert or update of catalog_order_id on public.vendor_orders
for each row execute function public.core_prevent_pilot_vendor_child();

create function public.core_parcel_quantities(target uuid)
returns table(item_id uuid, active integer, packed integer, dispatched integer)
language sql stable security definer set search_path='' as $$
  select i.id,case when i.cancelled_at is null then i.quantity-coalesce(c.quantity,0) else 0 end,
    coalesce(sum(pi.quantity) filter(where p.id is not null),0)::integer,
    coalesce(sum(pi.quantity) filter(where s.shipped_at is not null),0)::integer
  from public.order_items i left join public.core_item_cancellations c on c.item_id=i.id
  left join public.core_package_items pi on pi.item_id=i.id
  left join public.core_packages p on p.id=pi.package_id and p.voided_at is null
  left join public.shipments s on s.package_id=p.id
  where i.order_id=target group by i.id,c.quantity
$$;

create function public.core_fulfilment_stage(o public.orders) returns text
language sql stable security definer set search_path='' as $$
  select case
    when o.status not in ('processing','packed','shipped') then o.status::text
    when o.status='shipped' and exists(select 1 from public.shipments where order_id=o.id and manual_status='out_for_delivery') then 'out_for_delivery'
    when o.status='shipped' and exists(select 1 from public.shipments where order_id=o.id and manual_status='in_transit') then 'in_transit'
    when o.status='shipped' then 'shipped'
    when o.status='packed' and exists(select 1 from public.shipments where order_id=o.id and manual_status='ready_for_handover') then 'ready_for_dispatch'
    when o.status='packed' then 'packed'
    when exists(select 1 from public.order_items i join public.core_fulfilment_lines l on l.item_id=i.id
      where i.order_id=o.id and i.cancelled_at is null and l.qc in ('failed','reinspection_required')) then 'inspection_failed'
    when exists(select 1 from public.order_items i left join public.core_fulfilment_lines l on l.item_id=i.id
      where i.order_id=o.id and i.cancelled_at is null and (l.picked is distinct from i.quantity-coalesce((select quantity from public.core_item_cancellations where item_id=i.id),0) or l.issue is not null)) then 'preparing'
    when exists(select 1 from public.order_items i left join public.core_fulfilment_lines l on l.item_id=i.id
      where i.order_id=o.id and i.cancelled_at is null and l.qc is distinct from 'passed') then 'awaiting_inspection'
    else 'ready_to_pack'
  end
$$;

create function public.core_guard_fulfilment_status() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if new.status=old.status or not exists(select 1 from public.core_fulfilments where order_id=new.id) then return new; end if;
  if new.status='packed' and exists(select 1 from public.core_parcel_quantities(new.id) where active<>packed) then
    raise exception 'All active units must be packed';
  elsif new.status in ('shipped','out_for_delivery') and (
    new.inventory_committed_at is null or exists(select 1 from public.core_parcel_quantities(new.id) where active<>dispatched)
  ) then raise exception 'All active units must be handed over';
  elsif new.status='delivered' and old.status<>'return_requested' and exists(
    select 1 from public.core_packages p left join public.shipments s on s.package_id=p.id
    where p.order_id=new.id and p.voided_at is null and s.manual_status is distinct from 'delivered'
  ) then raise exception 'Each active parcel must be delivered';
  elsif new.status='cancelled' then
    if exists(select 1 from public.shipments where order_id=new.id and shipped_at is not null) then
      raise exception 'Use a return or delivery exception after handover';
    end if;
    update public.core_packages set voided_at=now() where order_id=new.id and voided_at is null;
    update public.shipments set manual_status='cancelled' where order_id=new.id and package_id is not null;
  end if;
  return new;
end
$$;
create trigger core_guard_fulfilment_status before update of status on public.orders
for each row execute function public.core_guard_fulfilment_status();

create function public.core_fulfilment_state(target uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare base jsonb;
begin
  if not public.core_can_manage_orders() then raise exception 'insufficient_privilege' using errcode='42501'; end if;
  select jsonb_build_object('stage',public.core_fulfilment_stage(o),
    'lines',coalesce((select jsonb_agg(to_jsonb(q)||jsonb_build_object('picked',coalesce(l.picked,0),
      'issue',l.issue,'qc',coalesce(l.qc,'pending'),
      'cancelled',oi.quantity-q.active)) from public.core_parcel_quantities(target) q
      join public.order_items oi on oi.id=q.item_id
      left join public.core_fulfilment_lines l on l.item_id=q.item_id),'[]'::jsonb),
    'packages',coalesce((select jsonb_agg(to_jsonb(p)||jsonb_build_object('shipment',to_jsonb(s),
      'items',(select jsonb_agg(to_jsonb(pi)) from public.core_package_items pi where pi.package_id=p.id)) order by p.packed_at,p.id)
      from public.core_packages p left join public.shipments s on s.package_id=p.id where p.order_id=target),'[]'::jsonb),
    'events',coalesce((select jsonb_agg(jsonb_build_object('action',e.action,'occurred_at',e.occurred_at,
      'previous_state',e.previous_state,'new_state',e.new_state,'actor_id',e.actor_id,
      'operation_id',e.operation_id,'details',case when e.action='cod' and not public.is_administrator()
        then '{}'::jsonb else e.details end) order by e.occurred_at,e.operation_id)
      from public.core_fulfilment_events e where e.order_id=target),'[]'::jsonb))
    into base from public.orders o join public.core_fulfilments f on f.order_id=o.id where o.id=target;
  if base is null then
    select jsonb_build_object('historical',true,'events',jsonb_agg(jsonb_build_object(
      'action',e.action,'occurred_at',e.occurred_at,'actor_id',e.actor_id,
      'operation_id',e.operation_id,'previous_state',e.previous_state,'new_state',e.new_state,'details',e.details)
      order by e.occurred_at,e.operation_id)) into base
    from public.core_fulfilment_events e where e.order_id=target and e.action='reconcile' having count(*)>0;
  end if;
  return base;
end
$$;

create function public.core_fulfilment_stages(targets uuid[]) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if not public.core_can_manage_orders() then raise exception 'insufficient_privilege' using errcode='42501'; end if;
  if coalesce(cardinality(targets),0)>500 then raise exception 'Too many order references'; end if;
  return coalesce((select jsonb_object_agg(o.id,public.core_fulfilment_stage(o))
    from public.orders o join public.core_fulfilments f on f.order_id=o.id where o.id=any(targets)),'{}'::jsonb);
end
$$;

revoke all on function public.core_enrol_fulfilment_order(),public.core_prevent_pilot_vendor_child(),
  public.core_parcel_quantities(uuid),public.core_fulfilment_stage(public.orders),public.core_guard_fulfilment_status(),
  public.core_fulfilment_state(uuid),public.core_fulfilment_stages(uuid[]) from public,anon,authenticated;
grant execute on function public.core_fulfilment_state(uuid),public.core_fulfilment_stages(uuid[]) to authenticated;

create or replace function public.upsert_shipment(p_order_id uuid,p_courier text,p_tracking_number text,
  p_tracking_url text,p_estimated date,p_status public.fulfilment_status)
returns public.shipments language plpgsql security definer set search_path='' as $$
declare o public.orders%rowtype; previous public.shipments%rowtype; saved public.shipments%rowtype;
  carrier text:=nullif(btrim(p_courier),''); tracking text:=nullif(btrim(p_tracking_number),'');
  url text:=nullif(btrim(p_tracking_url),'');
begin
  if not public.core_can_manage_orders() then raise exception 'insufficient_privilege' using errcode='42501'; end if;
  select * into o from public.orders where id=p_order_id for update;
  if not found then raise exception 'order_not_found'; end if;
  if exists(select 1 from public.core_fulfilments where order_id=o.id) then
    raise exception 'Use the platform fulfilment workspace';
  end if;
  select * into previous from public.shipments where order_id=o.id for update;
  if p_status is null or p_status not in ('unfulfilled','processing','shipped','delivered')
    or length(carrier)>120 or length(tracking)>160 or length(url)>500 or (url is not null and url !~ '^https://[^[:space:]]+$')
    or (p_status in ('shipped','delivered') and (carrier is null or tracking is null))
    or (p_status='shipped' and o.status not in ('packed','shipped','out_for_delivery'))
    or (p_status='delivered' and (o.status not in ('shipped','out_for_delivery','delivered') or previous.shipped_at is null or o.inventory_committed_at is null))
    or (p_status in ('unfulfilled','processing') and (o.status not in ('confirmed','processing','packed') or previous.shipped_at is not null))
    or (previous.status='delivered' and p_status<>'delivered') then
    raise exception 'invalid_shipment_transition_or_details';
  end if;
  if previous.id is not null and (previous.provider,previous.tracking_number,previous.tracking_url,
      previous.estimated_delivery_date,previous.status) is not distinct from (carrier,tracking,url,p_estimated,p_status) then
    return previous;
  end if;

  insert into public.shipments(order_id,provider,tracking_number,tracking_url,estimated_delivery_date,status,shipped_at,delivered_at)
  values(o.id,carrier,tracking,url,p_estimated,p_status,case when p_status in ('shipped','delivered') then now() end,
    case when p_status='delivered' then now() end)
  on conflict(order_id) where package_id is null do update set provider=excluded.provider,tracking_number=excluded.tracking_number,
    tracking_url=excluded.tracking_url,estimated_delivery_date=excluded.estimated_delivery_date,status=excluded.status,
    shipped_at=coalesce(public.shipments.shipped_at,excluded.shipped_at),
    delivered_at=coalesce(public.shipments.delivered_at,excluded.delivered_at)
  returning * into saved;
  if p_status='shipped' and o.status='packed' then
    perform public.update_order_status(o.id,'shipped','Staff recorded physical dispatch with carrier tracking');
  elsif p_status='delivered' and o.status<>'delivered' then
    perform public.update_order_status(o.id,'delivered','Staff recorded carrier delivery');
  end if;
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data) values(auth.uid(),'shipment.update',
    'shipments',saved.id::text,jsonb_build_object('order_id',o.id,'status',p_status,'carrier',carrier,'tracking_number',tracking));
  insert into public.notifications(user_id,type,title,body,data) values(o.user_id,'shipping.update','Shipping update',
    'Tracking information for your order was updated.',jsonb_build_object('order_id',o.id,'shipment_id',saved.id));
  return saved;
end
$$;

commit;
