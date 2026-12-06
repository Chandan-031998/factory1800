create or replace function public.calculate_cart(p_coupon_code text default null,p_delivery_method text default 'standard',p_bundle_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare uid uuid:=(select auth.uid());v_cart_id uuid;subtotal integer:=0;discount integer:=0;shipping integer:=0;tax integer:=0;coupon public.coupons%rowtype;method public.shipping_methods%rowtype;bundle public.product_bundles%rowtype;bundle_sum integer:=0;tax_bps integer:=0;invalid_count integer:=0;result jsonb;
begin
 if uid is null then raise exception 'authentication_required' using errcode='42501';end if;
 select id into v_cart_id from public.carts where user_id=uid and status='active';
 if v_cart_id is null then raise exception 'active_cart_not_found';end if;
 select count(*) into invalid_count from public.cart_items ci join public.product_variants v on v.id=ci.variant_id join public.products p on p.id=v.product_id left join public.inventory i on i.variant_id=v.id where ci.cart_id=v_cart_id and (not v.is_active or p.status<>'published' or p.published_at is null or coalesce(i.quantity_on_hand-i.quantity_reserved,0)<ci.quantity);
 select coalesce(sum(ci.quantity*v.selling_price_paise),0)::integer into subtotal from public.cart_items ci join public.product_variants v on v.id=ci.variant_id where ci.cart_id=v_cart_id;
 if p_coupon_code is not null and trim(p_coupon_code)<>'' then
  select * into coupon from public.coupons c where c.code=upper(trim(p_coupon_code)) and c.is_active and now() between c.starts_at and c.ends_at;
  if not found then raise exception 'coupon_invalid_or_expired';end if;
  if subtotal<coupon.minimum_order_paise then raise exception 'coupon_minimum_not_met';end if;
  if coupon.total_usage_limit is not null and (select count(*) from public.coupon_usage where coupon_id=coupon.id)>=coupon.total_usage_limit then raise exception 'coupon_usage_limit_reached';end if;
  if (select count(*) from public.coupon_usage where coupon_id=coupon.id and user_id=uid)>=coupon.per_user_limit then raise exception 'coupon_user_limit_reached';end if;
  discount:=case when coupon.discount_type='percentage' then floor(subtotal*coupon.discount_value/100.0)::integer else coupon.discount_value end;
  if coupon.maximum_discount_paise is not null then discount:=least(discount,coupon.maximum_discount_paise);end if;
 end if;
 if p_bundle_id is not null then
  select * into bundle from public.product_bundles where id=p_bundle_id and status='published' and (starts_at is null or starts_at<=now()) and (ends_at is null or ends_at>now());
  if found and not exists(select 1 from public.bundle_items bi where bi.bundle_id=bundle.id and bi.is_required and not exists(select 1 from public.cart_items ci join public.product_variants v on v.id=ci.variant_id where ci.cart_id=v_cart_id and v.product_id=bi.product_id and (bi.variant_id is null or bi.variant_id=ci.variant_id))) then
   select coalesce(sum(ci.quantity*v.selling_price_paise),0)::integer into bundle_sum from public.bundle_items bi join public.cart_items ci on true join public.product_variants v on v.id=ci.variant_id and v.product_id=bi.product_id where bi.bundle_id=bundle.id and ci.cart_id=v_cart_id;
   if bundle.fixed_price_paise is not null then discount:=greatest(discount,greatest(bundle_sum-bundle.fixed_price_paise,0));end if;
  end if;
 end if;
 discount:=least(discount,subtotal);
 select * into method from public.shipping_methods where code=p_delivery_method and is_active;
 if not found then raise exception 'delivery_method_unavailable';end if;
 shipping:=case when method.free_threshold_paise is not null and subtotal-discount>=method.free_threshold_paise then 0 else method.charge_paise end;
 tax_bps:=public.commerce_setting_int('tax_rate_basis_points',0);
 tax:=floor((subtotal-discount)*tax_bps/10000.0)::integer;
 select jsonb_build_object('subtotal_paise',subtotal,'discount_paise',discount,'shipping_paise',shipping,'tax_paise',tax,'total_paise',subtotal-discount+shipping+tax,'coupon_code',case when coupon.id is null then null else coupon.code end,'bundle_id',case when bundle.id is null then null else bundle.id end,'delivery_method',method.code,'invalid_items',invalid_count,'items',coalesce(jsonb_agg(jsonb_build_object('variant_id',v.id,'product_id',p.id,'name',p.name,'sku',v.sku,'quantity',ci.quantity,'unit_price_paise',v.selling_price_paise,'available',greatest(coalesce(i.quantity_on_hand-i.quantity_reserved,0),0),'valid',v.is_active and p.status='published' and coalesce(i.quantity_on_hand-i.quantity_reserved,0)>=ci.quantity)),'[]'::jsonb)) into result from public.cart_items ci join public.product_variants v on v.id=ci.variant_id join public.products p on p.id=v.product_id left join public.inventory i on i.variant_id=v.id where ci.cart_id=v_cart_id;
 return result;
end;$$;
revoke all on function public.calculate_cart(text,text,uuid) from public;
grant execute on function public.calculate_cart(text,text,uuid) to authenticated;

create or replace function public.create_order(shipping_address jsonb,idempotency_key text,coupon_code text default null,billing_address jsonb default null,p_delivery_method text default 'standard',p_payment_method text default 'cod',p_bundle_id uuid default null)
returns uuid language plpgsql security definer set search_path='' as $$
declare uid uuid:=(select auth.uid());v_cart_id uuid;existing uuid;created uuid;quote jsonb;item record;cod_enabled boolean:=false;
begin
 if uid is null then raise exception 'authentication_required' using errcode='42501';end if;
 if length(trim(idempotency_key))<8 then raise exception 'invalid_idempotency_key';end if;
 if not(shipping_address ?& array['recipient_name','line1','city','state','postal_code','country_code']) then raise exception 'incomplete_shipping_address';end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(uid::text||':'||trim(idempotency_key),0));
 select id into existing from public.orders where user_id=uid and orders.idempotency_key=create_order.idempotency_key;if existing is not null then return existing;end if;
 if p_payment_method<>'cod' then raise exception 'online_payment_not_configured';end if;
 select coalesce((value#>>'{}')::boolean,false) into cod_enabled from public.website_settings where key='cod_eligible';
 if not cod_enabled then raise exception 'cod_not_enabled';end if;
 select id into v_cart_id from public.carts where user_id=uid and status='active' for update;if v_cart_id is null then raise exception 'active_cart_not_found';end if;
 perform 1 from public.inventory i join public.cart_items ci on ci.variant_id=i.variant_id where ci.cart_id=v_cart_id for update of i;
 quote:=public.calculate_cart(coupon_code,p_delivery_method,p_bundle_id);
 if (quote->>'invalid_items')::integer>0 or jsonb_array_length(quote->'items')=0 then raise exception 'one_or_more_items_unavailable';end if;
 insert into public.orders(user_id,idempotency_key,status,payment_status,payment_method,delivery_method,subtotal_paise,discount_paise,shipping_paise,tax_paise,total_paise,email,phone,shipping_address,billing_address,coupon_code,expires_at)
 values(uid,trim(idempotency_key),'confirmed','pending','cod',p_delivery_method,(quote->>'subtotal_paise')::integer,(quote->>'discount_paise')::integer,(quote->>'shipping_paise')::integer,(quote->>'tax_paise')::integer,(quote->>'total_paise')::integer,(select email from auth.users where id=uid),shipping_address->>'phone',shipping_address,coalesce(billing_address,shipping_address),quote->>'coupon_code',now()+interval '7 days') returning id into created;
 insert into public.order_items(order_id,product_id,variant_id,sku,product_name,variant_name,product_snapshot,quantity,unit_price_paise,discount_paise,line_total_paise)
 select created,p.id,v.id,v.sku,p.name,v.title,jsonb_build_object('external_id',p.external_id,'slug',p.slug,'name',p.name,'sku',v.sku,'attributes',v.attributes,'unit_price_paise',v.selling_price_paise),ci.quantity,v.selling_price_paise,0,ci.quantity*v.selling_price_paise from public.cart_items ci join public.product_variants v on v.id=ci.variant_id join public.products p on p.id=v.product_id where ci.cart_id=v_cart_id;
 for item in select ci.variant_id,ci.quantity from public.cart_items ci where ci.cart_id=v_cart_id loop
  update public.inventory set quantity_reserved=quantity_reserved+item.quantity,updated_at=now() where variant_id=item.variant_id;
  insert into public.inventory_transactions(variant_id,transaction_type,quantity_delta,reference_type,reference_id,idempotency_key,note,created_by) values(item.variant_id,'reservation',item.quantity,'order',created,idempotency_key||':'||item.variant_id,'COD order reservation',uid);
 end loop;
 if quote->>'coupon_code' is not null then insert into public.coupon_usage(coupon_id,user_id,order_id,discount_paise) select id,uid,created,(quote->>'discount_paise')::integer from public.coupons where code=quote->>'coupon_code';end if;
 insert into public.order_status_history(order_id,to_status,note,changed_by) values(created,'confirmed','COD order confirmed',uid);
 insert into public.notifications(user_id,type,title,body,data) values(uid,'order.confirmed','Order confirmed','Your order has been confirmed.',jsonb_build_object('order_id',created));
 update public.carts set status='converted',updated_at=now() where id=v_cart_id;
 insert into public.audit_logs(actor_id,action,table_name,record_id,new_data) values(uid,'order.create','orders',created::text,quote);
 return created;
end;$$;
revoke all on function public.create_order(jsonb,text,text,jsonb,text,text,uuid) from public;
grant execute on function public.create_order(jsonb,text,text,jsonb,text,text,uuid) to authenticated;
