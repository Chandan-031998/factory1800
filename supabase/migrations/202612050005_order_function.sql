-- Atomic order placement. Prices and stock are always read server-side.
create or replace function public.create_order(
  shipping_address jsonb,
  idempotency_key text,
  coupon_code text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_user_id uuid := auth.uid();
  active_cart_id uuid;
  created_order_id uuid;
  existing_order_id uuid;
  subtotal integer;
  shipping integer;
  discount integer := 0;
  selected_coupon public.coupons%rowtype;
  item record;
begin
  if current_user_id is null then raise exception 'authentication_required' using errcode = '42501'; end if;
  if idempotency_key is null or length(trim(idempotency_key)) < 8 then raise exception 'invalid_idempotency_key' using errcode = '22023'; end if;
  if not (shipping_address ?& array['recipient_name','line1','city','state','postal_code','country_code']) then
    raise exception 'incomplete_shipping_address' using errcode = '22023';
  end if;

  select id into existing_order_id from public.orders
  where user_id = current_user_id and orders.idempotency_key = create_order.idempotency_key;
  if existing_order_id is not null then return existing_order_id; end if;

  select id into active_cart_id from public.carts
  where user_id = current_user_id and status = 'active' for update;
  if active_cart_id is null then raise exception 'active_cart_not_found' using errcode = 'P0002'; end if;
  if not exists (select 1 from public.cart_items where cart_id = active_cart_id) then raise exception 'cart_is_empty' using errcode = '22023'; end if;

  -- Lock every relevant inventory row before validating or calculating totals.
  perform 1 from public.inventory i
  join public.cart_items ci on ci.variant_id = i.variant_id
  where ci.cart_id = active_cart_id for update of i;

  if exists (
    select 1 from public.cart_items ci
    left join public.inventory i on i.variant_id = ci.variant_id
    join public.product_variants v on v.id = ci.variant_id
    join public.products p on p.id = v.product_id
    where ci.cart_id = active_cart_id
      and (i.variant_id is null or i.quantity_on_hand - i.quantity_reserved < ci.quantity or not v.is_active or p.status <> 'published')
  ) then raise exception 'one_or_more_items_unavailable' using errcode = 'P0001'; end if;

  select sum(ci.quantity * v.selling_price_paise)::integer into subtotal
  from public.cart_items ci join public.product_variants v on v.id = ci.variant_id
  where ci.cart_id = active_cart_id;
  shipping := case when subtotal >= 299900 then 0 else 19900 end;

  if coupon_code is not null and trim(coupon_code) <> '' then
    select * into selected_coupon from public.coupons c
    where c.code = upper(trim(coupon_code)) and c.is_active and now() between c.starts_at and c.ends_at for update;
    if not found then raise exception 'coupon_invalid_or_expired' using errcode = '22023'; end if;
    if subtotal < selected_coupon.minimum_order_paise then raise exception 'coupon_minimum_not_met' using errcode = '22023'; end if;
    if selected_coupon.total_usage_limit is not null and
       (select count(*) from public.coupon_usage where coupon_id = selected_coupon.id) >= selected_coupon.total_usage_limit then
      raise exception 'coupon_usage_limit_reached' using errcode = '22023';
    end if;
    if (select count(*) from public.coupon_usage where coupon_id = selected_coupon.id and user_id = current_user_id) >= selected_coupon.per_user_limit then
      raise exception 'coupon_user_limit_reached' using errcode = '22023';
    end if;
    discount := case when selected_coupon.discount_type = 'percentage'
      then floor(subtotal * selected_coupon.discount_value / 100.0)::integer else selected_coupon.discount_value end;
    if selected_coupon.maximum_discount_paise is not null then discount := least(discount, selected_coupon.maximum_discount_paise); end if;
    discount := least(discount, subtotal);
  end if;

  insert into public.orders(user_id, idempotency_key, subtotal_paise, discount_paise, shipping_paise, tax_paise, total_paise, shipping_address, coupon_code)
  values(current_user_id, trim(idempotency_key), subtotal, discount, shipping, 0, subtotal - discount + shipping, shipping_address,
         case when selected_coupon.id is null then null else selected_coupon.code end)
  returning id into created_order_id;

  insert into public.order_items(order_id, product_id, variant_id, sku, product_name, variant_name, product_snapshot, quantity, unit_price_paise, line_total_paise)
  select created_order_id, p.id, v.id, v.sku, p.name, v.title,
         jsonb_build_object('external_id',p.external_id,'slug',p.slug,'name',p.name,'sku',v.sku,'attributes',v.attributes),
         ci.quantity, v.selling_price_paise, ci.quantity * v.selling_price_paise
  from public.cart_items ci join public.product_variants v on v.id = ci.variant_id join public.products p on p.id = v.product_id
  where ci.cart_id = active_cart_id;

  for item in select ci.variant_id, ci.quantity from public.cart_items ci where ci.cart_id = active_cart_id loop
    update public.inventory set quantity_on_hand = quantity_on_hand - item.quantity, updated_at = now() where variant_id = item.variant_id;
    insert into public.inventory_transactions(variant_id, transaction_type, quantity_delta, reference_type, reference_id, idempotency_key, created_by)
    values(item.variant_id, 'sale', -item.quantity, 'order', created_order_id,
           trim(idempotency_key) || ':' || item.variant_id::text, current_user_id);
  end loop;

  if selected_coupon.id is not null then
    insert into public.coupon_usage(coupon_id, user_id, order_id, discount_paise)
    values(selected_coupon.id, current_user_id, created_order_id, discount);
  end if;
  insert into public.order_status_history(order_id, to_status, note, changed_by)
  values(created_order_id, 'pending', 'Order created', current_user_id);
  update public.carts set status = 'converted', updated_at = now() where id = active_cart_id;
  insert into public.audit_logs(actor_id, action, table_name, record_id, new_data)
  values(current_user_id, 'order.create', 'orders', created_order_id::text, jsonb_build_object('total_paise', subtotal - discount + shipping));
  return created_order_id;
end;
$$;

revoke all on function public.create_order(jsonb,text,text) from public;
grant execute on function public.create_order(jsonb,text,text) to authenticated;
