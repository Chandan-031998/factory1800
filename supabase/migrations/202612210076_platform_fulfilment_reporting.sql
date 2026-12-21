begin;

create function public.core_active_line_net(item public.order_items,cancelled integer) returns bigint
language sql immutable set search_path='' as $$
  select item.line_total_paise-(coalesce(cancelled,0)::bigint*item.unit_price_paise
    -coalesce(cancelled,0)::bigint*item.discount_paise/item.quantity)
$$;
revoke all on function public.core_active_line_net(public.order_items,integer) from public,anon,authenticated;

create or replace function public.admin_dashboard(
  p_from timestamptz default now()-interval '30 days',p_to timestamptz default now())
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
  if not coalesce(auth.jwt()->>'aal'='aal2',false)
     or not (public.is_administrator() or public.has_permission('reports.read')) then
    raise exception 'insufficient_privilege' using errcode='42501';
  end if;
  if p_from is null or p_to is null or p_from>=p_to then raise exception 'invalid_report_range'; end if;

  with booked as (
    select o.*,coalesce((o.checkout_intent#>>'{terms,total_paise}')::bigint,o.total_paise) original_total
    from public.orders o where o.created_at>=p_from and o.created_at<p_to
  ), receipts as (
    select p.* from public.payments p where p.status in ('paid','partially_refunded','refunded')
  ), collected as (
    select * from receipts where created_at>=p_from and created_at<p_to
  ), refunds_in_range as (
    select amount_paise from public.refunds where created_at>=p_from and created_at<p_to and status in ('paid','refunded')
  ), sales_lines as (
    select i.product_name,i.quantity-coalesce(c.quantity,0) quantity,public.core_active_line_net(i,c.quantity) line_total_paise,
      coalesce(i.product_snapshot->>'category_id',p.category_id::text) category_key
    from public.order_items i join booked o on o.id=i.order_id left join public.products p on p.id=i.product_id
    left join public.core_item_cancellations c on c.item_id=i.id
    where i.cancelled_at is null and o.status<>'cancelled'
  ), day_bounds as (
    select date_trunc('day',now() at time zone 'Asia/Kolkata') as today
  )
  select jsonb_build_object(
    'revenue',coalesce((select sum(amount_paise) from collected),0),
    'todaySales',coalesce((select sum(r.amount_paise) from receipts r cross join day_bounds b
      where r.created_at >= (b.today at time zone 'Asia/Kolkata')
        and r.created_at < ((b.today+interval '1 day') at time zone 'Asia/Kolkata')),0),
    'refunds',coalesce((select sum(amount_paise) from refunds_in_range),0),
    'netSales',coalesce((select sum(amount_paise) from collected),0)-coalesce((select sum(amount_paise) from refunds_in_range),0),
    'bookedOrderValue',coalesce((select sum(original_total) from booked),0),
    'pendingPaymentValue',coalesce((select sum(total_paise) from booked where status<>'cancelled' and payment_status in ('pending','authorised','failed')),0),
    'codCollections',coalesce((select sum(amount_paise) from collected where provider='cod'),0),
    'cancelledOrderValue',coalesce((select sum(original_total) from booked where status='cancelled'),0),
    'partiallyCancelledOrderValue',coalesce((select sum(original_total-total_paise) from booked o
      where status<>'cancelled' and exists(select 1 from public.core_fulfilments f where f.order_id=o.id)),0),
    'orders',coalesce((select jsonb_object_agg(status,total) from (select status::text,count(*) total from booked group by status) s),'{}'::jsonb),
    'totalOrders',(select count(*) from booked),
    'customers',(select count(*) from public.profiles),
    'totalProducts',(select count(*) from public.products),
    'publishedProducts',(select count(*) from public.products where status='published'),
    'draftProducts',(select count(*) from public.products where status='draft'),
    'lowStock',(select count(*) from public.inventory where quantity_on_hand-quantity_reserved between 1 and reorder_level),
    'outOfStock',(select count(*) from public.inventory where quantity_on_hand-quantity_reserved<=0),
    'pendingReturns',(select count(*) from public.return_requests where status='requested'),
    'returns',(select count(*) from public.return_requests where created_at>=p_from and created_at<p_to),
    'dailySales',coalesce((select jsonb_agg(to_jsonb(d) order by d.date) from (
      select (created_at at time zone 'Asia/Kolkata')::date as date,sum(amount_paise) value from collected group by 1) d),'[]'::jsonb),
    'monthlyRevenue',coalesce((select jsonb_agg(to_jsonb(m) order by m.month) from (
      select date_trunc('month',created_at at time zone 'Asia/Kolkata')::date as month,sum(amount_paise) value from collected group by 1) m),'[]'::jsonb),
    'categorySales',coalesce((select jsonb_agg(to_jsonb(c) order by c.value desc,c.name) from (
      select coalesce(cat.name,'Uncategorised') name,sum(i.line_total_paise) value from sales_lines i
      left join public.categories cat on cat.id::text=i.category_key group by 1 order by value desc,name limit 8) c),'[]'::jsonb),
    'bestsellers',coalesce((select jsonb_agg(to_jsonb(x) order by x.quantity desc,x.name) from (
      select product_name name,sum(quantity) quantity,sum(line_total_paise) revenue from sales_lines
      group by product_name order by quantity desc,name limit 8) x),'[]'::jsonb),
    'recentOrders',case when public.is_administrator() or public.has_permission('orders.manage') then
      coalesce((select jsonb_agg(to_jsonb(x) order by created_at desc) from (
        select id,order_number,status,total_paise,created_at from public.orders order by created_at desc limit 8) x),'[]'::jsonb) else '[]'::jsonb end,
    'recentCustomers',case when public.is_administrator() or public.has_permission('support.manage') then
      coalesce((select jsonb_agg(to_jsonb(x) order by created_at desc) from (
        select id,coalesce(full_name,'Customer') full_name,created_at from public.profiles order by created_at desc limit 6) x),'[]'::jsonb) else '[]'::jsonb end,
    'inventoryAlerts',coalesce((select jsonb_agg(to_jsonb(x)) from (
      select v.id,v.sku,p.name,greatest(i.quantity_on_hand-i.quantity_reserved,0) available,i.reorder_level
      from public.inventory i join public.product_variants v on v.id=i.variant_id join public.products p on p.id=v.product_id
      where i.quantity_on_hand-i.quantity_reserved<=i.reorder_level order by available,v.sku limit 10) x),'[]'::jsonb)
  ) into result;
  return result;
end
$$;
create or replace function public.reserve_storefront_invoice(target uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  sale public.orders;
  pilot boolean;
  reservation jsonb;
begin
  select * into strict sale from public.orders where id=target for update;
  select exists(select 1 from public.core_fulfilments where order_id=target) into pilot;
  if sale.status not in ('confirmed','processing','packed','shipped','out_for_delivery','delivered','return_requested','returned') then
    raise exception 'Invoice is unavailable for this order state' using errcode='22023';
  end if;
  if exists(select 1 from public.vendor_orders where source_order_reference in (sale.order_number,sale.id::text)) then
    raise exception 'Use the actual seller invoice for this marketplace order.' using errcode='22023';
  end if;
  if pilot and sale.inventory_committed_at is null then
    raise exception 'Invoice becomes available after all active units ship' using errcode='22023';
  end if;
  reservation:=public.reserve_business_invoice('storefront',target,public.business_document_company(),true);
  if pilot then
    reservation:=reservation||jsonb_build_object('fulfilment_invoice',jsonb_build_object('order',to_jsonb(sale),
      'items',(select jsonb_agg(jsonb_build_object('product_name',i.product_name,'quantity',i.quantity-coalesce(c.quantity,0),
        'unit_price_paise',i.unit_price_paise,'line_total_paise',public.core_active_line_net(i,c.quantity)) order by i.id)
        from public.order_items i left join public.core_item_cancellations c on c.item_id=i.id
        where i.order_id=target and i.cancelled_at is null)));
  end if;
  return reservation;
end;
$$;
commit;
