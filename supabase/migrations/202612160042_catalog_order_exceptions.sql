begin;

alter table public.order_items add column cancelled_at timestamptz, add column cancellation_reason text;

create function public.admin_cancel_catalog_order_line(target uuid, reason text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  parent public.orders%rowtype;
  line public.order_items%rowtype;
  work public.vendor_orders%rowtype;
  assigned uuid;
  active uuid;
  confirmed timestamptz;
  gross integer;
  discount integer;
  tax integer;
  remaining_vendor_payable numeric;
begin
  perform public.require_vendor_admin();
  if length(coalesce(btrim(reason),'')) not between 3 and 2000 then raise exception 'Enter a cancellation reason'; end if;
  select * into strict line from public.order_items where id=target;
  select * into strict parent from public.orders where id=line.order_id for update;
  select * into strict line from public.order_items where id=target;
  if line.cancelled_at is not null then return; end if;
  if parent.status not in ('confirmed','processing','packed') or parent.payment_method<>'cod' or parent.payment_status<>'pending'
    or parent.inventory_released_at is not null or parent.inventory_committed_at is not null
    or exists (select from public.vendor_orders where catalog_order_id=parent.id and status in ('shipped','delivered','returned')) then
    raise exception 'This order requires the returns or refund workflow';
  end if;
  if not exists (select from public.vendor_orders where catalog_order_id=parent.id) then
    raise exception 'Partial cancellation is available for allocated marketplace orders';
  end if;
  if (select count(*) from public.order_items where order_id=parent.id and cancelled_at is null)<2 then
    raise exception 'Cancel the whole order to cancel its last item';
  end if;

  select w.* into work from public.vendor_order_items vi join public.vendor_orders w on w.id=vi.vendor_order_id
    where vi.catalog_order_item_id=target for update of w;
  if work.id is not null then
    perform public.require_vendor_admin(work.vendor_id);
    select catalog_assignment_id into assigned from public.vendor_order_items where catalog_order_item_id=target;
  end if;
  if line.variant_id is not null then
    perform from public.inventory where variant_id=line.variant_id for update;
    select id,confirmed_at into active,confirmed from public.catalog_vendor_assignments where product_id=line.product_id and ended_at is null;
    update public.inventory set quantity_reserved=quantity_reserved-line.quantity,
      quantity_on_hand=quantity_on_hand-case when assigned is distinct from active or (active is not null and confirmed is null) then line.quantity else 0 end,
      updated_at=now() where variant_id=line.variant_id and quantity_reserved>=line.quantity;
    if not found then raise exception 'Order inventory reservation is missing'; end if;
    insert into public.inventory_transactions(variant_id,transaction_type,quantity_delta,reference_type,reference_id,idempotency_key,note,created_by)
      values(line.variant_id,'release',-line.quantity,'order_item',line.id,'catalog-line-cancel:'||line.id,btrim(reason),auth.uid());
  end if;

  update public.order_items set cancelled_at=now(),cancellation_reason=btrim(reason) where id=target;
  if work.id is not null then
    update public.vendor_order_items set status='cancelled' where catalog_order_item_id=target;
    select sum(vendor_earnings) into remaining_vendor_payable from public.vendor_order_items
      where vendor_order_id=work.id and status<>'cancelled';
    update public.vendor_orders set vendor_earnings=coalesce(remaining_vendor_payable,0),updated_at=now(),
      status=case when remaining_vendor_payable is null then 'cancelled' else status end where id=work.id;
    insert into public.vendor_order_status_history(vendor_order_id,from_status,to_status,note,changed_by)
      values(work.id,work.status,case when remaining_vendor_payable is null then 'cancelled' else work.status end,
        'Cancelled '||line.quantity||' × '||line.product_name||' · '||btrim(reason),auth.uid());
    insert into public.vendor_notifications(vendor_id,title,body,destination)
      values(work.vendor_id,'Order item cancelled',parent.order_number||' · '||line.product_name,'/orders/'||work.id);
  end if;

  gross := parent.subtotal_paise-line.quantity*line.unit_price_paise;
  -- Current checkouts snapshot exact line discounts. Older positive-discount orders without
  -- line discounts require an explicit financial correction, so they stay in the legacy flow.
  if parent.discount_paise<>(select coalesce(sum(i.discount_paise),0) from public.order_items i
    where i.order_id=parent.id and (i.cancelled_at is null or i.id=target)) then
    raise exception 'Legacy discounted orders require an explicit financial correction';
  end if;
  discount := parent.discount_paise-line.discount_paise;
  tax := coalesce(floor(parent.tax_paise::numeric*(gross-discount)/nullif(parent.subtotal_paise-parent.discount_paise,0)),0)::integer;
  update public.orders set subtotal_paise=gross,discount_paise=discount,tax_paise=tax,
    total_paise=gross-discount+tax+shipping_paise where id=parent.id;
  insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
    values(auth.uid(),'catalog.order_line_cancelled','order_items',line.id::text,
      jsonb_build_object('quantity',line.quantity,'order_total_paise',parent.total_paise),
      jsonb_build_object('order_id',parent.id,'reason',btrim(reason),'order_total_paise',gross-discount+tax+parent.shipping_paise));
  insert into public.notifications(user_id,type,title,body,data)
    values(parent.user_id,'order.line_cancelled','An item was cancelled',parent.order_number||' · '||line.product_name,
      jsonb_build_object('order_id',parent.id,'order_item_id',line.id));
end
$$;

create or replace function public.update_order_status(p_order_id uuid,p_status public.order_status,p_note text default null)
returns public.orders language plpgsql security definer set search_path='' as $$
declare o public.orders%rowtype;allowed boolean:=false;item record;
begin
 if not public.is_administrator() and not public.has_permission('orders.manage') then raise exception 'insufficient_privilege' using errcode='42501';end if;
 select * into o from public.orders where id=p_order_id for update;if not found then raise exception 'order_not_found';end if;
 allowed:=case o.status when 'pending' then p_status in('confirmed','cancelled') when 'confirmed' then p_status in('processing','cancelled') when 'processing' then p_status in('packed','cancelled') when 'packed' then p_status in('shipped','cancelled') when 'shipped' then p_status in('out_for_delivery','delivered') when 'out_for_delivery' then p_status='delivered' when 'delivered' then p_status='return_requested' when 'return_requested' then p_status in('returned','delivered') when 'returned' then p_status='refunded' else false end;
 if not allowed then raise exception 'invalid_order_transition';end if;
 if p_status='cancelled' and o.inventory_committed_at is null and o.inventory_released_at is null then
  for item in select variant_id,quantity from public.order_items where order_id=o.id and variant_id is not null and cancelled_at is null loop update public.inventory set quantity_reserved=greatest(quantity_reserved-item.quantity,0),updated_at=now() where variant_id=item.variant_id;insert into public.inventory_transactions(variant_id,transaction_type,quantity_delta,reference_type,reference_id,note,created_by) values(item.variant_id,'release',-item.quantity,'order',o.id,'Order cancelled by staff',(select auth.uid()));end loop;o.inventory_released_at:=now();
 end if;
 if p_status='shipped' and o.inventory_committed_at is null then
  for item in select variant_id,quantity from public.order_items where order_id=o.id and variant_id is not null and cancelled_at is null loop update public.inventory set quantity_on_hand=quantity_on_hand-item.quantity,quantity_reserved=greatest(quantity_reserved-item.quantity,0),updated_at=now() where variant_id=item.variant_id;insert into public.inventory_transactions(variant_id,transaction_type,quantity_delta,reference_type,reference_id,note,created_by) values(item.variant_id,'sale',-item.quantity,'order',o.id,'Stock committed on shipment',(select auth.uid()));end loop;o.inventory_committed_at:=now();
 end if;
 update public.orders set status=p_status,inventory_released_at=o.inventory_released_at,inventory_committed_at=o.inventory_committed_at,fulfilment_status=case when p_status='shipped' then 'shipped'::public.fulfilment_status when p_status='delivered' then 'delivered'::public.fulfilment_status when p_status='returned' then 'returned'::public.fulfilment_status else fulfilment_status end,updated_at=now() where id=o.id returning * into o;
 update public.order_status_history set note=p_note where id=(select id from public.order_status_history where order_id=o.id order by created_at desc limit 1);
 insert into public.notifications(user_id,type,title,body,data) values(o.user_id,'order.status','Order '||replace(p_status::text,'_',' '),'Your order status is now '||replace(p_status::text,'_',' ')||'.',jsonb_build_object('order_id',o.id,'status',p_status));
 insert into public.audit_logs(actor_id,action,table_name,record_id,new_data) values((select auth.uid()),'order.status','orders',o.id::text,jsonb_build_object('status',p_status,'note',p_note));return o;
end;$$;

create or replace function public.cancel_my_order(p_order_id uuid) returns void language plpgsql security definer set search_path='' as $$
declare uid uuid:=(select auth.uid());o public.orders%rowtype;item record;
begin select * into o from public.orders where id=p_order_id and user_id=uid for update;if not found or o.status not in('confirmed','processing') then raise exception 'order_not_cancellable';end if;
 for item in select variant_id,quantity from public.order_items where order_id=o.id and variant_id is not null and cancelled_at is null loop update public.inventory set quantity_reserved=quantity_reserved-item.quantity where variant_id=item.variant_id;insert into public.inventory_transactions(variant_id,transaction_type,quantity_delta,reference_type,reference_id,note,created_by) values(item.variant_id,'release',-item.quantity,'order',o.id,'Customer cancellation',uid);end loop;
 update public.orders set status='cancelled',inventory_released_at=now(),updated_at=now() where id=o.id;insert into public.notifications(user_id,type,title,body,data) values(uid,'order.cancelled','Order cancelled','Your order was cancelled and reserved stock was released.',jsonb_build_object('order_id',o.id));end;$$;

create or replace function public.expire_abandoned_orders() returns integer language plpgsql security definer set search_path='' as $$
declare count_expired integer:=0;o record;item record;begin if not public.is_administrator() then raise exception 'insufficient_privilege';end if;for o in select * from public.orders where status='confirmed' and payment_method<>'cod' and expires_at<now() for update loop for item in select variant_id,quantity from public.order_items where order_id=o.id and variant_id is not null and cancelled_at is null loop update public.inventory set quantity_reserved=greatest(quantity_reserved-item.quantity,0) where variant_id=item.variant_id;end loop;update public.orders set status='cancelled',inventory_released_at=now() where id=o.id;count_expired:=count_expired+1;end loop;return count_expired;end;$$;

create or replace function public.catalog_vendor_order_parent_sync()
returns trigger language plpgsql security definer set search_path = '' as $$
declare item record;
begin
  if new.payment_status is distinct from old.payment_status then
    update public.vendor_orders set payment_status=case when new.payment_status='partially_refunded' then 'paid' else new.payment_status::text end,
      updated_at=now() where catalog_order_id=new.id and status<>'cancelled';
  end if;
  if new.status='cancelled' and old.status<>new.status then
    insert into public.vendor_order_status_history(vendor_order_id,from_status,to_status,note,changed_by)
      select id,status,'cancelled','Parent order cancelled',auth.uid() from public.vendor_orders where catalog_order_id=new.id and status<>'cancelled';
    insert into public.vendor_notifications(vendor_id,title,body,destination)
      select vendor_id,'Customer order cancelled',new.order_number,'/orders/'||id
      from public.vendor_orders where catalog_order_id=new.id and status<>'cancelled';
    update public.vendor_order_items i set status='cancelled' from public.vendor_orders w
      where i.vendor_order_id=w.id and w.catalog_order_id=new.id and i.status<>'cancelled';
    update public.vendor_orders set status='cancelled',updated_at=now() where catalog_order_id=new.id and status<>'cancelled';
    -- A release from a previous assignment cannot become saleable stock for the current seller.
    if new.inventory_released_at is not null and old.inventory_released_at is null then
      for item in
        select i.variant_id,i.quantity from public.order_items i
        left join public.vendor_order_items vi on vi.catalog_order_item_id=i.id
        left join public.catalog_vendor_assignments a on a.product_id=i.product_id and a.ended_at is null
        where i.order_id=new.id and i.variant_id is not null and i.cancelled_at is null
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

create function public.admin_reassign_catalog_order_line(target uuid, reason text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  line public.order_items%rowtype;
  parent public.orders%rowtype;
  original public.vendor_order_items%rowtype;
  previous public.vendor_orders%rowtype;
  destination public.vendor_orders%rowtype;
  a public.catalog_vendor_assignments%rowtype;
  total numeric;
begin
  perform public.require_vendor_admin();
  if length(coalesce(btrim(reason),'')) not between 3 and 2000 then raise exception 'A reassignment reason is required'; end if;
  select * into strict line from public.order_items where id=target;
  select * into strict parent from public.orders where id=line.order_id for update;
  select * into strict line from public.order_items where id=target;
  select * into strict original from public.vendor_order_items where catalog_order_item_id=target for update;
  select * into strict previous from public.vendor_orders where id=original.vendor_order_id for update;
  perform public.require_vendor_admin(previous.vendor_id);
  if parent.status not in ('confirmed','processing','packed') or parent.inventory_committed_at is not null or
    parent.inventory_released_at is not null or line.cancelled_at is not null or previous.status not in ('new','accepted','processing') then
    raise exception 'Reassignment is available only for items before pickup';
  end if;
  perform from public.inventory where variant_id=line.variant_id for update;
  select * into strict a from public.catalog_vendor_assignments where product_id=line.product_id and ended_at is null;
  perform public.require_vendor_admin(a.vendor_id);
  if a.vendor_id=previous.vendor_id or a.confirmed_at is null or not exists (
    select from public.products p where p.id=line.product_id and public.catalog_vendor_eligible(a.vendor_id,p.category_id)
  ) then raise exception 'Set and confirm a different eligible catalogue vendor first'; end if;
  update public.inventory set quantity_on_hand=quantity_on_hand-line.quantity,updated_at=now()
    where variant_id=line.variant_id and quantity_on_hand-quantity_reserved>=line.quantity;
  if not found then raise exception 'Replacement vendor stock is insufficient'; end if;
  insert into public.inventory_transactions(variant_id,transaction_type,quantity_delta,reference_type,reference_id,note,created_by)
    values(line.variant_id,'adjustment',-line.quantity,'order_item',line.id,'Reallocated an existing reservation to the current seller',auth.uid());

  select * into destination from public.vendor_orders where catalog_order_id=parent.id and vendor_id=a.vendor_id for update;
  if destination.id is null then
    insert into public.vendor_orders(vendor_id,catalog_order_id,source_order_reference,order_number,payment_status,vendor_earnings)
      values(a.vendor_id,parent.id,parent.order_number,parent.order_number,
        case when parent.payment_status='partially_refunded' then 'paid' else parent.payment_status::text end,0)
      returning * into destination;
  elsif destination.status<>'new' then
    raise exception 'The replacement vendor has already started processing this order';
  end if;
  update public.vendor_order_items set vendor_order_id=destination.id,catalog_assignment_id=a.id,supply_price_paise=a.supply_price_paise,
    unit_price=a.supply_price_paise/100.0,vendor_earnings=a.supply_price_paise::bigint*line.quantity/100.0,status='new' where id=original.id;
  select sum(vendor_earnings) into total from public.vendor_order_items where vendor_order_id=previous.id and status<>'cancelled';
  update public.vendor_orders set vendor_earnings=coalesce(total,0),updated_at=now(),
    status=case when total is null then 'cancelled' else status end where id=previous.id;
  update public.vendor_orders set vendor_earnings=coalesce(vendor_earnings,0)+a.supply_price_paise::bigint*line.quantity/100.0,
    updated_at=now() where id=destination.id;
  insert into public.vendor_order_status_history(vendor_order_id,from_status,to_status,note,changed_by) values
    (previous.id,previous.status,case when total is null then 'cancelled' else previous.status end,'Item reassigned by Factory1800',auth.uid()),
    (destination.id,'new','new','An item was reassigned to this fulfilment by Factory1800',auth.uid());
  insert into public.vendor_notifications(vendor_id,title,body,destination) values
    (previous.vendor_id,'Order item reassigned',parent.order_number,'/orders/'||previous.id),
    (destination.vendor_id,'Additional order item',parent.order_number,'/orders/'||destination.id);
  insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
    values(auth.uid(),'catalog.order_line_reassigned','vendor_order_items',original.id::text,
      jsonb_build_object('supplier',previous.vendor_id,'assignment_id',original.catalog_assignment_id,'supply_price_paise',original.supply_price_paise),
      jsonb_build_object('supplier',a.vendor_id,'assignment_id',a.id,'supply_price_paise',a.supply_price_paise,'reason',btrim(reason)));
  return destination.id;
end
$$;

create function public.catalog_vendor_order_message(target uuid,event text,note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare w public.vendor_orders%rowtype;
begin
  select * into strict w from public.vendor_orders where id=target and catalog_order_id is not null for update;
  if event='reminder' then
    perform public.require_vendor_admin(w.vendor_id);
    if w.status not in ('new','accepted','processing') then raise exception 'This fulfilment does not need an acceptance or preparation reminder'; end if;
  elsif event in ('stock_unavailable','preparation_delay') then
    if not coalesce(public.is_vendor_member(w.vendor_id),false) or not exists(
      select from public.vendors where id=w.vendor_id and status='approved'
    ) then raise exception 'Fulfilment unavailable' using errcode='42501'; end if;
    if w.status not in ('new','accepted','processing') or length(coalesce(btrim(note),'')) not between 3 and 2000 then
      raise exception 'Report the issue before pickup and include details';
    end if;
  else raise exception 'Unknown fulfilment message'; end if;
  if length(note)>2000 then raise exception 'Message exceeds 2000 characters'; end if;
  if exists (select from public.audit_logs where table_name='vendor_orders' and record_id=target::text
    and action='catalog.'||event and created_at>=now()-interval '1 day') then return; end if;
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'catalog.'||event,'vendor_orders',target::text,jsonb_build_object('note',nullif(btrim(note),'')));
  insert into public.vendor_order_status_history(vendor_order_id,from_status,to_status,note,changed_by)
    values(target,w.status,w.status,initcap(replace(event,'_',' '))||coalesce(' · '||nullif(btrim(note),''),''),auth.uid());
  if event='reminder' then
    insert into public.vendor_notifications(vendor_id,title,body,destination)
      values(w.vendor_id,'Fulfilment reminder',w.order_number,'/orders/'||w.id);
  else
    insert into public.notifications(user_id,type,title,body,data)
      select ur.user_id,'catalog.'||event,initcap(replace(event,'_',' ')),w.order_number,
        jsonb_build_object('url','/admin/vendors/orders/'||w.id)
      from public.user_roles ur join public.roles r on r.id=ur.role_id where r.code='admin';
  end if;
end
$$;

revoke all on function public.admin_reassign_catalog_order_line(uuid,text),public.catalog_vendor_order_message(uuid,text,text) from public,anon,authenticated;
grant execute on function public.admin_reassign_catalog_order_line(uuid,text),public.catalog_vendor_order_message(uuid,text,text) to authenticated;

-- Staff reads remain available via the existing RLS, but money and order writes use RPCs.
revoke insert,update,delete on public.orders,public.order_items,public.order_status_history,
  public.payments,public.payment_events,public.shipments,public.refunds,public.return_requests from public,authenticated,anon;

revoke all on function public.admin_cancel_catalog_order_line(uuid,text) from public,anon,authenticated;
grant execute on function public.admin_cancel_catalog_order_line(uuid,text) to authenticated;

commit;
