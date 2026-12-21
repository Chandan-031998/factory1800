begin;

create function public.core_can_manage_orders(require_mfa boolean default true)
returns boolean language sql stable security definer set search_path='' as $$
  select auth.uid() is not null
     and (public.is_administrator() or public.has_permission('orders.manage'))
     and (not require_mfa or coalesce(auth.jwt()->>'aal','')='aal2')
$$;
revoke all on function public.core_can_manage_orders(boolean) from public,anon,authenticated;
grant execute on function public.core_can_manage_orders(boolean) to authenticated;

-- The caller holds the parent order lock. A missing reservation stops the transition.
create function public.core_move_order_inventory(p_order_id uuid,p_commit boolean)
returns void language plpgsql security definer set search_path='' as $$
declare item record; movement text := case when p_commit then 'sale' else 'release' end;
begin
  for item in
    select variant_id,sum(quantity)::integer quantity from public.order_items
    where order_id=p_order_id and variant_id is not null and cancelled_at is null
    group by variant_id order by variant_id
  loop
    if coalesce((select sum(t.quantity_delta) from public.inventory_transactions t
      where t.variant_id=item.variant_id and (
        (t.reference_type='order' and t.reference_id=p_order_id and t.transaction_type='reservation') or
        (t.reference_type='order_item' and t.transaction_type='release' and exists(
          select 1 from public.order_items oi where oi.id=t.reference_id and oi.order_id=p_order_id))
      )),0)<>item.quantity then
      raise exception 'order_inventory_reconciliation_required';
    end if;
    update public.inventory
    set quantity_on_hand=quantity_on_hand-case when p_commit then item.quantity else 0 end,
        quantity_reserved=quantity_reserved-item.quantity
    where variant_id=item.variant_id and quantity_reserved>=item.quantity and quantity_on_hand>=quantity_reserved;
    if not found then raise exception 'order_inventory_reconciliation_required'; end if;
    insert into public.inventory_transactions(variant_id,transaction_type,quantity_delta,reference_type,
      reference_id,idempotency_key,note,created_by)
    values(item.variant_id,movement,-item.quantity,'order',p_order_id,
      'core:'||movement||':'||p_order_id||':'||item.variant_id,
      case when p_commit then 'Stock committed at recorded dispatch' else 'Order reservation released' end,auth.uid());
  end loop;
end
$$;
revoke all on function public.core_move_order_inventory(uuid,boolean) from public,anon,authenticated;

create function public.core_order_dispatch_payment(target public.orders)
returns boolean language sql stable set search_path='' as $$
  select case
    when target.payment_method='cod' and target.payment_status='pending'
      then target.status='packed'
    when target.payment_status='paid' then
      coalesce((select sum(p.amount_paise) from public.payments p where p.order_id=target.id
        and p.currency=target.currency and p.status='paid' and nullif(btrim(p.provider_payment_id),'') is not null),-1)>=target.total_paise
    else false
  end
$$;
revoke all on function public.core_order_dispatch_payment(public.orders) from public,anon,authenticated;

create or replace function public.update_order_status(p_order_id uuid,p_status public.order_status,p_note text default null)
returns public.orders language plpgsql security definer set search_path='' as $$
declare o public.orders%rowtype; allowed boolean;
begin
  if not public.core_can_manage_orders() then raise exception 'insufficient_privilege' using errcode='42501'; end if;
  select * into o from public.orders where id=p_order_id for update;
  if not found then raise exception 'order_not_found'; end if;
  if p_status=o.status then return o; end if;
  allowed:=case o.status when 'pending' then p_status in('confirmed','cancelled')
    when 'confirmed' then p_status in('processing','cancelled') when 'processing' then p_status in('packed','cancelled')
    when 'packed' then p_status in('shipped','cancelled') when 'shipped' then p_status in('out_for_delivery','delivered')
    when 'out_for_delivery' then p_status='delivered' when 'delivered' then p_status='return_requested'
    when 'return_requested' then p_status in('returned','delivered') when 'returned' then p_status='refunded' else false end;
  if not coalesce(allowed,false) or length(p_note)>2000 then raise exception 'invalid_order_transition'; end if;

  if p_status='cancelled' then
    if o.inventory_committed_at is not null or o.payment_status in ('authorised','paid','partially_refunded')
      or exists(select 1 from public.shipments where order_id=o.id and shipped_at is not null) then
      raise exception 'order_not_cancellable';
    end if;
    if o.inventory_released_at is null then
      -- Legacy pending orders can predate stock holds. Confirmed catalogue orders hold their stock.
      if o.status<>'pending' or exists(select 1 from public.inventory_transactions
        where reference_type='order' and reference_id=o.id and transaction_type='reservation') then
        perform public.core_move_order_inventory(o.id,false);
      end if;
      o.inventory_released_at:=now();
    end if;
  elsif p_status='shipped' then
    if o.inventory_released_at is not null or not public.core_order_dispatch_payment(o) then
      raise exception 'order_payment_or_reservation_not_eligible_for_dispatch';
    end if;
    -- Existing vendor triggers still verify child transitions. Require carrier evidence per active vendor child.
    if exists(select 1 from public.vendor_orders w where w.catalog_order_id=o.id and w.status<>'cancelled'
      and not exists(select 1 from public.vendor_shipments s where s.vendor_order_id=w.id
        and s.fulfilment_type='factory1800' and s.inspection_result='passed' and s.picked_up_at is not null
        and nullif(btrim(s.awb_number),'') is not null and s.status in ('dispatched','in_transit','delivered','returned'))) then
      raise exception 'vendor_dispatch_evidence_required';
    end if;
    if (not exists(select 1 from public.vendor_orders w where w.catalog_order_id=o.id and w.status<>'cancelled')
        or exists(select 1 from public.order_items oi where oi.order_id=o.id and oi.cancelled_at is null
          and not exists(select 1 from public.vendor_order_items vi where vi.catalog_order_item_id=oi.id and vi.status<>'cancelled')))
      and not exists(select 1 from public.shipments s where s.order_id=o.id and s.status='shipped'
        and s.shipped_at is not null and nullif(btrim(s.provider),'') is not null
        and nullif(btrim(s.tracking_number),'') is not null) then
      raise exception 'core_dispatch_evidence_required';
    end if;
    if o.inventory_committed_at is null then
      perform public.core_move_order_inventory(o.id,true);
      o.inventory_committed_at:=now();
    end if;
  elsif p_status='delivered' and o.status in ('shipped','out_for_delivery') then
    if o.inventory_committed_at is null then raise exception 'order_dispatch_not_verified'; end if;
    if exists(select 1 from public.shipments where order_id=o.id and status not in ('shipped','delivered')) then
      raise exception 'shipment_not_dispatched';
    end if;
    update public.shipments set status='delivered',delivered_at=coalesce(delivered_at,now())
      where order_id=o.id and status='shipped';
  elsif p_status='return_requested' then
    if not exists(select 1 from public.return_requests where order_id=o.id and status in ('requested','approved','received')) then
      raise exception 'authorised_return_required';
    end if;
  elsif p_status='returned' then
    if not exists(select 1 from public.return_requests where order_id=o.id and status='completed') then
      raise exception 'completed_return_required';
    end if;
  elsif p_status='delivered' and o.status='return_requested' then
    if not exists(select 1 from public.return_requests where order_id=o.id and status in ('rejected','cancelled'))
       or exists(select 1 from public.return_requests where order_id=o.id and status in ('requested','approved','received')) then
      raise exception 'resolved_return_required';
    end if;
  elsif p_status='refunded' then
    if not public.is_administrator() or o.payment_status<>'refunded'
      or not exists(select 1 from public.refunds r where r.order_id=o.id and r.status in ('paid','refunded'))
      or coalesce((select sum(r.amount_paise) from public.refunds r where r.order_id=o.id and r.status in ('paid','refunded')),0)<o.total_paise then
      raise exception 'completed_refund_required' using errcode='42501';
    end if;
  end if;

  update public.orders set status=p_status,inventory_released_at=o.inventory_released_at,
    inventory_committed_at=o.inventory_committed_at,
    fulfilment_status=case when p_status='shipped' then 'shipped'::public.fulfilment_status
      when p_status='delivered' then 'delivered'::public.fulfilment_status
      when p_status='returned' then 'returned'::public.fulfilment_status else fulfilment_status end
    where id=o.id returning * into o;
  update public.order_status_history set note=p_note where id=(select id from public.order_status_history
    where order_id=o.id and to_status=p_status order by created_at desc,id desc limit 1);
  insert into public.notifications(user_id,type,title,body,data) values(o.user_id,'order.status',
    'Order '||replace(p_status::text,'_',' '),'Your order status is now '||replace(p_status::text,'_',' ')||'.',
    jsonb_build_object('order_id',o.id,'status',p_status));
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data) values(auth.uid(),'order.status',
    'orders',o.id::text,jsonb_build_object('status',p_status,'note',p_note));
  return o;
end
$$;

create or replace function public.cancel_my_order(p_order_id uuid)
returns void language plpgsql security definer set search_path='' as $$
declare o public.orders%rowtype;
begin
  select * into o from public.orders where id=p_order_id and user_id=auth.uid() for update;
  if not found then raise exception 'order_not_cancellable'; end if;
  if o.status='cancelled' then return; end if;
  if o.status not in ('confirmed','processing') or o.inventory_committed_at is not null
     or o.payment_status in ('authorised','paid','partially_refunded')
     or exists(select 1 from public.shipments where order_id=o.id and shipped_at is not null) then
    raise exception 'order_not_cancellable';
  end if;
  if o.inventory_released_at is null then perform public.core_move_order_inventory(o.id,false); end if;
  update public.orders set status='cancelled',inventory_released_at=coalesce(o.inventory_released_at,now()) where id=o.id;
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'order.customer_cancel','orders',o.id::text,jsonb_build_object('status','cancelled'));
  insert into public.notifications(user_id,type,title,body,data) values(o.user_id,'order.cancelled',
    'Order cancelled','Your order was cancelled and reserved stock was released.',jsonb_build_object('order_id',o.id));
end
$$;

create or replace function public.expire_abandoned_orders()
returns integer language plpgsql security definer set search_path='' as $$
declare target uuid; expired integer:=0;
begin
  if not public.is_administrator() or not public.core_can_manage_orders() then
    raise exception 'insufficient_privilege' using errcode='42501';
  end if;
  for target in select id from public.orders where status='confirmed' and payment_method<>'cod'
    and payment_status in ('pending','failed') and expires_at<now() order by id for update
  loop
    perform public.update_order_status(target,'cancelled','Unpaid order expired');
    expired:=expired+1;
  end loop;
  return expired;
end
$$;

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
  on conflict(order_id) do update set provider=excluded.provider,tracking_number=excluded.tracking_number,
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

-- Preserve browser read RLS and existing admin/AAL2 finance RPC guards.
revoke all on function public.update_order_status(uuid,public.order_status,text),
  public.cancel_my_order(uuid),public.upsert_shipment(uuid,text,text,text,date,public.fulfilment_status),
  public.expire_abandoned_orders() from public,anon,authenticated;
grant execute on function public.update_order_status(uuid,public.order_status,text),
  public.cancel_my_order(uuid),public.upsert_shipment(uuid,text,text,text,date,public.fulfilment_status),
  public.expire_abandoned_orders() to authenticated;

commit;
