begin;

create table public.core_logistics_rates (
  id uuid primary key default gen_random_uuid(),
  method_code text not null references public.shipping_methods(code),
  state text not null default '',
  city text not null default '',
  pin text not null default '' check(pin='' or pin ~ '^[1-9][0-9]{5}$'),
  minimum_grams integer not null default 0 check(minimum_grams between 0 and 100000000),
  charge_paise integer not null check(charge_paise>=0),
  free_threshold_paise integer check(free_threshold_paise>=0),
  active boolean not null default true,
  check((city='' and state='') or (length(city) between 2 and 100 and length(state) between 2 and 100)),
  unique(method_code,state,city,pin,minimum_grams)
);
alter table public.core_logistics_rates enable row level security;
revoke all on public.core_logistics_rates from public,anon,authenticated,service_role;

create function public.core_logistics_rate_admin(change jsonb default null) returns jsonb
language plpgsql security definer set search_path='' as $$
declare target uuid;
begin
  if auth.uid() is null or coalesce(auth.jwt()->>'aal','')<>'aal2'
    or not (public.is_administrator() or public.has_permission('settings.manage')) then
    raise exception 'Settings authorization and MFA required' using errcode='42501';
  end if;
  if change is null then return coalesce((select jsonb_agg(to_jsonb(r) order by method_code,state,city,pin,minimum_grams) from public.core_logistics_rates r),'[]'); end if;
  if jsonb_typeof(change)<>'object' or octet_length(change::text)>5000 then raise exception 'Invalid shipping rate'; end if;
  perform 1 from public.shipping_methods where code=change->>'method_code' for update;
  target:=coalesce((change->>'id')::uuid,gen_random_uuid());
  insert into public.core_logistics_rates(id,method_code,state,city,pin,minimum_grams,charge_paise,free_threshold_paise,active)
  values(target,change->>'method_code',lower(btrim(change->>'state')),lower(btrim(change->>'city')),btrim(change->>'pin'),
    (change->>'minimum_grams')::integer,(change->>'charge_paise')::integer,(change->>'free_threshold_paise')::integer,(change->>'active')::boolean)
  on conflict(id) do update set minimum_grams=excluded.minimum_grams,charge_paise=excluded.charge_paise,
    free_threshold_paise=excluded.free_threshold_paise,active=excluded.active,
    state=excluded.state,city=excluded.city,pin=excluded.pin
  where core_logistics_rates.method_code=excluded.method_code;
  if not found then raise exception 'Keep the existing method when editing a rate'; end if;
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
  values(auth.uid(),'logistics.rate','core_logistics_rates',target::text,change);
  return jsonb_build_object('id',target);
end
$$;

create function public.core_logistics_quote(coupon text,method text,bundle uuid,destination jsonb)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare quote jsonb; rate public.core_logistics_rates; order_weight bigint; shipping integer; base_shipping integer; net integer;
begin
  quote:=public.calculate_cart(coupon,method,bundle);
  if destination is null or nullif(btrim(destination->>'city'),'') is null
    or nullif(btrim(destination->>'state'),'') is null or coalesce(destination->>'postal_code','') !~ '^[1-9][0-9]{5}$'
    then return quote; end if;
  select case when bool_and(v.weight_grams>0 and v.weight_grams is not null)
    then sum((item->>'quantity')::bigint*v.weight_grams) end into order_weight
  from jsonb_array_elements(quote->'items') item
  join public.product_variants v on v.id=(item->>'variant_id')::uuid;
  select r.* into rate from public.core_logistics_rates r
  where r.method_code=method and r.active and (r.pin='' or r.pin=destination->>'postal_code')
    and (r.city='' or (r.city=lower(btrim(destination->>'city')) and r.state=lower(btrim(destination->>'state'))))
    and (r.minimum_grams=0 or r.minimum_grams<=order_weight)
  order by (r.pin<>'') desc,(r.city<>'') desc,r.minimum_grams desc,r.id limit 1;
  if not found then return quote; end if;
  base_shipping:=(quote->>'shipping_paise')::integer;
  net:=(quote->>'subtotal_paise')::integer-(quote->>'discount_paise')::integer;
  shipping:=case when net>=rate.free_threshold_paise then 0 else rate.charge_paise end;
  quote:=(quote-'checkout_terms')||jsonb_build_object('shipping_paise',shipping,
    'total_paise',(quote->>'total_paise')::integer-base_shipping+shipping,
    'shipping_rate',jsonb_build_object('id',rate.id,'charge_paise',shipping,'weight_grams',order_weight,'free_threshold_paise',rate.free_threshold_paise));
  return quote||jsonb_build_object('checkout_terms',public.core_checkout_terms(quote));
end
$$;

revoke all on function public.core_logistics_rate_admin(jsonb),public.core_logistics_quote(text,text,uuid,jsonb)
  from public,anon,authenticated,service_role;
grant execute on function public.core_logistics_rate_admin(jsonb),public.core_logistics_quote(text,text,uuid,jsonb) to authenticated;

-- Extend the owner-scoped tracking projection with explicitly public booking fields and parcel milestones.
alter function public.track_my_order(text) rename to core_track_manual_order;
revoke all on function public.core_track_manual_order(text) from public,anon,authenticated,service_role;
create function public.track_my_order(p_order_number text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare original jsonb;
begin
  original:=public.core_track_manual_order(p_order_number);
  if jsonb_typeof(original->'platform_packages') is distinct from 'array' then return original; end if;
  return jsonb_set(original,'{platform_packages}',coalesce((
    select jsonb_agg(parcel.value||jsonb_build_object(
      'external_awb',b.awb,'estimated',coalesce(to_jsonb(b.estimated),parcel.value->'estimated'),
      'tracking_url',coalesce(to_jsonb(b.tracking_url),parcel.value->'tracking_url'),
      'timeline',coalesce((select jsonb_agg(jsonb_build_object('status',e.details->>'status','recorded_at',e.occurred_at,
        'message',nullif(btrim(e.details->>'public_update'),'')) order by e.occurred_at,e.operation_id)
        from public.core_fulfilment_events e where e.order_id=s.order_id and e.action='shipment_status'
          and e.details->>'package_id'=s.package_id::text),'[]')
    ) order by parcel.position)
    from jsonb_array_elements(original->'platform_packages') with ordinality parcel(value,position)
    left join public.shipments s on s.id=(parcel.value->>'id')::uuid
    left join public.core_logistics_bookings b on b.shipment_id=s.id and b.cancelled_at is null
  ),'[]'));
end
$$;
revoke all on function public.track_my_order(text) from public,anon,authenticated,service_role;
grant execute on function public.track_my_order(text) to authenticated;

create or replace function public.core_write_catalogue_order(shipping_address jsonb,idempotency_key text,coupon_code text,
  billing_address jsonb,p_delivery_method text,p_payment_method text,p_bundle_id uuid,
  p_checkout_terms jsonb,p_shipping_address_id uuid,p_hold integer)
returns uuid language plpgsql security definer set search_path='' as $$
declare
  uid uuid := auth.uid();
  request_key text := btrim(idempotency_key);
  requested_coupon text := nullif(upper(btrim(coupon_code)),'');
  normalized_shipping jsonb;
  normalized_billing jsonb;
  saved_shipping jsonb;
  intent jsonb;
  existing public.orders%rowtype;
  target_cart uuid;
  created uuid;
  quote jsonb;
  terms jsonb;
  item record;
begin
  if uid is null then raise exception 'authentication_required' using errcode='42501'; end if;
  if length(coalesce(request_key,'')) not between 8 and 160 then raise exception 'invalid_idempotency_key'; end if;
  normalized_shipping := public.core_normalize_checkout_address(shipping_address);
  normalized_billing := public.core_normalize_checkout_address(coalesce(billing_address,shipping_address));
  intent := jsonb_build_object('shipping',normalized_shipping,'billing',normalized_billing,
    'saved_address_id',p_shipping_address_id,'coupon',requested_coupon,'bundle',p_bundle_id,
    'delivery_method',p_delivery_method,'payment_method',p_payment_method);

  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(uid::text||':'||request_key,0));
  select * into existing from public.orders o where o.user_id=uid and o.idempotency_key=request_key;
  if found then
    if existing.checkout_intent is null then
      -- Pre-067 orders have no reliable historical quote or bundle request.
      if p_checkout_terms is not null or p_shipping_address_id is not null or p_bundle_id is not null
         or normalized_shipping is distinct from public.core_normalize_checkout_address(existing.shipping_address)
         or normalized_billing is distinct from public.core_normalize_checkout_address(coalesce(existing.billing_address,existing.shipping_address))
         or requested_coupon is distinct from existing.coupon_code
         or p_delivery_method is distinct from existing.delivery_method
         or p_payment_method is distinct from existing.payment_method
         or exists(select 1 from public.carts c join public.cart_items ci on ci.cart_id=c.id where c.user_id=uid and c.status='active') then
        raise exception 'checkout_intent_conflict' using errcode='PT409';
      end if;
    elsif (existing.checkout_intent - 'terms' - 'quoted') is distinct from intent
       or (existing.checkout_intent->>'quoted')::boolean is distinct from (p_checkout_terms is not null)
       or (p_checkout_terms is not null and p_checkout_terms is distinct from existing.checkout_intent->'terms')
       or (p_checkout_terms is null and exists(select 1 from public.carts c join public.cart_items ci on ci.cart_id=c.id where c.user_id=uid and c.status='active')) then
      raise exception 'checkout_intent_conflict' using errcode='PT409';
    end if;
    return existing.id;
  end if;

  if p_payment_method is distinct from 'cod' and (p_payment_method is distinct from 'cashfree' or p_hold is null
    or p_checkout_terms is null or p_bundle_id is not null) then raise exception 'online_payment_not_configured'; end if;
  if p_payment_method='cod' and not exists(select 1 from public.website_settings where key='cod_eligible' and value='true'::jsonb) then
    raise exception 'cod_not_enabled';
  end if;
  if p_shipping_address_id is not null then
    select public.core_normalize_checkout_address(to_jsonb(a)) into saved_shipping
      from public.addresses a where a.id=p_shipping_address_id and a.user_id=uid for share;
    if not found then raise exception 'checkout_address_unavailable' using errcode='42501'; end if;
    if saved_shipping is distinct from normalized_shipping then raise exception 'checkout_address_changed' using errcode='PT409'; end if;
  end if;

  select c.id into target_cart from public.carts c where c.user_id=uid and c.status='active' for update;
  if target_cart is null then raise exception 'active_cart_not_found'; end if;
  -- Assignment writers lock catalogue products first. Cart edits are serialized by the parent lock.
  perform 1 from public.products p where exists (
    select 1 from public.cart_items ci join public.product_variants v on v.id=ci.variant_id
    where ci.cart_id=target_cart and v.product_id=p.id)
    order by p.id for share of p;
  perform 1 from public.product_variants v join public.cart_items ci on ci.variant_id=v.id
    where ci.cart_id=target_cart order by v.product_id,v.id for share of v;
  perform 1 from public.inventory i join public.product_variants v on v.id=i.variant_id
    join public.cart_items ci on ci.variant_id=i.variant_id where ci.cart_id=target_cart
    order by i.variant_id for update of i;
  if requested_coupon is not null then
    perform 1 from public.coupons c where c.code=requested_coupon for update;
  end if;

  perform 1 from public.shipping_methods where code=p_delivery_method for share;
  quote := public.core_logistics_quote(requested_coupon,p_delivery_method,p_bundle_id,normalized_shipping);
  terms := quote->'checkout_terms';
  if p_checkout_terms is not null and p_checkout_terms is distinct from terms then
    raise exception 'checkout_quote_changed' using errcode='PT409';
  end if;
  if (quote->>'invalid_items')::integer>0 or jsonb_array_length(quote->'items')=0 then
    raise exception 'one_or_more_items_unavailable';
  end if;

  if p_payment_method='cashfree' and ((quote->>'total_paise')::integer<100 or coalesce(regexp_replace(normalized_shipping->>'phone','[^0-9]','','g'),'') !~ '^(91)?[6-9][0-9]{9}$') then
    raise exception 'Online payment requires a shipping phone and at least one rupee';
  end if;

  insert into public.orders(user_id,idempotency_key,status,payment_status,payment_method,delivery_method,
    subtotal_paise,discount_paise,shipping_paise,tax_paise,total_paise,email,phone,shipping_address,billing_address,
    coupon_code,expires_at,checkout_intent)
  values(uid,request_key,case when p_payment_method='cashfree' then 'pending'::public.order_status else 'confirmed'::public.order_status end,
    'pending',p_payment_method,p_delivery_method,(quote->>'subtotal_paise')::integer,
    (quote->>'discount_paise')::integer,(quote->>'shipping_paise')::integer,(quote->>'tax_paise')::integer,
    (quote->>'total_paise')::integer,(select email from auth.users where id=uid),normalized_shipping->>'phone',
    normalized_shipping,normalized_billing,quote->>'coupon_code',case when p_payment_method='cashfree' then date_trunc('second',now())+make_interval(mins=>p_hold) else now()+interval '7 days' end,
    intent||jsonb_build_object('terms',terms,'quoted',p_checkout_terms is not null)) returning id into created;

  insert into public.order_items(order_id,product_id,variant_id,sku,product_name,variant_name,
    product_snapshot,quantity,unit_price_paise,discount_paise,line_total_paise)
  select created,(line->>'product_id')::uuid,(line->>'variant_id')::uuid,line->>'sku',line->>'name',line->>'title',
    (line - 'available' - 'valid') || jsonb_build_object('discount_paise',discount, 'tax_paise',tax),
    (line->>'quantity')::integer,(line->>'unit_price_paise')::integer,discount,gross-discount
  from (
    select line,gross,discount,
      coalesce((running_net*(quote->>'tax_paise')::bigint/nullif((quote->>'subtotal_paise')::bigint-(quote->>'discount_paise')::bigint,0)) -
        ((running_net-gross+discount)*(quote->>'tax_paise')::bigint/nullif((quote->>'subtotal_paise')::bigint-(quote->>'discount_paise')::bigint,0)),0)::integer tax
    from (
      select *,sum(gross-discount) over (order by line->>'variant_id') running_net
      from (
        select line,gross,coalesce((running_gross*(quote->>'discount_paise')::bigint/nullif((quote->>'subtotal_paise')::bigint,0)) -
          ((running_gross-gross)*(quote->>'discount_paise')::bigint/nullif((quote->>'subtotal_paise')::bigint,0)),0)::integer discount
        from (
          select line,gross,sum(gross) over (order by line->>'variant_id') running_gross
          from (select line,(line->>'quantity')::integer*(line->>'unit_price_paise')::integer gross
                from jsonb_array_elements(quote->'items') line) priced
        ) accumulated
      ) discounted
    ) taxable
  ) allocated;

  for item in select variant_id,quantity from public.order_items where order_id=created order by variant_id loop
    update public.inventory set quantity_reserved=quantity_reserved+item.quantity
      where variant_id=item.variant_id and quantity_on_hand-quantity_reserved>=item.quantity;
    if not found then raise exception 'one_or_more_items_unavailable'; end if;
    insert into public.inventory_transactions(variant_id,transaction_type,quantity_delta,reference_type,
      reference_id,idempotency_key,note,created_by)
    values(item.variant_id,'reservation',item.quantity,'order',created,created::text||':'||item.variant_id,'Catalogue order reservation',uid);
  end loop;
  if p_payment_method='cod' then perform public.allocate_catalog_vendor_orders(created); end if;
  if requested_coupon is not null then
    insert into public.coupon_usage(coupon_id,user_id,order_id,discount_paise)
      select id,uid,created,(quote->>'discount_paise')::integer from public.coupons where code=requested_coupon;
  end if;
  if p_payment_method='cod' then
  insert into public.order_status_history(order_id,to_status,note,changed_by) values(created,'confirmed','COD order confirmed',uid);
  insert into public.notifications(user_id,type,title,body,data)
    values(uid,'order.confirmed','Order confirmed','Your order has been confirmed.',jsonb_build_object('order_id',created));
  else
    insert into public.cashfree_intents(order_id,merchant_id) values(created,'F18_'||replace(created::text,'-',''));
    insert into public.order_status_history(order_id,to_status,note,changed_by) values(created,'pending','Awaiting online payment',uid);
  end if;
  update public.carts set status='converted' where id=target_cart;
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(uid,'order.create','orders',created::text,terms);
  return created;
end
$$;

create or replace function public.core_enrol_fulfilment_order() returns trigger
language plpgsql security definer set search_path='' as $$
declare pilot boolean; method public.shipping_methods%rowtype;
begin
  if new.checkout_intent is null then return new; end if;
  select enabled into pilot from public.core_fulfilment_config where singleton for share;
  if not pilot and new.payment_method<>'cashfree' then return new; end if;
  select * into method from public.shipping_methods where code=new.delivery_method and is_active;
  if not found or not exists (
    select 1 from public.core_shipping_pins p where p.method_code=new.delivery_method and p.pin=new.shipping_address->>'postal_code'
      and (new.payment_method<>'cod' or p.cod_enabled)
  ) then raise exception 'Delivery is unavailable for this PIN and payment method'; end if;
  if new.payment_method='cod' and not exists(select 1 from public.website_settings where key='cod_eligible' and value='true'::jsonb) then
    raise exception 'Cash on Delivery is unavailable';
  end if;
  if new.shipping_paise <> (case when new.checkout_intent#>'{terms,shipping_rate}' is not null
    then (new.checkout_intent#>>'{terms,shipping_rate,charge_paise}')::integer when method.free_threshold_paise is not null and
    new.subtotal_paise-new.discount_paise>=method.free_threshold_paise then 0 else method.charge_paise end)
  then raise exception 'checkout_quote_changed' using errcode='PT409'; end if;
  if exists (
    select 1 from jsonb_array_elements(new.checkout_intent#>'{terms,items}') i
    where i->>'fulfilment_owner' is distinct from 'platform'
      or not exists (select 1 from public.core_fulfilment_products p where p.product_id=(i->>'product_id')::uuid)
  ) then raise exception 'This cart contains products outside the platform delivery pilot'; end if;
  insert into public.core_fulfilments(order_id) values(new.id);
  return new;
end
$$;


create or replace view public.core_logistics_queue as
select o.id order_id, o.order_number, coalesce(o.shipping_address->>'recipient_name',o.email) customer,
  o.shipping_address->>'city' city, o.shipping_address->>'state' state, o.shipping_address->>'postal_code' pin,
  o.delivery_method, o.shipping_paise, p.id package_id, s.id shipment_id, s.tracking_number,
  s.provider partner, m.partner_id, coalesce(b.awb,m.partner_reference) partner_reference, coalesce(b.estimated,s.estimated_delivery_date) estimated_delivery_date,
  coalesce(c.failed_delivery_paise,c.actual_partner_paise,b.actual_charge_paise,m.charge_paise) charge_paise, coalesce(s.created_at,p.packed_at,o.created_at) activity_at,
  s.shipped_at, s.delivered_at,
  case when s.id is not null then case when s.manual_status='cancelled' then 'cancelled' else coalesce(m.milestone,s.manual_status,s.status::text) end
    when p.id is not null then 'awaiting_assignment' else 'awaiting_packing' end milestone,
  coalesce(c.packaging_paise,b.packaging_paise) packaging_paise,
  exists(select from public.core_logistics_exceptions e where e.shipment_id=s.id and e.resolved_at is null) open_exception
from public.orders o
join public.core_fulfilments f on f.order_id=o.id
left join public.core_packages p on p.order_id=o.id and p.voided_at is null
left join public.shipments s on s.package_id=p.id
left join public.core_manual_shipment_details m on m.shipment_id=s.id
left join public.core_logistics_bookings b on b.shipment_id=s.id and b.cancelled_at is null
left join public.core_logistics_parcel_costs c on c.shipment_id=s.id
where s.id is not null or (o.status in ('confirmed','processing','packed') and public.core_order_dispatch_payment(o))
union all
select o.id,o.order_number,coalesce(o.shipping_address->>'recipient_name',o.email),
  o.shipping_address->>'city',o.shipping_address->>'state',o.shipping_address->>'postal_code',
  o.delivery_method,o.shipping_paise,s.package_id,s.id,s.tracking_number,s.provider,m.partner_id,
  coalesce(b.awb,m.partner_reference),coalesce(b.estimated,s.estimated_delivery_date),coalesce(c.failed_delivery_paise,c.actual_partner_paise,b.actual_charge_paise,m.charge_paise),s.created_at,s.shipped_at,s.delivered_at,
  case when s.manual_status='cancelled' then 'cancelled' else coalesce(m.milestone,s.manual_status,s.status::text) end,
  coalesce(c.packaging_paise,b.packaging_paise),exists(select from public.core_logistics_exceptions e where e.shipment_id=s.id and e.resolved_at is null)
from public.shipments s join public.orders o on o.id=s.order_id
left join public.core_manual_shipment_details m on m.shipment_id=s.id
left join public.core_logistics_bookings b on b.shipment_id=s.id and b.cancelled_at is null
left join public.core_logistics_parcel_costs c on c.shipment_id=s.id
where not exists(select 1 from public.core_packages p join public.core_fulfilments f on f.order_id=p.order_id
  where p.id=s.package_id and p.voided_at is null);

commit;
