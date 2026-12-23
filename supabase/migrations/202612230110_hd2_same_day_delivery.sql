begin;

create table public.core_hd2_lanes (
  id uuid primary key default gen_random_uuid(),
  hub_id uuid not null references public.core_hd1_hubs(id),
  method_code text not null references public.shipping_methods(code),
  enabled boolean not null default false,
  next_day boolean not null default false,
  cutoff time not null,
  window_start time not null,
  window_end time not null,
  capacity integer not null check (capacity between 1 and 10000),
  charge_paise integer not null check (charge_paise >= 0),
  free_threshold_paise integer check (free_threshold_paise >= 0),
  rider_fee_paise integer not null check (rider_fee_paise >= 0),
  check (cutoff <= window_start and window_start < window_end)
);
create index core_hd2_lanes_hub on public.core_hd2_lanes(hub_id,method_code);

-- Stock is currently global per variant. Only explicitly confirmed single-origin
-- stock may be offered here. No stock is duplicated or allocated to a second hub.
create table public.core_hd2_variant_origins (
  variant_id uuid primary key references public.product_variants(id) on delete cascade,
  hub_id uuid not null references public.core_hd1_hubs(id),
  preparation_minutes integer not null check (preparation_minutes between 0 and 1440),
  enabled boolean not null default true
);
create table public.core_hd2_rider_limits (
  partner_id uuid primary key references public.core_hd1_riders(partner_id),
  max_active integer not null check (max_active between 0 and 100)
);
create table public.core_hd2_reservations (
  order_id uuid primary key references public.orders(id),
  lane_id uuid not null references public.core_hd2_lanes(id),
  hub_id uuid not null references public.core_hd1_hubs(id),
  partner_id uuid not null references public.core_hd1_riders(partner_id),
  starts_at timestamptz not null,
  ends_at timestamptz not null check (ends_at > starts_at),
  rider_fee_paise integer not null check (rider_fee_paise >= 0),
  fee_parcel_id uuid unique references public.shipments(id),
  released_at timestamptz
);
create index core_hd2_reservations_lane on public.core_hd2_reservations(lane_id,starts_at);
create index core_hd2_reservations_rider on public.core_hd2_reservations(partner_id);

alter table public.core_hd2_lanes enable row level security;
alter table public.core_hd2_variant_origins enable row level security;
alter table public.core_hd2_rider_limits enable row level security;
alter table public.core_hd2_reservations enable row level security;
revoke all on public.core_hd2_lanes, public.core_hd2_variant_origins, public.core_hd2_rider_limits, public.core_hd2_reservations
  from public,anon,authenticated,service_role;

create function public.core_hd2_lock() returns void language sql volatile set search_path='' as $$
  select pg_advisory_xact_lock(1800,110)
$$;

-- Provider-backed cancellation, not an elapsed client timer, releases a payment hold.
create function public.core_hd2_order_open(o public.orders) returns boolean
language sql immutable set search_path='' as $$
  select o.inventory_released_at is null and o.status not in ('cancelled','delivered','returned','refunded')
$$;

create function public.core_hd2_rider_load(partner uuid) returns bigint
language sql stable set search_path='' as $$
  select
    (select count(*) from public.core_hd2_reservations r where r.partner_id=partner and r.released_at is null)
    + (select count(*) from public.core_lp2_assignments a join public.shipments s on s.id=a.shipment_id
       join public.orders o on o.id=s.order_id join public.core_packages p on p.id=s.package_id
       where a.partner_id=partner and a.superseded_at is null and a.response<>'declined'
         and s.delivered_at is null and coalesce(s.manual_status,'') not in ('cancelled','returned_to_origin','returned_to_warehouse')
         and p.voided_at is null and public.core_hd2_order_open(o)
         and not exists(select from public.core_hd2_reservations r where r.order_id=o.id and r.partner_id=partner))
    + (select count(*) from public.core_lp3_cases c join public.return_requests r on r.id=c.return_id
       where c.partner_id=partner and c.kind='reverse' and c.superseded_at is null
         and c.status not in ('declined','received','cancelled') and r.status in ('requested','approved'))
$$;

create function public.core_hd2_pick_rider(hub uuid, method text, address jsonb, excluded uuid default null) returns uuid
language sql stable set search_path='' as $$
  select r.partner_id from public.core_hd1_riders r
  join public.core_hd2_rider_limits lim on lim.partner_id=r.partner_id
  join public.delivery_partners p on p.id=r.partner_id and p.active and p.suspended_at is null
  join public.core_logistics_applications a on a.user_id=r.user_id and a.partner_id=p.id and a.status='approved'
  join auth.users u on u.id=a.user_id and u.email_confirmed_at is not null and lower(btrim(u.email))=a.email
  join public.core_lp2_enrolled_partners e on e.partner_id=p.id
  join public.core_lp2_settings pilot on pilot.singleton and pilot.enabled
  cross join lateral (select public.core_hd2_rider_load(p.id) as jobs) load
  where r.hub_id=hub and r.available and lim.max_active>load.jobs and r.partner_id is distinct from excluded
    and exists(select from public.core_logistics_eligible(method,address->>'city',address->>'state',
      address->>'postal_code','cashfree') covered where covered.partner_id=r.partner_id)
  order by load.jobs, r.partner_id limit 1
$$;

-- The candidate is server-generated and independent of client clock, prices or rider IDs.
create function public.core_hd2_candidate(items jsonb, method text, destination jsonb, at_time timestamptz,
  requested_lane uuid default null, requested_start timestamptz default null)
returns table(lane_id uuid, hub_id uuid, partner_id uuid, starts_at timestamptz, ends_at timestamptz,
  charge_paise integer, free_threshold_paise integer, rider_fee_paise integer)
language sql stable set search_path='' as $$
  with clock as (
    select (at_time at time zone 'Asia/Kolkata')::date as local_date,
      coalesce((select hold_minutes from public.cashfree_settings where singleton and enabled),0) as hold
  ), requested as (
    select (i->>'variant_id')::uuid as variant_id,sum((i->>'quantity')::integer) as units
    from jsonb_array_elements(items) i group by 1
  )
  select l.id,h.id,worker.id,slot_time.starts,slot_time.ends,l.charge_paise,l.free_threshold_paise,l.rider_fee_paise
  from public.core_hd2_lanes l
  join public.core_hd1_hubs h on h.id=l.hub_id
  join public.core_hd1_zones z on z.id=h.zone_id
  join public.core_hd1_cities c on c.id=z.city_id
  join public.shipping_methods shipping on shipping.code=l.method_code and shipping.is_active
  join public.core_logistics_origins origin on origin.method_code=l.method_code
    and lower(origin.name)=lower(h.name) and lower(origin.city)=lower(c.name) and lower(origin.state)=lower(c.state)
  join public.core_shipping_pins pins on pins.method_code=l.method_code and pins.pin=destination->>'postal_code'
  cross join clock
  cross join (values (0),(1)) days(offset_days)
  cross join lateral (select ((clock.local_date+days.offset_days)+l.window_start) at time zone 'Asia/Kolkata' as starts,
    ((clock.local_date+days.offset_days)+l.window_end) at time zone 'Asia/Kolkata' as ends,
    ((clock.local_date+days.offset_days)+h.opens_at) at time zone 'Asia/Kolkata' as opens,
    ((clock.local_date+days.offset_days)+l.cutoff) at time zone 'Asia/Kolkata' as cutoff_at) slot_time
  cross join lateral (select public.core_hd2_pick_rider(h.id,l.method_code,
    jsonb_build_object('city',c.name,'state',c.state,'postal_code',destination->>'postal_code')) as id) worker
  where l.enabled and clock.hold>0 and (method is null or l.method_code=method)
    and (requested_lane is null or l.id=requested_lane) and (requested_start is null or slot_time.starts=requested_start)
    and destination->>'postal_code'=any(z.pins)
    and (destination->>'city' is null or lower(c.name)=lower(btrim(destination->>'city')))
    and (destination->>'state' is null or lower(c.state)=lower(btrim(destination->>'state')))
    and (days.offset_days=0 or l.next_day)
    and l.window_start>=h.opens_at and l.window_end<=h.closes_at
    and at_time < slot_time.cutoff_at and worker.id is not null
    and exists(select from requested)
    and not exists (
      select from requested q
      left join public.core_hd2_variant_origins v on v.variant_id=q.variant_id and v.hub_id=h.id and v.enabled
      join public.product_variants pv on pv.id=q.variant_id
      join public.products p on p.id=pv.product_id
      left join public.inventory i on i.variant_id=q.variant_id
      where q.units not between 1 and 99 or v.variant_id is null or i.variant_id is null or i.quantity_on_hand-i.quantity_reserved<q.units
        or not pv.is_active or p.status<>'published' or p.published_at is null or p.published_at>at_time
        or not exists(select from public.core_fulfilment_products platform where platform.product_id=p.id)
        or exists(select from public.catalog_vendor_assignments a where a.product_id=p.id and a.ended_at is null)
        or not public.catalog_product_routable(p.id)
    )
    and greatest(at_time+make_interval(mins=>clock.hold),slot_time.opens)
      + interval '1 minute' * coalesce((select sum(v.preparation_minutes::bigint*q.units)::double precision
        from requested q join public.core_hd2_variant_origins v on v.variant_id=q.variant_id),0)<=slot_time.starts
    and (select count(*) from public.core_hd2_reservations r
      where r.hub_id=h.id and r.starts_at<slot_time.ends and r.ends_at>slot_time.starts and r.released_at is null)<l.capacity
  order by slot_time.starts,slot_time.ends,l.id limit 1
$$;

create function public.core_hd2_price(quote jsonb, method text, destination jsonb,
  requested_lane uuid default null, requested_start timestamptz default null, at_time timestamptz default statement_timestamp())
returns jsonb language plpgsql stable set search_path='' as $$
declare slot record; charge integer;
begin
  if coalesce((quote->>'invalid_items')::integer,1)>0 or (quote->>'bundle_id') is not null
    or exists(select from jsonb_array_elements(quote->'items') item where item->>'fulfilment_owner' is distinct from 'platform')
  then return null; end if;
  select * into slot from public.core_hd2_candidate(quote->'items',method,destination,at_time,requested_lane,requested_start);
  if not found then return null; end if;
  charge:=case when (quote->>'subtotal_paise')::integer-(quote->>'discount_paise')::integer>=slot.free_threshold_paise
    then 0 else slot.charge_paise end;
  quote:=(quote-'checkout_terms')||jsonb_build_object('shipping_paise',charge,
    'total_paise',(quote->>'total_paise')::integer-(quote->>'shipping_paise')::integer+charge,
    'shipping_rate',jsonb_build_object('charge_paise',charge,'free_threshold_paise',slot.free_threshold_paise),
    'delivery_promise',jsonb_build_object('lane_id',slot.lane_id,'starts_at',slot.starts_at,'ends_at',slot.ends_at));
  return quote||jsonb_build_object('checkout_terms',public.core_checkout_terms(quote));
end
$$;

create function public.core_hd2_checkout_offer(coupon text,method text,bundle uuid,destination jsonb) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if auth.uid() is null then raise exception 'Sign in for a delivery quote' using errcode='42501'; end if;
  if not coalesce(length(btrim(destination->>'city')) between 1 and 100
    and length(btrim(destination->>'state')) between 1 and 100 and destination->>'postal_code' ~ '^[1-9][0-9]{5}$',false)
    then return null; end if;
  return public.core_hd2_price(public.core_logistics_quote(coupon,method,bundle,destination),method,destination);
end
$$;

create function public.core_hd2_product_estimate(variant uuid, quantity integer, pin text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare slot record;
begin
  if quantity is null or quantity not between 1 and 100 or pin is null or pin !~ '^[1-9][0-9]{5}$' then return null; end if;
  select * into slot from public.core_hd2_candidate(jsonb_build_array(jsonb_build_object('variant_id',variant,'quantity',quantity)),
    null,jsonb_build_object('postal_code',pin),statement_timestamp());
  if not found then return null; end if;
  return jsonb_build_object('starts_at',slot.starts_at,'ends_at',slot.ends_at);
end
$$;

create function public.core_hd2_order_quote(base jsonb, method text, address jsonb, accepted jsonb, payment text)
returns jsonb language plpgsql volatile set search_path='' as $$
declare selected jsonb:=accepted->'delivery_promise'; quote jsonb;
begin
  if selected is null then return base; end if;
  if payment is distinct from 'cashfree' or jsonb_typeof(selected) is distinct from 'object'
    or selected->>'lane_id' is null or selected->>'starts_at' is null then
    raise exception 'Select an eligible online delivery window' using errcode='PT409';
  end if;
  perform public.core_hd2_lock();
  quote:=public.core_hd2_price(base,method,address,(selected->>'lane_id')::uuid,(selected->>'starts_at')::timestamptz,clock_timestamp());
  if quote is null then raise exception 'Selected delivery window is no longer available' using errcode='PT409'; end if;
  return quote;
end
$$;

-- Keep the original order writer, including its stock locks and idempotency checks.
do $$
declare definition text; old_call text:='quote := public.core_logistics_quote(requested_coupon,p_delivery_method,p_bundle_id,normalized_shipping);';
begin
  definition:=pg_get_functiondef('public.core_write_catalogue_order(jsonb,text,text,jsonb,text,text,uuid,jsonb,uuid,integer)'::regprocedure);
  if (length(definition)-length(replace(definition,old_call,'')))<>length(old_call) then
    raise exception 'Review the current canonical checkout writer before installing HD2';
  end if;
  execute replace(definition,old_call,'quote := public.core_hd2_order_quote(public.core_logistics_quote(requested_coupon,p_delivery_method,p_bundle_id,normalized_shipping),p_delivery_method,normalized_shipping,p_checkout_terms,p_payment_method);');
end
$$;

create function public.core_hd2_reserve_order() returns trigger
language plpgsql security definer set search_path='' as $$
declare promise jsonb:=new.checkout_intent#>'{terms,delivery_promise}'; slot record;
begin
  if promise is null then return new; end if;
  if new.payment_method is distinct from 'cashfree' then
    raise exception 'This delivery window requires online payment' using errcode='PT409';
  end if;
  perform public.core_hd2_lock();
  select * into slot from public.core_hd2_candidate(new.checkout_intent#>'{terms,items}',new.delivery_method,
    new.shipping_address,clock_timestamp(),(promise->>'lane_id')::uuid,(promise->>'starts_at')::timestamptz);
  if not found or slot.ends_at is distinct from (promise->>'ends_at')::timestamptz then
    raise exception 'Selected delivery window is no longer available' using errcode='PT409';
  end if;
  insert into public.core_hd2_reservations(order_id,lane_id,hub_id,partner_id,starts_at,ends_at,rider_fee_paise)
  values(new.id,slot.lane_id,slot.hub_id,slot.partner_id,slot.starts_at,slot.ends_at,slot.rider_fee_paise);
  return new;
end
$$;
create trigger core_hd2_reserve_order after insert on public.orders
for each row execute function public.core_hd2_reserve_order();

create function public.core_hd2_release_order() returns trigger
language plpgsql security definer set search_path='' as $$
declare fee_parcel uuid;
begin
  if not public.core_hd2_order_open(new) then
    update public.core_hd2_reservations set released_at=clock_timestamp()
    where order_id=new.id and released_at is null;
    if found and new.status='delivered' then
      select s.id into fee_parcel from public.shipments s
      join public.core_packages p on p.id=s.package_id and p.voided_at is null
      join public.core_manual_shipment_details m on m.shipment_id=s.id
      where s.order_id=new.id and s.delivered_at is not null order by s.delivered_at desc,s.id limit 1;
      if fee_parcel is not null then
        update public.core_hd2_reservations set fee_parcel_id=fee_parcel where order_id=new.id;
        update public.core_manual_shipment_details m set charge_paise=r.rider_fee_paise
        from public.core_hd2_reservations r where r.order_id=new.id and m.shipment_id=fee_parcel;
      end if;
    end if;
  end if;
  return new;
end
$$;
create trigger core_hd2_release_order after update of status,inventory_released_at on public.orders
for each row execute function public.core_hd2_release_order();

-- All parcels sharing the promise go to its reserved rider, as one job.
create function public.core_hd2_guard_job() returns trigger
language plpgsql security definer set search_path='' as $$
declare reservation public.core_hd2_reservations; maximum integer;
begin
  if tg_table_name='core_lp3_cases' then
    if new.kind<>'reverse' then return new; end if;
  else
    select r.* into reservation from public.core_hd2_reservations r
      join public.shipments s on s.order_id=r.order_id where s.id=new.shipment_id;
    if reservation.order_id is not null then
      if reservation.partner_id is distinct from new.partner_id or not exists(select from public.core_hd1_riders r
        where r.partner_id=new.partner_id and r.hub_id=reservation.hub_id) then
        raise exception 'Choose the rider reserved for this delivery window' using errcode='PT409';
      end if;
      return new;
    end if;
  end if;
  if not exists(select from public.core_hd1_riders r where r.partner_id=new.partner_id) then return new; end if;
  perform public.core_hd2_lock();
  select max_active into maximum from public.core_hd2_rider_limits where partner_id=new.partner_id;
  if maximum is not null and public.core_hd2_rider_load(new.partner_id)>=maximum then
    raise exception 'Rider has reached the active job limit' using errcode='PT409';
  end if;
  return new;
end
$$;
create trigger core_hd2_forward_job before insert on public.core_lp2_assignments
for each row execute function public.core_hd2_guard_job();
create trigger core_hd2_reverse_job before insert on public.core_lp3_cases
for each row execute function public.core_hd2_guard_job();

-- Keep the agreed order fee on the final delivered parcel only.
create function public.core_hd2_apply_fee() returns trigger
language plpgsql security definer set search_path='' as $$
declare reservation public.core_hd2_reservations;
begin
  select r.* into reservation from public.core_hd2_reservations r join public.shipments s on s.order_id=r.order_id
    where s.id=new.shipment_id for update of r;
  if not found then return new; end if;
  new.charge_paise:=case when reservation.fee_parcel_id=new.shipment_id then reservation.rider_fee_paise else 0 end;
  return new;
end
$$;
create trigger core_hd2_apply_fee before insert or update of charge_paise,milestone on public.core_manual_shipment_details
for each row execute function public.core_hd2_apply_fee();

-- The existing tracking RPC establishes order ownership before adding the accepted window.
alter function public.track_my_order(text) rename to core_hd2_tracking_base;
revoke all on function public.core_hd2_tracking_base(text) from public,anon,authenticated,service_role;
create function public.track_my_order(p_order_number text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare tracked jsonb; promise jsonb;
begin
  tracked:=public.core_hd2_tracking_base(p_order_number);
  select jsonb_build_object('starts_at',r.starts_at,'ends_at',r.ends_at) into promise
  from public.core_hd2_reservations r join public.orders o on o.id=r.order_id
  where o.user_id=auth.uid() and o.order_number=upper(btrim(p_order_number));
  return case when promise is null then tracked else tracked||jsonb_build_object('delivery_promise',promise) end;
end
$$;

revoke all on function public.core_hd2_lock(),public.core_hd2_order_open(public.orders),public.core_hd2_rider_load(uuid),
  public.core_hd2_pick_rider(uuid,text,jsonb,uuid),public.core_hd2_candidate(jsonb,text,jsonb,timestamptz,uuid,timestamptz),
  public.core_hd2_price(jsonb,text,jsonb,uuid,timestamptz,timestamptz),public.core_hd2_checkout_offer(text,text,uuid,jsonb),
  public.core_hd2_product_estimate(uuid,integer,text),public.core_hd2_order_quote(jsonb,text,jsonb,jsonb,text),
  public.core_hd2_reserve_order(),public.core_hd2_release_order(),public.core_hd2_guard_job(),public.core_hd2_apply_fee(),public.track_my_order(text)
  from public,anon,authenticated,service_role;
grant execute on function public.core_hd2_checkout_offer(text,text,uuid,jsonb),public.track_my_order(text) to authenticated;
grant execute on function public.core_hd2_product_estimate(uuid,integer,text) to anon,authenticated;

-- The existing assignment picker exposes only the reserved rider for a promised order.
alter function public.core_delivery_partners_for_order(uuid) rename to core_hd2_base_partner_options;
revoke all on function public.core_hd2_base_partner_options(uuid) from public,anon,authenticated,service_role;
create function public.core_delivery_partners_for_order(target uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare choices jsonb; reserved uuid;
begin
  choices:=public.core_hd2_base_partner_options(target);
  select partner_id into reserved from public.core_hd2_reservations where order_id=target;
  if not found then return choices; end if;
  return coalesce((select jsonb_agg(choice) from jsonb_array_elements(choices) choice
    where choice->>'id'=reserved::text),'[]');
end
$$;
revoke all on function public.core_delivery_partners_for_order(uuid) from public,anon,authenticated,service_role;
grant execute on function public.core_delivery_partners_for_order(uuid) to authenticated;

create function public.core_hd2_admin(action text default 'read', details jsonb default '{}') returns jsonb
language plpgsql security definer set search_path='' as $$
declare key uuid; hub uuid; method text; maximum integer; start_time time; end_time time; reservation public.core_hd2_reservations;
  rider uuid;
begin
  if not public.core_logistics_can_manage_partners() then raise exception 'Settings authorization and MFA required' using errcode='42501'; end if;
  if jsonb_typeof(details) is distinct from 'object' or octet_length(details::text)>6000 then raise exception 'Invalid delivery settings'; end if;
  if action='read' then
    return jsonb_build_object(
      'hubs',coalesce((select jsonb_agg(jsonb_build_object('id',h.id,'name',h.name,'address',h.address,'city',c.name,
        'zone',z.name,'pins',z.pins,'opens_at',h.opens_at,'closes_at',h.closes_at) order by c.name,h.name)
        from public.core_hd1_hubs h join public.core_hd1_zones z on z.id=h.zone_id join public.core_hd1_cities c on c.id=z.city_id),'[]'),
      'methods',coalesce((select jsonb_agg(jsonb_build_object('code',s.code,'name',s.name,'origin',o.name) order by s.name)
        from public.shipping_methods s join public.core_logistics_origins o on o.method_code=s.code),'[]'),
      'lanes',coalesce((select jsonb_agg(to_jsonb(l) order by window_start,id) from public.core_hd2_lanes l),'[]'),
      'origins',coalesce((select jsonb_agg(to_jsonb(o)||jsonb_build_object('sku',v.sku) order by v.sku)
        from public.core_hd2_variant_origins o join public.product_variants v on v.id=o.variant_id),'[]'),
      'riders',coalesce((select jsonb_agg(jsonb_build_object('id',r.partner_id,'name',p.name,'limit',l.max_active,
        'jobs',public.core_hd2_rider_load(r.partner_id)) order by p.name)
        from public.core_hd1_riders r join public.delivery_partners p on p.id=r.partner_id
        left join public.core_hd2_rider_limits l on l.partner_id=r.partner_id),'[]'),
      'reservations',coalesce((select jsonb_agg(to_jsonb(j) order by starts_at,order_id) from (
        select r.order_id,o.order_number,p.name as rider,r.starts_at,r.ends_at,
          not exists(select from public.core_lp2_assignments a join public.shipments s on s.id=a.shipment_id
            where s.order_id=o.id and a.superseded_at is null and a.response<>'declined'
              and coalesce(s.manual_status,'')<>'cancelled') as can_reassign
        from public.core_hd2_reservations r join public.orders o on o.id=r.order_id
        join public.delivery_partners p on p.id=r.partner_id where r.released_at is null
        order by r.starts_at,r.order_id limit 50) j),'[]'));
  end if;
  key:=nullif(details->>'id','')::uuid;
  if action='reassign' then
    perform 1 from public.orders where id=key for update;
  end if;
  perform public.core_hd2_lock();
  if action='lane' then
    hub:=(details->>'hub_id')::uuid;
    method:=details->>'method_code';
    start_time:=(details->>'window_start')::time;
    end_time:=(details->>'window_end')::time;
    if not exists(select from public.core_hd1_hubs h join public.core_hd1_zones z on z.id=h.zone_id
      join public.core_hd1_cities c on c.id=z.city_id
      join public.core_logistics_origins o on lower(o.name)=lower(h.name) and lower(o.city)=lower(c.name) and lower(o.state)=lower(c.state)
      where h.id=hub and o.method_code=method and start_time>=h.opens_at and end_time<=h.closes_at) then
      raise exception 'Use a matching local dispatch origin and a window within the pickup hub hours';
    end if;
    if (details->>'enabled')::boolean and exists(select from public.core_hd2_lanes l where l.hub_id=hub and l.id is distinct from key
      and l.enabled and l.window_start<end_time and l.window_end>start_time) then
      raise exception 'Enabled windows for the same hub cannot overlap';
    end if;
    insert into public.core_hd2_lanes(id,hub_id,method_code,enabled,next_day,cutoff,window_start,window_end,capacity,
      charge_paise,free_threshold_paise,rider_fee_paise)
    values(coalesce(key,gen_random_uuid()),hub,method,(details->>'enabled')::boolean,(details->>'next_day')::boolean,
      (details->>'cutoff')::time,start_time,end_time,(details->>'capacity')::integer,(details->>'charge_paise')::integer,
      nullif(details->>'free_threshold_paise','')::integer,(details->>'rider_fee_paise')::integer)
    on conflict(id) do update set enabled=excluded.enabled,next_day=excluded.next_day,cutoff=excluded.cutoff,
      window_start=excluded.window_start,window_end=excluded.window_end,capacity=excluded.capacity,charge_paise=excluded.charge_paise,
      free_threshold_paise=excluded.free_threshold_paise,rider_fee_paise=excluded.rider_fee_paise
    where core_hd2_lanes.hub_id=excluded.hub_id and core_hd2_lanes.method_code=excluded.method_code
    returning id into key;
    if not found then raise exception 'Create a new window to change the pickup hub or method'; end if;
  elsif action='origin' then
    select id into strict key from public.product_variants where sku=btrim(details->>'sku');
    if exists(select from public.core_hd2_reservations r join public.order_items i on i.order_id=r.order_id
      where i.variant_id=key and r.released_at is null and r.hub_id is distinct from (details->>'hub_id')::uuid) then
      raise exception 'Keep this SKU at the promised pickup hub until its active orders are complete';
    end if;
    insert into public.core_hd2_variant_origins(variant_id,hub_id,preparation_minutes,enabled)
    values(key,(details->>'hub_id')::uuid,(details->>'preparation_minutes')::integer,(details->>'enabled')::boolean)
    on conflict(variant_id) do update set hub_id=excluded.hub_id,preparation_minutes=excluded.preparation_minutes,enabled=excluded.enabled;
  elsif action='limit' then
    maximum:=(details->>'max_active')::integer;
    insert into public.core_hd2_rider_limits(partner_id,max_active) values(key,maximum)
    on conflict(partner_id) do update set max_active=excluded.max_active;
  elsif action='reassign' then
    select * into strict reservation from public.core_hd2_reservations where order_id=key and released_at is null for update;
    if exists(select from public.core_lp2_assignments a join public.shipments s on s.id=a.shipment_id
      where s.order_id=key and a.superseded_at is null and (s.shipped_at is not null or
        (a.response<>'declined' and coalesce(s.manual_status,'')<>'cancelled'))) then
      raise exception 'Resolve active parcel assignments before transferring the reservation';
    end if;
    select public.core_hd2_pick_rider(reservation.hub_id,o.delivery_method,o.shipping_address,reservation.partner_id)
      into rider from public.orders o where o.id=key;
    if rider is null or rider=reservation.partner_id then raise exception 'No replacement rider is available at the pickup hub'; end if;
    update public.core_hd2_reservations set partner_id=rider where order_id=key;
  else
    raise exception 'Unknown delivery configuration action';
  end if;
  insert into public.audit_logs(actor_id,action,table_name,record_id)
  values(auth.uid(),'logistics.hd2.'||action,'core_hd2_delivery',key::text);
  return jsonb_build_object('id',key);
end
$$;
revoke all on function public.core_hd2_admin(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.core_hd2_admin(text,jsonb) to authenticated;

commit;
