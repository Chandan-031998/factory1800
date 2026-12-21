begin;

alter table public.orders drop constraint orders_payment_method_check;
alter table public.orders add constraint orders_payment_method_check check(payment_method in ('cod','razorpay','cashfree'));

create table public.cashfree_settings (
  singleton boolean primary key default true check(singleton),
  enabled boolean not null default false,
  hold_minutes integer not null default 30 check(hold_minutes between 15 and 120)
);
insert into public.cashfree_settings default values;

create table public.cashfree_intents (
  order_id uuid primary key references public.orders(id),
  merchant_id text not null unique,
  provider_id text unique,
  environment text not null default 'sandbox' check(environment='sandbox'),
  state text not null default 'pending' check(state in ('pending','paid','expired','exception','cancelled_refunded')),
  accepted_payment_id uuid unique references public.payments(id),
  provider_status text,
  last_checked_at timestamptz,
  created_at timestamptz not null default now()
);
create table public.cashfree_attempts (
  provider_payment_id text primary key,
  order_id uuid not null references public.cashfree_intents(order_id),
  status text not null,
  amount_paise integer not null check(amount_paise>=0),
  currency text not null,
  observed_at timestamptz not null default now()
);
create index cashfree_attempts_order on public.cashfree_attempts(order_id);
create table public.cashfree_exceptions (
  merchant_id text not null,
  reference text not null,
  kind text not null,
  order_id uuid references public.orders(id),
  amount_paise integer,
  currency text,
  recorded_at timestamptz not null default now(),
  primary key(merchant_id,reference,kind)
);
alter table public.cashfree_settings enable row level security;
alter table public.cashfree_intents enable row level security;
alter table public.cashfree_attempts enable row level security;
alter table public.cashfree_exceptions enable row level security;
revoke all on public.cashfree_settings,public.cashfree_intents,public.cashfree_attempts,public.cashfree_exceptions from public,anon,authenticated;
grant select on public.cashfree_settings,public.cashfree_intents to service_role;

create function public.core_write_catalogue_order(shipping_address jsonb,idempotency_key text,coupon_code text,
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

  quote := public.calculate_cart(requested_coupon,p_delivery_method,p_bundle_id);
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
  if new.shipping_paise <> (case when method.free_threshold_paise is not null and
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

create or replace function public.create_order(shipping_address jsonb,idempotency_key text,coupon_code text,
  billing_address jsonb,p_delivery_method text,p_payment_method text,p_bundle_id uuid,p_checkout_terms jsonb,p_shipping_address_id uuid)
returns uuid language plpgsql security definer set search_path='' as $$
begin
  if p_payment_method is distinct from 'cod' then raise exception 'online_payment_not_configured'; end if;
  return public.core_write_catalogue_order(shipping_address,idempotency_key,coupon_code,billing_address,
    p_delivery_method,p_payment_method,p_bundle_id,p_checkout_terms,p_shipping_address_id,null);
end
$$;

create function public.cashfree_start_checkout(buyer uuid, request_key text, input jsonb) returns uuid
language plpgsql security definer set search_path='' as $$
declare hold integer;
begin
  select hold_minutes into hold from public.cashfree_settings where singleton and enabled for share;
  if not found or buyer is null then raise exception 'Online payment is disabled'; end if;
  perform set_config('request.jwt.claim.sub',buyer::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',buyer,'role','authenticated')::text,true);
  return public.core_write_catalogue_order(input->'shipping_address',request_key,input->>'coupon_code',
    coalesce(nullif(input->'billing_address','null'),input->'shipping_address'),coalesce(input->>'delivery_method','standard'),
    'cashfree',nullif(input->>'bundle_id','')::uuid,nullif(input->'checkout_terms','null'),nullif(input->>'shipping_address_id','')::uuid,hold);
end
$$;

create function public.cashfree_guard_order() returns trigger
language plpgsql security definer set search_path='' as $$
declare state text;
begin
  if new.payment_method<>'cashfree' or (old.status,old.payment_status) is not distinct from (new.status,new.payment_status) then return new; end if;
  select i.state into state from public.cashfree_intents i where i.order_id=new.id;
  if (new.status in ('confirmed','processing','packed','shipped','out_for_delivery','delivered') and state is distinct from 'paid')
    or (new.status='cancelled' and coalesce(state,'') not in ('expired','cancelled_refunded'))
  then raise exception 'Cashfree order requires verified payment or provider-backed cancellation'; end if;
  return new;
end
$$;
create trigger cashfree_guard_order before update of status,payment_status on public.orders
  for each row execute function public.cashfree_guard_order();

create or replace function public.core_order_dispatch_payment(target public.orders)
returns boolean language sql stable set search_path='' as $$
  select case
    when target.payment_method='cashfree' then target.payment_status='paid' and exists(
      select 1 from public.cashfree_intents i join public.payments p on p.id=i.accepted_payment_id
      where i.order_id=target.id and i.state='paid' and p.status='paid' and p.provider='cashfree'
        and p.currency=target.currency and p.amount_paise=target.total_paise)
    when target.payment_method='cod' and target.payment_status='pending' then target.status='packed'
    when target.payment_status='paid' then coalesce((select sum(p.amount_paise) from public.payments p
      where p.order_id=target.id and p.currency=target.currency and p.status='paid' and nullif(btrim(p.provider_payment_id),'') is not null),-1)>=target.total_paise
    else false
  end
$$;

revoke all on function public.core_write_catalogue_order(jsonb,text,text,jsonb,text,text,uuid,jsonb,uuid,integer),
  public.cashfree_start_checkout(uuid,text,jsonb),public.cashfree_guard_order() from public,anon,authenticated;
grant execute on function public.cashfree_start_checkout(uuid,text,jsonb) to service_role;
commit;
