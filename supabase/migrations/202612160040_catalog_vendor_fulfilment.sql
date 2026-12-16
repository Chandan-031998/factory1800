begin;

alter table public.vendor_orders
  add column catalog_order_id uuid references public.orders(id) on delete restrict,
  add column vendor_invoice_number text,
  add column vendor_invoice_path text,
  add column vendor_invoice_received_at timestamptz;
create unique index vendor_order_supply_invoice_number on public.vendor_orders(vendor_id,lower(vendor_invoice_number))
  where vendor_invoice_number is not null;
create unique index vendor_orders_catalog_supplier on public.vendor_orders(catalog_order_id,vendor_id) where catalog_order_id is not null;
alter table public.vendor_order_items
  add column catalog_order_item_id uuid unique references public.order_items(id) on delete restrict,
  add column catalog_assignment_id uuid references public.catalog_vendor_assignments(id) on delete restrict,
  add column supply_price_paise integer check (supply_price_paise > 0);
alter table public.vendor_shipments
  add column pickup_scheduled_at timestamptz,
  add column picked_up_at timestamptz,
  add column inspection_result text check (inspection_result in ('passed','failed')),
  add column inspection_details jsonb,
  add column package_details text;
alter table public.vendor_notifications add column destination text;
revoke update on public.vendor_notifications from public,authenticated,anon;
revoke insert,update,delete on public.vendor_orders,public.vendor_order_items,public.vendor_order_status_history,public.vendor_shipments from public,authenticated,anon;
grant update(read_at) on public.vendor_notifications to authenticated;

create function public.allocate_catalog_vendor_orders(target uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  parent public.orders%rowtype;
  allocation uuid;
  supplier record;
begin
  select * into strict parent from public.orders where id=target for update;
  if parent.status<>'confirmed' or not (
    parent.payment_status='paid' or (parent.payment_method='cod' and parent.payment_status='pending'
      and exists(select from public.website_settings where key='cod_eligible' and value='true'::jsonb))
  ) then raise exception 'Order must be confirmed with an eligible payment'; end if;
  if exists(select from public.vendor_orders where catalog_order_id=target) then return; end if;
  if exists (
    select from public.order_items i join public.products p on p.id=i.product_id
      join public.catalog_vendor_assignments a on a.product_id=p.id and a.ended_at is null
    where i.order_id=target and (a.confirmed_at is null or not public.catalog_vendor_eligible(a.vendor_id,p.category_id))
  ) then raise exception 'one_or_more_items_unavailable'; end if;
  for supplier in
    select a.vendor_id, sum(i.quantity::bigint*a.supply_price_paise)/100.0 as payable
    from public.order_items i join public.catalog_vendor_assignments a on a.product_id=i.product_id and a.ended_at is null
    where i.order_id=target group by a.vendor_id order by a.vendor_id
  loop
    insert into public.vendor_orders(vendor_id,catalog_order_id,source_order_reference,order_number,payment_status,vendor_earnings)
      values(supplier.vendor_id,target,parent.order_number,parent.order_number,parent.payment_status::text,supplier.payable)
      returning id into allocation;
    insert into public.vendor_order_items(vendor_order_id,source_order_item_reference,catalog_order_item_id,
      catalog_assignment_id,supply_price_paise,product_name,variant_description,quantity,unit_price,vendor_earnings,image_path)
      select allocation,i.id::text,i.id,a.id,a.supply_price_paise,i.product_name,
        concat_ws(' · ',nullif(i.variant_name,''),i.sku),i.quantity,a.supply_price_paise/100.0,
        i.quantity::bigint*a.supply_price_paise/100.0,
        (select m.storage_path from public.product_images m where m.product_id=i.product_id and
          (m.variant_id is null or m.variant_id=i.variant_id) order by (m.variant_id is not null) desc,m.is_primary desc,m.sort_order,m.id limit 1)
      from public.order_items i join public.catalog_vendor_assignments a on a.product_id=i.product_id
        and a.ended_at is null and a.vendor_id=supplier.vendor_id
      where i.order_id=target;
    insert into public.vendor_order_status_history(vendor_order_id,to_status,note)
      values(allocation,'new','Allocated at checkout confirmation');
    insert into public.vendor_notifications(vendor_id,title,body,destination)
      values(supplier.vendor_id,'New customer order',parent.order_number||' is awaiting acceptance.','/orders/'||allocation);
  end loop;
end
$$;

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
 select jsonb_build_object('subtotal_paise',subtotal,'discount_paise',discount,'shipping_paise',shipping,'tax_paise',tax,'total_paise',subtotal-discount+shipping+tax,'coupon_code',case when coupon.id is null then null else coupon.code end,'bundle_id',case when bundle.id is null then null else bundle.id end,'delivery_method',method.code,'invalid_items',invalid_count,'items',coalesce(jsonb_agg(jsonb_build_object('variant_id',v.id,'product_id',p.id,'name',p.name,'sku',v.sku,'quantity',ci.quantity,'unit_price_paise',v.selling_price_paise,'available',case when public.catalog_product_routable(p.id) then greatest(coalesce(i.quantity_on_hand-i.quantity_reserved,0),0) else 0 end,'valid',v.is_active and p.status='published' and p.published_at<=now() and public.catalog_product_routable(p.id) and coalesce(i.quantity_on_hand-i.quantity_reserved,0)>=ci.quantity)),'[]'::jsonb)) into result from public.cart_items ci join public.product_variants v on v.id=ci.variant_id join public.products p on p.id=v.product_id left join public.inventory i on i.variant_id=v.id where ci.cart_id=v_cart_id;
 return result;
end;$$;

create or replace function public.search_catalog(
  p_page integer default 1, p_page_size integer default 24, p_query text default null,
  p_category text default null, p_fabric text default null, p_occasion text default null,
  p_colour text default null, p_collection text default null, p_subcategory text default null,
  p_max_price_paise integer default null, p_new_only boolean default false, p_bestsellers_only boolean default false,
  p_sort text default 'recommended', p_slug text default null, p_ids uuid[] default null
) returns jsonb language sql stable security definer set search_path='' as $$
with candidates as (
  select p.*, c.name category_name, c.slug category_slug, f.name fabric_name, o.name occasion_name,
    co.name colour_name, co.hex_code colour_hex, min(v.selling_price_paise) min_price,
    min(v.original_price_paise) filter(where v.original_price_paise is not null) original_price
  from public.products p join public.categories c on c.id=p.category_id
  left join public.fabrics f on f.id=p.fabric_id left join public.occasions o on o.id=p.occasion_id
  left join public.colours co on co.id=p.primary_colour_id
  join public.product_variants v on v.product_id=p.id and v.is_active
  where p.status='published' and p.published_at<=now() and c.is_active
    and (p_slug is null or p.slug=p_slug) and (p_ids is null or p.id=any(p_ids))
    and (p_category is null or c.slug=p_category)
    and (p_fabric is null or lower(f.name)=lower(p_fabric))
    and (p_occasion is null or lower(o.name)=lower(p_occasion))
    and (p_colour is null or lower(co.name)=lower(p_colour))
    and (p_subcategory is null or lower(p.metadata->>'subcategory')=lower(p_subcategory))
    and (not p_new_only or p.is_new) and (not p_bestsellers_only or p.is_bestseller)
    and (p_query is null or trim(p_query)='' or concat_ws(' ',p.name,p.description,p.external_id,f.name,o.name,co.name,p.metadata->>'subcategory') ilike '%'||trim(p_query)||'%')
    and (p_collection is null or exists(select 1 from public.collection_products cp join public.collections cl on cl.id=cp.collection_id where cp.product_id=p.id and cl.status='published' and lower(cl.name)=lower(p_collection)))
  group by p.id,c.name,c.slug,f.name,o.name,co.name,co.hex_code
  having p_max_price_paise is null or min(v.selling_price_paise)<=p_max_price_paise
), ordered as (
  select *, row_number() over(order by
    case when p_sort='low' then min_price end asc,
    case when p_sort='high' then min_price end desc,
    case when p_sort='new' then published_at end desc,
    is_featured desc,is_bestseller desc,published_at desc,id) ord
  from candidates
), paged as (
  select *,public.catalog_product_routable(id) as routable from ordered order by ord offset (greatest(p_page,1)-1)*least(greatest(p_page_size,1),60) limit least(greatest(p_page_size,1),60)
)
select jsonb_build_object(
  'total',(select count(*) from candidates),
  'page',greatest(p_page,1),'pageSize',least(greatest(p_page_size,1),60),
  'items',coalesce((select jsonb_agg(jsonb_build_object(
    'id',p.id,'externalId',p.external_id,'slug',p.slug,'name',p.name,'category',p.category_name,
    'subcategory',coalesce(p.metadata->>'subcategory',''),'fabric',coalesce(p.fabric_name,''),'occasion',coalesce(p.occasion_name,''),
    'colour',coalesce(p.colour_name,''),'description',p.description,'care',coalesce(p.care_instructions,''),
    'price',p.min_price,'originalPrice',p.original_price,'isNew',p.is_new,'isBestseller',p.is_bestseller,
    'collection',coalesce((select cl.name from public.collection_products cp join public.collections cl on cl.id=cp.collection_id where cp.product_id=p.id and cl.status='published' order by cp.sort_order limit 1),''),
    'images',coalesce((select jsonb_agg(jsonb_build_object('path',pi.storage_path,'alt',pi.alt_text) order by pi.sort_order) from public.product_images pi where pi.product_id=p.id),'[]'::jsonb),
    'variants',coalesce((select jsonb_agg(jsonb_build_object('id',v.id,'sku',v.sku,'title',v.title,'price',v.selling_price_paise,'originalPrice',v.original_price_paise,'size',s.code,'colour',vc.name,'colourHex',vc.hex_code,'available',p.routable and coalesce(i.quantity_on_hand-i.quantity_reserved,0)>0) order by s.sort_order nulls first,v.sku)
      from public.product_variants v left join public.sizes s on s.id=v.size_id left join public.colours vc on vc.id=v.colour_id left join public.inventory i on i.variant_id=v.id where v.product_id=p.id and v.is_active),'[]'::jsonb),
    'matchingIds',coalesce((select jsonb_agg(mp.matching_product_id order by mp.sort_order) from public.matching_products mp join public.products m on m.id=mp.matching_product_id where mp.product_id=p.id and m.status='published'),'[]'::jsonb)
  ) order by p.ord) from paged p),'[]'::jsonb)
);
$$;

-- The app's checkout edge function already calls this RPC. No browser-side allocation RPC is needed.
create or replace function public.create_order(shipping_address jsonb,idempotency_key text,coupon_code text default null,billing_address jsonb default null,p_delivery_method text default 'standard',p_payment_method text default 'cod',p_bundle_id uuid default null)
returns uuid language plpgsql security definer set search_path='' as $$
declare uid uuid:=(select auth.uid());v_cart_id uuid;existing uuid;created uuid;quote jsonb;item record;cod_enabled boolean:=false;
begin
 if uid is null then raise exception 'authentication_required' using errcode='42501';end if;
 if coalesce(length(trim(idempotency_key)),0)<8 then raise exception 'invalid_idempotency_key';end if;
 if not(shipping_address ?& array['recipient_name','line1','city','state','postal_code','country_code']) then raise exception 'incomplete_shipping_address';end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(uid::text||':'||trim(idempotency_key),0));
 select id into existing from public.orders where user_id=uid and orders.idempotency_key=trim(create_order.idempotency_key);if existing is not null then return existing;end if;
 if p_payment_method is distinct from 'cod' then raise exception 'online_payment_not_configured';end if;
 select coalesce((value#>>'{}')::boolean,false) into cod_enabled from public.website_settings where key='cod_eligible';
 if not coalesce(cod_enabled,false) then raise exception 'cod_not_enabled';end if;
 select id into v_cart_id from public.carts where user_id=uid and status='active' for update;if v_cart_id is null then raise exception 'active_cart_not_found';end if;
 perform 1 from public.inventory i join public.cart_items ci on ci.variant_id=i.variant_id join public.product_variants v on v.id=i.variant_id where ci.cart_id=v_cart_id order by v.product_id,i.variant_id for update of i;
 quote:=public.calculate_cart(coupon_code,p_delivery_method,p_bundle_id);
 if (quote->>'invalid_items')::integer>0 or jsonb_array_length(quote->'items')=0 then raise exception 'one_or_more_items_unavailable';end if;
 insert into public.orders(user_id,idempotency_key,status,payment_status,payment_method,delivery_method,subtotal_paise,discount_paise,shipping_paise,tax_paise,total_paise,email,phone,shipping_address,billing_address,coupon_code,expires_at)
 values(uid,trim(idempotency_key),'confirmed','pending','cod',p_delivery_method,(quote->>'subtotal_paise')::integer,(quote->>'discount_paise')::integer,(quote->>'shipping_paise')::integer,(quote->>'tax_paise')::integer,(quote->>'total_paise')::integer,(select email from auth.users where id=uid),shipping_address->>'phone',shipping_address,coalesce(billing_address,shipping_address),quote->>'coupon_code',now()+interval '7 days') returning id into created;
 insert into public.order_items(order_id,product_id,variant_id,sku,product_name,variant_name,product_snapshot,quantity,unit_price_paise,discount_paise,line_total_paise)
 select created,lines.product_id,lines.variant_id,lines.sku,lines.name,lines.title,
   jsonb_build_object('external_id',lines.external_id,'slug',lines.slug,'name',lines.name,'sku',lines.sku,
     'attributes',lines.attributes,'unit_price_paise',lines.selling_price_paise,'image_path',lines.image_path),
   lines.quantity,lines.selling_price_paise,pricing.discount,lines.gross-pricing.discount
 from (
   select p.id product_id,v.id variant_id,v.sku,p.name,v.title,p.external_id,p.slug,v.attributes,v.selling_price_paise,
     ci.quantity,ci.quantity*v.selling_price_paise gross,
     sum(ci.quantity::bigint*v.selling_price_paise) over (order by ci.id) cumulative,
     (select im.storage_path from public.product_images im where im.product_id=p.id and (im.variant_id is null or im.variant_id=v.id)
       order by (im.variant_id is not null) desc,im.is_primary desc,im.sort_order,im.id limit 1) image_path
   from public.cart_items ci join public.product_variants v on v.id=ci.variant_id join public.products p on p.id=v.product_id
   where ci.cart_id=v_cart_id
 ) lines cross join lateral (
   select coalesce((lines.cumulative*(quote->>'discount_paise')::bigint/nullif((quote->>'subtotal_paise')::bigint,0)) -
     ((lines.cumulative-lines.gross)*(quote->>'discount_paise')::bigint/nullif((quote->>'subtotal_paise')::bigint,0)),0)::integer as discount
 ) pricing;
 for item in select ci.variant_id,ci.quantity from public.cart_items ci where ci.cart_id=v_cart_id loop
  update public.inventory set quantity_reserved=quantity_reserved+item.quantity,updated_at=now() where variant_id=item.variant_id;
  insert into public.inventory_transactions(variant_id,transaction_type,quantity_delta,reference_type,reference_id,idempotency_key,note,created_by) values(item.variant_id,'reservation',item.quantity,'order',created,created::text||':'||item.variant_id,'COD order reservation',uid);
 end loop;
 perform public.allocate_catalog_vendor_orders(created);
 if quote->>'coupon_code' is not null then insert into public.coupon_usage(coupon_id,user_id,order_id,discount_paise) select id,uid,created,(quote->>'discount_paise')::integer from public.coupons where code=quote->>'coupon_code';end if;
 insert into public.order_status_history(order_id,to_status,note,changed_by) values(created,'confirmed','COD order confirmed',uid);
 insert into public.notifications(user_id,type,title,body,data) values(uid,'order.confirmed','Order confirmed','Your order has been confirmed.',jsonb_build_object('order_id',created));
 update public.carts set status='converted',updated_at=now() where id=v_cart_id;
 insert into public.audit_logs(actor_id,action,table_name,record_id,new_data) values(uid,'order.create','orders',created::text,quote);
 return created;
end;$$;

create function public.catalog_vendor_status_change(target uuid, next_status text, note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  work public.vendor_orders%rowtype;
  parent public.orders%rowtype;
  operator boolean := coalesce(public.vendor_admin_authorized(),false);
  allowed boolean;
begin
  select * into strict work from public.vendor_orders where id=target and catalog_order_id is not null;
  if operator then
    perform public.require_vendor_admin(work.vendor_id);
  elsif not coalesce(public.is_vendor_member(work.vendor_id),false) or not exists (
    select from public.vendors v where v.id=work.vendor_id and v.status='approved'
  ) then raise exception 'Fulfilment unavailable' using errcode='42501'; end if;
  select * into strict parent from public.orders where id=work.catalog_order_id for update;
  select * into strict work from public.vendor_orders where id=target for update;
  if work.status=next_status then return; end if;
  allowed := case work.status
    when 'new' then next_status='accepted'
    when 'accepted' then next_status='processing'
    when 'processing' then next_status='ready_to_ship'
    when 'ready_to_ship' then operator and next_status='shipped' and exists (
      select from public.vendor_shipments s where s.vendor_order_id=target and s.fulfilment_type='factory1800'
        and s.picked_up_at is not null and s.inspection_result='passed' and s.awb_number is not null and s.status='dispatched')
    when 'shipped' then operator and next_status='delivered'
    when 'delivered' then operator and next_status='returned' and parent.status in ('return_requested','returned')
    else false end;
  if parent.status='cancelled' or not coalesce(allowed,false) or length(note)>2000 then
    raise exception 'Invalid fulfilment transition';
  end if;
  update public.vendor_orders set status=next_status,updated_at=now(),
    accepted_at=case when next_status='accepted' then now() else accepted_at end,
    shipped_at=case when next_status='shipped' then now() else shipped_at end,
    delivered_at=case when next_status='delivered' then now() else delivered_at end
    where id=target;
  update public.vendor_order_items set status=next_status where vendor_order_id=target and status<>'cancelled';
  insert into public.vendor_order_status_history(vendor_order_id,from_status,to_status,note,changed_by)
    values(target,work.status,next_status,nullif(btrim(note),''),auth.uid());
  if next_status='ready_to_ship' then
    insert into public.vendor_shipments(vendor_order_id,fulfilment_type) values(target,'factory1800');
  elsif next_status in ('delivered','returned') then
    update public.vendor_shipments set status=next_status where vendor_order_id=target and fulfilment_type='factory1800';
  end if;
  insert into public.notifications(user_id,type,title,body,data)
    select ur.user_id,'catalog.vendor_order_status','Vendor fulfilment updated',
      work.order_number||' · '||replace(next_status,'_',' '),jsonb_build_object('url','/admin/vendors/orders/'||target)
    from public.user_roles ur join public.roles r on r.id=ur.role_id where r.code='admin' and ur.user_id<>auth.uid();
end
$$;

create function public.admin_catalog_vendor_logistics(target uuid, operation text, payload jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  work public.vendor_orders%rowtype;
  s public.vendor_shipments%rowtype;
  photo text;
  scheduled timestamptz;
  result text;
begin
  perform public.require_vendor_admin();
  select * into strict work from public.vendor_orders where id=target and catalog_order_id is not null;
  perform public.require_vendor_admin(work.vendor_id);
  perform from public.orders where id=work.catalog_order_id for update;
  select * into strict work from public.vendor_orders where id=target for update;
  select * into strict s from public.vendor_shipments where vendor_order_id=target and fulfilment_type='factory1800' for update;
  if work.status<>'ready_to_ship' or length(payload::text)>10000 then raise exception 'Logistics task unavailable'; end if;
  case operation
    when 'schedule' then
      scheduled := (payload->>'scheduled_at')::timestamptz;
      if scheduled is null or scheduled<=now() or s.picked_up_at is not null
        or length(coalesce(btrim(payload->>'package_details'),'')) not between 1 and 1000 then raise exception 'Enter a future pickup and package details'; end if;
      update public.vendor_shipments set pickup_scheduled_at=scheduled,status='pickup_requested',
        package_details=btrim(payload->>'package_details') where id=s.id;
    when 'handover' then
      if s.pickup_scheduled_at is null or s.picked_up_at is not null then raise exception 'Schedule a pickup before recording handover'; end if;
      update public.vendor_shipments set picked_up_at=now() where id=s.id;
    when 'inspection' then
      result := payload->>'result';
      if s.picked_up_at is null or result is null or result not in ('passed','failed')
        or length(coalesce(btrim(payload->>'condition'),'')) not between 1 and 1000 then
        raise exception 'Record the handover and enter product condition and inspection result';
      end if;
      if result='failed' and (nullif(btrim(payload->>'rejection_reason'),'') is null or
        nullif(btrim(payload->>'replacement_instructions'),'') is null) then raise exception 'Record the rejection reason and correction instructions'; end if;
      if result='passed' and (payload->'product_verified' is distinct from 'true'::jsonb or
        payload->'quantity_verified' is distinct from 'true'::jsonb or payload->'variant_verified' is distinct from 'true'::jsonb or
        payload->'packaging_verified' is distinct from 'true'::jsonb or payload->'customization_verified' is distinct from 'true'::jsonb) then
        raise exception 'Complete the inspection checklist';
      end if;
      if payload ? 'photos' then
        if jsonb_typeof(payload->'photos')<>'array' then raise exception 'Inspection photos must be a list'; end if;
        if jsonb_array_length(payload->'photos')>5 then raise exception 'Upload up to five inspection photos'; end if;
        for photo in select jsonb_array_elements_text(payload->'photos') loop
          if photo is null or split_part(photo,'/',1)<>auth.uid()::text or not exists (
            select from storage.objects where bucket_id='return-attachments' and name=photo and metadata->>'mimetype' in ('image/jpeg','image/png','image/webp')
          ) then raise exception 'Invalid inspection photo' using errcode='42501'; end if;
        end loop;
      end if;
      update public.vendor_shipments set inspection_result=result,inspection_details=jsonb_build_object(
        'condition',payload->>'condition','product_verified',payload->'product_verified','quantity_verified',payload->'quantity_verified',
        'variant_verified',payload->'variant_verified','packaging_verified',payload->'packaging_verified',
        'customization_verified',payload->'customization_verified','rejection_reason',payload->>'rejection_reason',
        'replacement_instructions',payload->>'replacement_instructions','inspected_by',auth.uid(),'inspected_at',now()) where id=s.id;
    when 'dispatch' then
      if s.inspection_result is distinct from 'passed' or nullif(btrim(payload->>'courier'),'') is null or
        nullif(btrim(payload->>'tracking_number'),'') is null
        or (nullif(btrim(payload->>'tracking_url'),'') is not null and (payload->>'tracking_url') !~ '^https://[^[:space:]]+$') then
        raise exception 'Pass quality inspection and provide courier and tracking details';
      end if;
      update public.vendor_shipments set provider_code=btrim(payload->>'courier'),awb_number=btrim(payload->>'tracking_number'),
        tracking_url=nullif(btrim(payload->>'tracking_url'),''),status='dispatched',dispatch_at=now(),
        expected_delivery_at=(payload->>'expected_delivery_at')::timestamptz where id=s.id;
      perform public.catalog_vendor_status_change(target,'shipped','Factory1800 dispatched shipment');
    else raise exception 'Unknown logistics operation';
  end case;
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'catalog.vendor_'||operation,'vendor_shipments',s.id::text,payload);
  if operation in ('schedule','dispatch') or (operation='inspection' and result='failed') then
    insert into public.vendor_notifications(vendor_id,title,body,destination)
      values(work.vendor_id,case operation when 'schedule' then 'Pickup scheduled' when 'dispatch' then 'Shipment dispatched'
        else 'Quality inspection failed' end,work.order_number||coalesce(' · '||(payload->>'replacement_instructions'),''),
        '/orders/'||work.id);
  end if;
end
$$;

create function public.admin_dispatch_consolidated_catalog_order(parent uuid, fulfilments uuid[], payload jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare target uuid;
begin
  perform public.require_vendor_admin();
  if coalesce(cardinality(fulfilments),0) not between 2 and 100
    or (select count(distinct f) from unnest(fulfilments) f)<>cardinality(fulfilments) then
    raise exception 'Choose at least two distinct vendor fulfilments';
  end if;
  perform from public.orders where id=parent for update;
  for target in select f from unnest(fulfilments) f order by f loop
    if not exists(select from public.vendor_orders w where w.catalog_order_id=parent and w.id=target) then
      raise exception 'All selected fulfilments must belong to this order';
    end if;
    perform public.admin_catalog_vendor_logistics(target,'dispatch',payload);
  end loop;
end
$$;
revoke all on function public.admin_dispatch_consolidated_catalog_order(uuid,uuid[],jsonb) from public,anon,authenticated;
grant execute on function public.admin_dispatch_consolidated_catalog_order(uuid,uuid[],jsonb) to authenticated;

create function public.catalog_vendor_order_parent_guard()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status is not distinct from old.status then return new; end if;
  if new.status='shipped' and exists (
    select from public.vendor_orders where catalog_order_id=new.id and status not in ('shipped','delivered','returned','cancelled')
  ) then raise exception 'All vendor fulfilments must dispatch before the parent order ships'; end if;
  if new.status='delivered' and exists (
    select from public.vendor_orders where catalog_order_id=new.id and status not in ('delivered','returned','cancelled')
  ) then raise exception 'All vendor fulfilments must be delivered before the parent order'; end if;
  if new.status='cancelled' and old.payment_status in ('paid','partially_refunded')
    and exists(select from public.vendor_orders where catalog_order_id=new.id) then
    raise exception 'Record the applicable refund before cancelling a paid marketplace order';
  end if;
  if new.status='refunded' and new.payment_status<>'refunded'
    and exists(select from public.vendor_orders where catalog_order_id=new.id) then
    raise exception 'Record the confirmed refund before marking the order refunded';
  end if;
  if new.status='cancelled' and exists (
    select from public.vendor_orders where catalog_order_id=new.id and status in ('shipped','delivered','returned')
  ) then raise exception 'A dispatched order requires return handling'; end if;
  return new;
end
$$;

create function public.catalog_vendor_order_parent_sync()
returns trigger language plpgsql security definer set search_path = '' as $$
declare item record;
begin
  if new.payment_status is distinct from old.payment_status then
    update public.vendor_orders set payment_status=case when new.payment_status='partially_refunded' then 'paid' else new.payment_status::text end,
      updated_at=now() where catalog_order_id=new.id;
  end if;
  if new.status='cancelled' and old.status<>new.status then
    insert into public.vendor_order_status_history(vendor_order_id,from_status,to_status,note,changed_by)
      select id,status,'cancelled','Parent order cancelled',auth.uid() from public.vendor_orders where catalog_order_id=new.id;
    insert into public.vendor_notifications(vendor_id,title,body,destination)
      select vendor_id,'Customer order cancelled',new.order_number,'/orders/'||id
      from public.vendor_orders where catalog_order_id=new.id;
    update public.vendor_order_items i set status='cancelled' from public.vendor_orders w
      where i.vendor_order_id=w.id and w.catalog_order_id=new.id;
    update public.vendor_orders set status='cancelled',updated_at=now() where catalog_order_id=new.id;
    -- A release from a previous assignment cannot become saleable stock for the current seller.
    if new.inventory_released_at is not null and old.inventory_released_at is null then
      for item in
        select i.variant_id,i.quantity from public.order_items i
        left join public.vendor_order_items vi on vi.catalog_order_item_id=i.id
        left join public.catalog_vendor_assignments a on a.product_id=i.product_id and a.ended_at is null
        where i.order_id=new.id and i.variant_id is not null
          and (a.id is distinct from vi.catalog_assignment_id or (a.id is not null and a.confirmed_at is null))
        order by i.variant_id
      loop
        update public.inventory set quantity_on_hand=quantity_on_hand-item.quantity,updated_at=now()
          where variant_id=item.variant_id;
        insert into public.inventory_transactions(variant_id,transaction_type,quantity_delta,reference_type,reference_id,note,created_by)
          values(item.variant_id,'adjustment',-item.quantity,'order',new.id,'Release belonged to a previous supplier',auth.uid());
      end loop;
    end if;
  end if;
  return new;
end
$$;

create trigger catalog_vendor_parent_guard before update of status on public.orders
  for each row execute function public.catalog_vendor_order_parent_guard();
create trigger catalog_vendor_parent_sync after update of status,payment_status on public.orders
  for each row execute function public.catalog_vendor_order_parent_sync();

create function public.admin_catalog_order_allocations(parent uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_vendor_admin();
  return coalesce((
    select jsonb_agg(jsonb_build_object('id',w.id,'status',w.status,'vendor_name',v.store_name,
      'can_consolidate',w.status='ready_to_ship' and exists(select from public.vendor_shipments s where s.vendor_order_id=w.id
        and s.fulfilment_type='factory1800' and s.inspection_result='passed' and s.picked_up_at is not null),
      'earnings',w.vendor_earnings,'items',(select jsonb_agg(jsonb_build_object(
        'id',i.id,'catalog_order_item_id',i.catalog_order_item_id,'name',i.product_name,'quantity',i.quantity,
        'variant',i.variant_description,'image_path',i.image_path,'supply_price_paise',i.supply_price_paise,'status',i.status) order by i.id)
        from public.vendor_order_items i where i.vendor_order_id=w.id)) order by v.store_name,w.id)
    from public.vendor_orders w join public.vendors v on v.id=w.vendor_id where w.catalog_order_id=parent
  ),'[]'::jsonb);
end
$$;

create function public.admin_catalog_vendor_pickup(target uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_vendor_admin();
  return (
    select jsonb_build_object('parent_id',w.catalog_order_id,'invoice_number',w.vendor_invoice_number,'invoice_path',w.vendor_invoice_path,'pickup_address',
      (select concat_ws(', ',a.address_line1,a.city,a.postal_code,a.country)
        from public.vendor_addresses a where a.vendor_id=w.vendor_id and a.address_type='pickup' limit 1),
      'shipment',(select to_jsonb(s)||jsonb_build_object('inspection_photos',(
          select a.new_data->'photos' from public.audit_logs a where a.table_name='vendor_shipments'
            and a.record_id=s.id::text and a.action='catalog.vendor_inspection' order by a.created_at desc,a.id desc limit 1))
        from public.vendor_shipments s where s.vendor_order_id=w.id and s.fulfilment_type='factory1800' limit 1))
    from public.vendor_orders w where w.id=target and w.catalog_order_id is not null
  );
end
$$;

create function public.my_catalog_order_shipments(target uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'courier',s.provider_code,'tracking_number',s.awb_number,
    'tracking_url',s.tracking_url,'status',s.status,'expected_delivery_at',s.expected_delivery_at) order by s.created_at,s.id),'[]'::jsonb)
  from public.orders o join public.vendor_orders w on w.catalog_order_id=o.id
    join public.vendor_shipments s on s.vendor_order_id=w.id
  where o.id=target and o.user_id=auth.uid() and s.status in ('dispatched','in_transit','delivered','returned')
$$;

create or replace function public.track_my_order(p_order_number text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare result jsonb;
begin
  select jsonb_build_object('order',to_jsonb(o),
    'history',coalesce((select jsonb_agg(to_jsonb(h) order by h.created_at) from public.order_status_history h where h.order_id=o.id),'[]'::jsonb),
    'shipments',coalesce((select jsonb_agg(to_jsonb(s) order by s.created_at) from public.shipments s where s.order_id=o.id),'[]'::jsonb),
    'vendor_shipments',public.my_catalog_order_shipments(o.id))
    into result from public.orders o where o.order_number=p_order_number and o.user_id=auth.uid();
  if result is null then raise exception 'order_not_found'; end if;
  return result;
end
$$;

create or replace function public.admin_vendor_operational_list(resource text, target uuid default null, q text default '',
  page_number integer default 1, page_size integer default 25)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare
  source_sql text;
  fields text;
  filter_field text;
  result jsonb;
begin
  perform public.require_vendor_admin();
  if page_number not between 1 and 100000 or page_size not between 1 and 100 or length(q)>120 then
    raise exception 'Invalid search or pagination' using errcode='22023';
  end if;
  -- The caller can select only these explicit projections. No confidential address,
  -- buyer contact, confidential quote costing, support body or private path is returned.
  case resource
    when 'products' then
      fields := 'x.id,x.vendor_id,v.store_name,x.name,x.sku,x.brand,c.name as category,x.vendor_price,x.suggested_price,x.marketplace_price_paise/100.0 as marketplace_price,''INR'' as currency,x.available_quantity,x.approval_status as status,x.submitted_at,x.created_at';
      source_sql := 'public.vendor_products x join public.vendors v on v.id=x.vendor_id left join public.categories c on c.id=x.category_id';
      filter_field := 'x.vendor_id';
    when 'inventory' then
      fields := 'x.id,x.vendor_id,v.store_name,x.name,x.sku,c.name as category,x.available_quantity,x.low_stock_threshold,x.updated_at,x.created_at,
        case when x.available_quantity=0 then ''out_of_stock'' when x.available_quantity<=x.low_stock_threshold then ''low_stock'' else ''in_stock'' end as status';
      source_sql := 'public.vendor_products x join public.vendors v on v.id=x.vendor_id left join public.categories c on c.id=x.category_id';
      filter_field := 'x.vendor_id';
    when 'orders' then
      fields := 'x.id,x.vendor_id,v.store_name,x.order_number,x.source_order_reference,x.payment_status,x.status,x.currency,x.vendor_earnings,x.created_at';
      source_sql := 'public.vendor_orders x join public.vendors v on v.id=x.vendor_id';
      filter_field := 'x.vendor_id';
    when 'vendor-invoices' then
      fields := 'x.id,x.vendor_id,v.store_name,x.order_number,x.vendor_invoice_number,x.vendor_invoice_received_at,x.vendor_earnings,x.currency,x.created_at';
      source_sql := 'public.vendor_orders x join public.vendors v on v.id=x.vendor_id and x.vendor_invoice_number is not null';
      filter_field := 'x.vendor_id';
    when 'custom-requests' then
      fields := 'x.id,x.vendor_id,v.store_name,x.source_request_reference,c.name as category,x.quantity,x.expected_delivery_date,x.status,x.created_at';
      source_sql := 'public.vendor_custom_requests x join public.vendors v on v.id=x.vendor_id left join public.categories c on c.id=x.category_id';
      filter_field := 'x.vendor_id';
    when 'quotations' then
      fields := 'x.id,x.vendor_id,v.store_name,x.custom_request_id,x.proposed_customer_price,x.currency,
        x.estimated_delivery_days,x.valid_until,x.status,x.created_at';
      source_sql := 'public.vendor_quotes x join public.vendors v on v.id=x.vendor_id';
      filter_field := 'x.vendor_id';
    when 'shipping' then
      fields := 'x.id,x.vendor_order_id,o.vendor_id,v.store_name,o.order_number,o.source_order_reference,x.fulfilment_type,x.provider_code,
        x.awb_number,x.dispatch_at,x.expected_delivery_at,x.status,x.created_at';
      source_sql := 'public.vendor_shipments x join public.vendor_orders o on o.id=x.vendor_order_id join public.vendors v on v.id=o.vendor_id';
      filter_field := 'o.vendor_id';
    when 'returns' then
      fields := 'x.id,x.vendor_id,v.store_name,x.vendor_order_item_id,x.reason,x.recommendation,x.status,x.created_at';
      source_sql := 'public.vendor_return_cases x join public.vendors v on v.id=x.vendor_id';
      filter_field := 'x.vendor_id';
    when 'commissions' then
      fields := 'x.id,x.vendor_id,v.store_name,c.name as category,p.name as product,x.scope,x.calculation_type,
        x.percentage_rate,x.fixed_amount,x.effective_from,x.effective_to,x.version,x.is_active,x.created_at';
      source_sql := 'public.commission_rules x left join public.vendors v on v.id=x.vendor_id left join public.categories c on c.id=x.category_id left join public.vendor_products p on p.id=x.vendor_product_id';
      filter_field := 'x.vendor_id';
    when 'transactions' then
      fields := 'x.id,x.vendor_id,v.store_name,x.transaction_type,x.amount,x.currency,x.source_reference,x.occurred_at,x.created_at';
      source_sql := 'public.vendor_transactions x join public.vendors v on v.id=x.vendor_id';
      filter_field := 'x.vendor_id';
    when 'settlements' then
      fields := 'x.id,x.vendor_id,v.store_name,x.cycle_start,x.cycle_end,x.currency,x.gross_amount,x.deductions_amount,
        x.payable_amount,x.status,x.processed_at,x.created_at';
      source_sql := 'public.vendor_settlements x join public.vendors v on v.id=x.vendor_id';
      filter_field := 'x.vendor_id';
    when 'promotions' then
      fields := 'x.id,x.vendor_id,v.store_name,p.name as product,x.request_type,x.status,x.submitted_at,x.created_at';
      source_sql := 'public.vendor_promotion_requests x join public.vendors v on v.id=x.vendor_id left join public.vendor_products p on p.id=x.vendor_product_id';
      filter_field := 'x.vendor_id';
    when 'support' then
      fields := 'x.id,x.vendor_id,v.store_name,x.subject,x.category,x.priority,x.status,x.created_at,x.updated_at';
      source_sql := 'public.vendor_support_tickets x join public.vendors v on v.id=x.vendor_id';
      filter_field := 'x.vendor_id';
    else raise exception 'Unknown vendor resource' using errcode='22023';
  end case;
  execute format('with matches as (
    select s.* from (select %s from %s where ($1 is null or %s=$1)) s
    where ($2='''' or position(lower(btrim($2)) in lower(to_jsonb(s)::text))>0)
  ), page_rows as (
    select * from matches order by created_at desc,id offset ($3-1)*$4 limit $4
  )
  select jsonb_build_object(''count'',(select count(*) from matches),
    ''rows'',coalesce((select jsonb_agg(to_jsonb(page_rows) order by created_at desc,id) from page_rows),''[]''))',
    fields,source_sql,filter_field)
  into result using target,q,page_number,page_size;
  return result;
end
$$;

revoke all on function public.search_catalog(integer,integer,text,text,text,text,text,text,text,integer,boolean,boolean,text,text,uuid[]) from public;
grant execute on function public.search_catalog(integer,integer,text,text,text,text,text,text,text,integer,boolean,boolean,text,text,uuid[]) to anon,authenticated;

revoke all on function public.admin_vendor_operational_list(text,uuid,text,integer,integer) from public,anon;
grant execute on function public.admin_vendor_operational_list(text,uuid,text,integer,integer) to authenticated;

revoke all on function public.allocate_catalog_vendor_orders(uuid),public.catalog_vendor_order_parent_guard(),
  public.catalog_vendor_order_parent_sync() from public,anon,authenticated;
revoke all on function public.catalog_vendor_status_change(uuid,text,text),public.admin_catalog_vendor_logistics(uuid,text,jsonb),
  public.admin_catalog_order_allocations(uuid),public.admin_catalog_vendor_pickup(uuid),public.my_catalog_order_shipments(uuid) from public,anon,authenticated;
grant execute on function public.catalog_vendor_status_change(uuid,text,text),public.admin_catalog_vendor_logistics(uuid,text,jsonb),
  public.admin_catalog_order_allocations(uuid),public.admin_catalog_vendor_pickup(uuid),public.my_catalog_order_shipments(uuid) to authenticated;

commit;
