begin;

-- Null preserves historical rows. New writes store the accepted request and server quote terms.
alter table public.orders add column checkout_intent jsonb;

create function public.core_checkout_terms(quote jsonb)
returns jsonb language sql immutable set search_path='' as $$
  select (quote - 'items' - 'invalid_items' - 'checkout_terms') || jsonb_build_object(
    'currency', 'INR',
    'items', coalesce((select jsonb_agg(
      jsonb_build_object('product_id', line->'product_id', 'variant_id', line->'variant_id',
        'sku', line->'sku', 'quantity', line->'quantity', 'unit_price_paise', line->'unit_price_paise',
        'fulfilment_owner', line->'fulfilment_owner') order by line->>'variant_id')
      from jsonb_array_elements(quote->'items') line), '[]'::jsonb)
  )
$$;

create function public.core_normalize_checkout_address(address jsonb)
returns jsonb language plpgsql immutable set search_path='' as $$
declare field text;
begin
  if jsonb_typeof(address) is distinct from 'object' then
    raise exception 'invalid_checkout_address' using errcode='22023';
  end if;
  foreach field in array array['recipient_name','line1','city','state','postal_code','country_code'] loop
    if jsonb_typeof(address->field) is distinct from 'string'
       or length(btrim(address->>field)) not between 1 and 250 then
      raise exception 'invalid_checkout_address' using errcode='22023';
    end if;
  end loop;
  if btrim(address->>'postal_code') !~ '^[1-9][0-9]{5}$'
     or upper(btrim(address->>'country_code')) <> 'IN'
     or length(coalesce(address->>'line2','')) > 250
     or (coalesce(btrim(address->>'phone'),'') <> ''
         and (length(address->>'phone') > 24 or length(regexp_replace(address->>'phone','[^0-9]','','g')) not between 10 and 13
              or address->>'phone' !~ '^[+0-9 ()-]+$')) then
    raise exception 'invalid_checkout_address' using errcode='22023';
  end if;
  return jsonb_build_object('recipient_name',btrim(address->>'recipient_name'),
    'line1',btrim(address->>'line1'),'line2',nullif(btrim(address->>'line2'),''),
    'city',btrim(address->>'city'),'state',btrim(address->>'state'),
    'postal_code',btrim(address->>'postal_code'),'country_code','IN',
    'phone',nullif(btrim(address->>'phone'),''));
end
$$;

-- Serialize cart edits with checkout and disallow writes to a converted cart.
create function public.core_lock_cart_item_write()
returns trigger language plpgsql security definer set search_path='' as $$
declare target uuid; cart_status text;
begin
  if tg_op='UPDATE' and new.cart_id<>old.cart_id then
    raise exception 'cart_item_cannot_move';
  end if;
  target := case when tg_op='DELETE' then old.cart_id else new.cart_id end;
  select status into cart_status from public.carts where id=target for update;
  if cart_status is distinct from 'active' and not (tg_op='DELETE' and cart_status is null) then
    raise exception 'active_cart_not_found';
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end
$$;

create trigger core_cart_items_lock_parent before insert or update or delete on public.cart_items
for each row execute function public.core_lock_cart_item_write();

-- Caller-owned carts are writable, but their lifecycle belongs to checkout.
create function public.core_guard_cart_lifecycle()
returns trigger language plpgsql set search_path='' as $$
begin
  if current_user in ('authenticated','anon') then
    if (tg_op='INSERT' and new.status<>'active')
      or (tg_op='UPDATE' and (new.status,new.user_id) is distinct from (old.status,old.user_id))
      or (tg_op='DELETE' and old.status<>'active') then
      raise exception 'cart_lifecycle_is_server_managed' using errcode='42501';
    end if;
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end
$$;
create trigger core_cart_lifecycle_guard before insert or update or delete on public.carts
for each row execute function public.core_guard_cart_lifecycle();

revoke all on function public.core_guard_cart_lifecycle() from public,anon,authenticated;
revoke all on function public.core_checkout_terms(jsonb),public.core_normalize_checkout_address(jsonb),
  public.core_lock_cart_item_write() from public,anon,authenticated;
revoke insert,update,delete on public.coupon_usage from public,anon,authenticated;

create or replace function public.calculate_cart(p_coupon_code text default null,p_delivery_method text default 'standard',p_bundle_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare uid uuid:=(select auth.uid());v_cart_id uuid;subtotal integer:=0;discount integer:=0;shipping integer:=0;tax integer:=0;coupon public.coupons%rowtype;method public.shipping_methods%rowtype;bundle public.product_bundles%rowtype;bundle_sum integer:=0;tax_bps integer:=0;invalid_count integer:=0;result jsonb;
begin
 if uid is null then raise exception 'authentication_required' using errcode='42501';end if;
 select id into v_cart_id from public.carts where user_id=uid and status='active';
 if v_cart_id is null then raise exception 'active_cart_not_found';end if;
 select count(*) into invalid_count from public.cart_items ci join public.product_variants v on v.id=ci.variant_id join public.products p on p.id=v.product_id left join public.inventory i on i.variant_id=v.id where ci.cart_id=v_cart_id and (not v.is_active or p.status<>'published' or p.published_at is null or p.published_at>now() or not public.catalog_product_routable(p.id) or coalesce(i.quantity_on_hand-i.quantity_reserved,0)<ci.quantity);
 select coalesce(sum(ci.quantity*v.selling_price_paise),0)::integer into subtotal from public.cart_items ci join public.product_variants v on v.id=ci.variant_id where ci.cart_id=v_cart_id;
 if p_coupon_code is not null and trim(p_coupon_code)<>'' then
  select * into coupon from public.coupons c where c.code=upper(trim(p_coupon_code)) and c.is_active and clock_timestamp() between c.starts_at and c.ends_at;
  if not found then raise exception 'coupon_invalid_or_expired';end if;
  if subtotal<coupon.minimum_order_paise then raise exception 'coupon_minimum_not_met';end if;
  if coupon.total_usage_limit is not null and (select count(*) from public.coupon_usage where coupon_id=coupon.id)>=coupon.total_usage_limit then raise exception 'coupon_usage_limit_reached';end if;
  if (select count(*) from public.coupon_usage where coupon_id=coupon.id and user_id=uid)>=coupon.per_user_limit then raise exception 'coupon_user_limit_reached';end if;
  discount:=case when coupon.discount_type='percentage' then floor(subtotal*coupon.discount_value/100.0)::integer else coupon.discount_value end;
  if coupon.maximum_discount_paise is not null then discount:=least(discount,coupon.maximum_discount_paise);end if;
 end if;
 if p_bundle_id is not null then
  select * into bundle from public.product_bundles where id=p_bundle_id and status='published' and (starts_at is null or starts_at<=now()) and (ends_at is null or ends_at>now());
  if found and not exists(select 1 from public.bundle_items bi where bi.bundle_id=bundle.id and bi.is_required and not exists(select 1 from public.cart_items ci join public.product_variants v on v.id=ci.variant_id where ci.cart_id=v_cart_id and v.product_id=bi.product_id and (bi.variant_id is null or bi.variant_id=ci.variant_id) and ci.quantity>=bi.quantity)) then
   select coalesce(sum(ci.quantity*v.selling_price_paise),0)::integer into bundle_sum from public.cart_items ci join public.product_variants v on v.id=ci.variant_id where ci.cart_id=v_cart_id and exists (select 1 from public.bundle_items bi where bi.bundle_id=bundle.id and bi.product_id=v.product_id and (bi.variant_id is null or bi.variant_id=ci.variant_id));
   if bundle.fixed_price_paise is not null then discount:=greatest(discount,greatest(bundle_sum-bundle.fixed_price_paise,0));end if;
  end if;
 end if;
 discount:=least(discount,subtotal);
 select * into method from public.shipping_methods where code=p_delivery_method and is_active;
 if not found then raise exception 'delivery_method_unavailable';end if;
 shipping:=case when method.free_threshold_paise is not null and subtotal-discount>=method.free_threshold_paise then 0 else method.charge_paise end;
 tax_bps:=public.commerce_setting_int('tax_rate_basis_points',0);
 tax:=floor((subtotal-discount)*tax_bps/10000.0)::integer;
 select jsonb_build_object('subtotal_paise',subtotal,'discount_paise',discount,'shipping_paise',shipping,'tax_paise',tax,'total_paise',subtotal-discount+shipping+tax,'coupon_code',case when coupon.id is null then null else coupon.code end,'bundle_id',case when bundle.id is null then null else bundle.id end,'delivery_method',method.code,'invalid_items',invalid_count,'items',coalesce(jsonb_agg(jsonb_build_object('variant_id',v.id,'product_id',p.id,'name',p.name,'sku',v.sku,'category_id',p.category_id,
 'external_id',p.external_id,'slug',p.slug,'title',v.title,'attributes',v.attributes,
 'image_path',(select im.storage_path from public.product_images im where im.product_id=p.id and (im.variant_id is null or im.variant_id=v.id) order by (im.variant_id is not null) desc,im.is_primary desc,im.sort_order,im.id limit 1),
 'fulfilment_owner',case when exists(select 1 from public.catalog_vendor_assignments a where a.product_id=p.id and a.ended_at is null) then 'vendor' else 'platform' end,'quantity',ci.quantity,'unit_price_paise',v.selling_price_paise,'available',case when public.catalog_product_routable(p.id) then greatest(coalesce(i.quantity_on_hand-i.quantity_reserved,0),0) else 0 end,'valid',v.is_active and p.status='published' and p.published_at<=now() and public.catalog_product_routable(p.id) and coalesce(i.quantity_on_hand-i.quantity_reserved,0)>=ci.quantity) order by v.id),'[]'::jsonb)) into result from public.cart_items ci join public.product_variants v on v.id=ci.variant_id join public.products p on p.id=v.product_id left join public.inventory i on i.variant_id=v.id where ci.cart_id=v_cart_id;
 return result || jsonb_build_object('checkout_terms', public.core_checkout_terms(result));
end;$$;

-- New checkout supplies server quote terms and an optional saved address ID.
-- The original signature below delegates to the same writer for deployed callers.
create function public.create_order(shipping_address jsonb,idempotency_key text,coupon_code text,
  billing_address jsonb,p_delivery_method text,p_payment_method text,p_bundle_id uuid,
  p_checkout_terms jsonb,p_shipping_address_id uuid)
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

  if p_payment_method is distinct from 'cod' then raise exception 'online_payment_not_configured'; end if;
  if not exists(select 1 from public.website_settings where key='cod_eligible' and value='true'::jsonb) then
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

  insert into public.orders(user_id,idempotency_key,status,payment_status,payment_method,delivery_method,
    subtotal_paise,discount_paise,shipping_paise,tax_paise,total_paise,email,phone,shipping_address,billing_address,
    coupon_code,expires_at,checkout_intent)
  values(uid,request_key,'confirmed','pending','cod',p_delivery_method,(quote->>'subtotal_paise')::integer,
    (quote->>'discount_paise')::integer,(quote->>'shipping_paise')::integer,(quote->>'tax_paise')::integer,
    (quote->>'total_paise')::integer,(select email from auth.users where id=uid),normalized_shipping->>'phone',
    normalized_shipping,normalized_billing,quote->>'coupon_code',now()+interval '7 days',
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
    values(item.variant_id,'reservation',item.quantity,'order',created,created::text||':'||item.variant_id,'COD order reservation',uid);
  end loop;
  perform public.allocate_catalog_vendor_orders(created);
  if requested_coupon is not null then
    insert into public.coupon_usage(coupon_id,user_id,order_id,discount_paise)
      select id,uid,created,(quote->>'discount_paise')::integer from public.coupons where code=requested_coupon;
  end if;
  insert into public.order_status_history(order_id,to_status,note,changed_by) values(created,'confirmed','COD order confirmed',uid);
  insert into public.notifications(user_id,type,title,body,data)
    values(uid,'order.confirmed','Order confirmed','Your order has been confirmed.',jsonb_build_object('order_id',created));
  update public.carts set status='converted' where id=target_cart;
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(uid,'order.create','orders',created::text,terms);
  return created;
end
$$;

create or replace function public.create_order(shipping_address jsonb,idempotency_key text,coupon_code text default null,
  billing_address jsonb default null,p_delivery_method text default 'standard',p_payment_method text default 'cod',
  p_bundle_id uuid default null)
returns uuid language sql security definer set search_path='' as $$
  select public.create_order(shipping_address,idempotency_key,coupon_code,billing_address,p_delivery_method,
    p_payment_method,p_bundle_id,null,null)
$$;

revoke all on function public.create_order(jsonb,text,text,jsonb,text,text,uuid,jsonb,uuid),
  public.create_order(jsonb,text,text,jsonb,text,text,uuid) from public,anon,authenticated;
grant execute on function public.create_order(jsonb,text,text,jsonb,text,text,uuid,jsonb,uuid),
  public.create_order(jsonb,text,text,jsonb,text,text,uuid) to authenticated;

commit;
