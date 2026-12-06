-- Serialize retries for the same customer/idempotency key before checking for an existing order.
create or replace function public.create_order(shipping_address jsonb,idempotency_key text,coupon_code text default null,billing_address jsonb default null,p_delivery_method text default 'standard',p_payment_method text default 'cod',p_bundle_id uuid default null)
returns uuid language plpgsql security definer set search_path='' as $$
declare uid uuid:=(select auth.uid());cart_id uuid;existing uuid;created uuid;quote jsonb;item record;cod_enabled boolean:=false;
begin
 if uid is null then raise exception 'authentication_required' using errcode='42501';end if;
 if length(trim(idempotency_key))<8 then raise exception 'invalid_idempotency_key';end if;
 if not(shipping_address ?& array['recipient_name','line1','city','state','postal_code','country_code']) then raise exception 'incomplete_shipping_address';end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(uid::text||':'||trim(idempotency_key),0));
 select id into existing from public.orders where user_id=uid and orders.idempotency_key=create_order.idempotency_key;if existing is not null then return existing;end if;
 if p_payment_method<>'cod' then raise exception 'online_payment_not_configured';end if;
 select coalesce((value#>>'{}')::boolean,false) into cod_enabled from public.website_settings where key='cod_eligible';
 if not cod_enabled then raise exception 'cod_not_enabled';end if;
 select id into cart_id from public.carts where user_id=uid and status='active' for update;if cart_id is null then raise exception 'active_cart_not_found';end if;
 perform 1 from public.inventory i join public.cart_items ci on ci.variant_id=i.variant_id where ci.cart_id=cart_id for update of i;
 quote:=public.calculate_cart(coupon_code,p_delivery_method,p_bundle_id);
 if (quote->>'invalid_items')::integer>0 or jsonb_array_length(quote->'items')=0 then raise exception 'one_or_more_items_unavailable';end if;
 insert into public.orders(user_id,idempotency_key,status,payment_status,payment_method,delivery_method,subtotal_paise,discount_paise,shipping_paise,tax_paise,total_paise,email,phone,shipping_address,billing_address,coupon_code,expires_at)
 values(uid,trim(idempotency_key),'confirmed','pending','cod',p_delivery_method,(quote->>'subtotal_paise')::integer,(quote->>'discount_paise')::integer,(quote->>'shipping_paise')::integer,(quote->>'tax_paise')::integer,(quote->>'total_paise')::integer,(select email from auth.users where id=uid),shipping_address->>'phone',shipping_address,coalesce(billing_address,shipping_address),quote->>'coupon_code',now()+interval '7 days') returning id into created;
 insert into public.order_items(order_id,product_id,variant_id,sku,product_name,variant_name,product_snapshot,quantity,unit_price_paise,discount_paise,line_total_paise)
 select created,p.id,v.id,v.sku,p.name,v.title,jsonb_build_object('external_id',p.external_id,'slug',p.slug,'name',p.name,'sku',v.sku,'attributes',v.attributes,'unit_price_paise',v.selling_price_paise),ci.quantity,v.selling_price_paise,0,ci.quantity*v.selling_price_paise from public.cart_items ci join public.product_variants v on v.id=ci.variant_id join public.products p on p.id=v.product_id where ci.cart_id=cart_id;
 for item in select ci.variant_id,ci.quantity from public.cart_items ci where ci.cart_id=cart_id loop
  update public.inventory set quantity_reserved=quantity_reserved+item.quantity,updated_at=now() where variant_id=item.variant_id;
  insert into public.inventory_transactions(variant_id,transaction_type,quantity_delta,reference_type,reference_id,idempotency_key,note,created_by) values(item.variant_id,'reservation',item.quantity,'order',created,idempotency_key||':'||item.variant_id,'COD order reservation',uid);
 end loop;
 if quote->>'coupon_code' is not null then insert into public.coupon_usage(coupon_id,user_id,order_id,discount_paise) select id,uid,created,(quote->>'discount_paise')::integer from public.coupons where code=quote->>'coupon_code';end if;
 insert into public.order_status_history(order_id,to_status,note,changed_by) values(created,'confirmed','COD order confirmed',uid);
 insert into public.notifications(user_id,type,title,body,data) values(uid,'order.confirmed','Order confirmed','Your order has been confirmed.',jsonb_build_object('order_id',created));
 update public.carts set status='converted',updated_at=now() where id=cart_id;
 insert into public.audit_logs(actor_id,action,table_name,record_id,new_data) values(uid,'order.create','orders',created::text,quote);
 return created;
end;$$;
revoke all on function public.create_order(jsonb,text,text,jsonb,text,text,uuid) from public;
grant execute on function public.create_order(jsonb,text,text,jsonb,text,text,uuid) to authenticated;

create or replace function public.release_coupon_on_cancel() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.status='cancelled' and old.status is distinct from new.status then delete from public.coupon_usage where order_id=new.id;end if;
 return new;
end;$$;
drop trigger if exists orders_release_coupon_on_cancel on public.orders;
create trigger orders_release_coupon_on_cancel after update of status on public.orders for each row execute function public.release_coupon_on_cancel();
