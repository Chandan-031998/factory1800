begin;

create or replace function public.core_move_order_inventory(p_order_id uuid,p_commit boolean)
returns void language plpgsql security definer set search_path='' as $$
declare item record; movement text := case when p_commit then 'sale' else 'release' end;
begin
  for item in
    select oi.variant_id,sum(oi.quantity-coalesce(c.quantity,0))::integer quantity from public.order_items oi
    left join public.core_item_cancellations c on c.item_id=oi.id
    where oi.order_id=p_order_id and oi.variant_id is not null and oi.cancelled_at is null
    group by oi.variant_id order by oi.variant_id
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
    if exists(select 1 from public.shipments where order_id=o.id and manual_status is distinct from 'cancelled' and status not in ('shipped','delivered')) then
      raise exception 'shipment_not_dispatched';
    end if;
    update public.shipments set status='delivered',delivered_at=coalesce(delivered_at,now())
      where order_id=o.id and manual_status is distinct from 'cancelled' and status='shipped';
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
  if (o.status not in ('confirmed','processing') and not (o.status='packed' and
    exists(select 1 from public.core_fulfilments where order_id=o.id))) or o.inventory_committed_at is not null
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

alter function public.admin_record_catalog_cod_collection(uuid,text) rename to core_record_cod_ledger;
revoke all on function public.core_record_cod_ledger(uuid,text) from public,anon,authenticated;

create function public.admin_record_catalog_cod_collection(target uuid, receipt text)
returns void language plpgsql security definer set search_path='' as $$
begin
  perform public.require_vendor_admin();
  if exists(select 1 from public.core_fulfilments where order_id=target) then
    raise exception 'Record the verified collection in the platform fulfilment workspace';
  end if;
  perform public.core_record_cod_ledger(target,receipt);
end
$$;

create unique index core_cod_confirmation_reference on public.core_fulfilment_events
  (lower(btrim(details->>'reference'))) where action='cod' and result->>'status'='confirmed';

create function public.core_fulfilment_operation(target uuid, operation uuid, action_name text, payload jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  o public.orders%rowtype;
  i public.order_items%rowtype;
  l public.core_fulfilment_lines%rowtype;
  p public.core_packages%rowtype;
  s public.shipments%rowtype;
  previous public.core_fulfilment_events%rowtype;
  before_stage text;
  after_stage text;
  note text:=nullif(btrim(payload->>'note'),'');
  item_key uuid;
  package_key uuid;
  quantity integer;
  active_units integer;
  cancelled_units integer;
  discount_delta integer;
  tax_delta integer;
  entry record;
  next_state text;
  result jsonb:='{}'::jsonb;
  carrier text;
  tracking text;
  url text;
  collection text;
  amount integer;
  collected_on date;
  handover_at timestamptz;
  checks jsonb:=payload->'checks';
begin
  if not public.core_can_manage_orders() or (action_name='cod' and not public.is_administrator()) then
    raise exception 'insufficient_privilege' using errcode='42501';
  end if;
  if operation is null or jsonb_typeof(payload) is distinct from 'object' or octet_length(payload::text)>18000
    or length(note)>2000 then raise exception 'Invalid operation details'; end if;
  select * into o from public.orders where id=target for update;
  if not found then raise exception 'Order unavailable'; end if;
  select * into previous from public.core_fulfilment_events where operation_id=operation;
  if found then
    if (previous.order_id,previous.actor_id,previous.action,previous.details) is distinct from (target,auth.uid(),action_name,payload) then
      raise exception 'Operation reference already used';
    end if;
    return previous.result;
  end if;
  if not exists(select 1 from public.core_fulfilments where order_id=target) then
    if action_name<>'reconcile' or note is null then raise exception 'This order uses the historical workflow'; end if;
  elsif action_name='reconcile' then raise exception 'Reconciliation is reserved for historical orders';
  end if;
  before_stage:=public.core_fulfilment_stage(o);

  if action_name in ('pick','inspect','cancel_line') then
    select * into i from public.order_items where id=(payload->>'item_id')::uuid and order_id=target and cancelled_at is null;
    if not found then raise exception 'Active order item required'; end if;
    select * into l from public.core_fulfilment_lines where item_id=i.id;
    select active into active_units from public.core_parcel_quantities(target) where item_id=i.id;
  end if;
  if action_name in ('create_shipment','shipment_status','amend_shipment','void_package') then
    select * into p from public.core_packages where id=(payload->>'package_id')::uuid and order_id=target and voided_at is null;
    if not found or o.status='cancelled' then raise exception 'Active package required'; end if;
    select * into s from public.shipments where package_id=p.id;
  end if;

  case action_name
    when 'reconcile' then
      result:=jsonb_build_object('status','recorded');
    when 'start' then
      if o.status<>'confirmed' then raise exception 'Order must be confirmed'; end if;
      perform public.update_order_status(target,'processing','Preparation started');
    when 'pick' then
      quantity:=(payload->>'quantity')::integer;
      if o.status<>'processing' or quantity is null or quantity not between 0 and active_units
        or ((quantity<active_units or payload->>'issue' is not null) and note is null)
        or exists(select 1 from public.core_parcel_quantities(target) q where q.item_id=i.id and q.packed>0)
        or (payload->>'issue' is not null and payload->>'issue' not in ('missing','damaged'))
      then raise exception 'Check the picked quantity and describe any discrepancy'; end if;
      if payload->>'sku' is distinct from i.sku then raise exception 'Picked SKU does not match the order'; end if;
      insert into public.core_fulfilment_lines(item_id,picked,issue) values(i.id,quantity,
        coalesce(payload->>'issue',case when quantity<active_units then 'missing' end))
      on conflict(item_id) do update set picked=excluded.picked,issue=excluded.issue,qc=
        case when public.core_fulfilment_lines.qc in ('failed','reinspection_required') then 'reinspection_required' else 'pending' end;
    when 'inspect' then
      next_state:=payload->>'status';
      if o.status<>'processing' or l.picked is distinct from active_units or l.issue is not null
        or exists(select 1 from public.core_parcel_quantities(target) q where q.item_id=i.id and q.packed>0)
        or next_state is null or next_state not in ('passed','failed','reinspection_required')
        or (next_state<>'passed' and note is null)
        or jsonb_typeof(checks) is distinct from 'object'
        or exists(select 1 from unnest(array['product','variant','quantity','condition','damage','colour','packaging']) f
          where jsonb_typeof(checks->f) is distinct from 'boolean'
          or (next_state='passed' and checks->f is distinct from 'true'::jsonb))
        or coalesce(checks->>'size','') not in ('true','false','not_applicable')
        or (next_state='passed' and (checks->>'size'='false' or
          (nullif(i.product_snapshot#>>'{attributes,size}','') is not null and checks->>'size'<>'true')))
      then raise exception 'Complete inspection checks and record any failure or corrective action'; end if;
      update public.core_fulfilment_lines set qc=next_state where item_id=i.id;
      result:=jsonb_build_object('previous_inspection',l.qc,'inspection',next_state);
    when 'pack' then
      if o.status<>'processing' or before_stage<>'ready_to_pack'
        or length(coalesce(btrim(payload->>'package_type'),'')) not between 1 and 80
        or jsonb_typeof(payload->'items') is distinct from 'object' or payload->'items'='{}'::jsonb
      then raise exception 'Complete picking and pass inspection before packing'; end if;
      insert into public.core_packages(order_id,package_type,grams,length_mm,width_mm,height_mm,packed_by)
      values(target,btrim(payload->>'package_type'),(payload->>'grams')::integer,(payload->>'length_mm')::integer,
        (payload->>'width_mm')::integer,(payload->>'height_mm')::integer,auth.uid()) returning id into package_key;
      for entry in select * from jsonb_each_text(payload->'items') loop
        item_key:=entry.key::uuid;
        quantity:=entry.value::integer;
        if quantity is null or quantity<1 or not exists(select 1 from public.core_parcel_quantities(target) q
          where q.item_id=item_key and q.active-q.packed>=quantity)
        then raise exception 'Package exceeds the remaining active quantity'; end if;
        insert into public.core_package_items values(package_key,item_key,quantity);
      end loop;
      if not exists(select 1 from public.core_parcel_quantities(target) where active<>packed) then
        perform public.update_order_status(target,'packed','All active units packed after inspection');
      end if;
      result:=jsonb_build_object('package_id',package_key);
    when 'void_package' then
      if s.shipped_at is not null or exists(select 1 from public.shipments where order_id=target and shipped_at is not null)
        or o.status not in ('processing','packed') or length(coalesce(note,''))<4 then
        raise exception 'Record a reason and void the package before any handover';
      end if;
      update public.core_packages set voided_at=now() where id=p.id;
      update public.shipments set manual_status='cancelled',tracking_number=null,tracking_url=null where id=s.id;
      if o.status='packed' then update public.orders set status='processing' where id=target; end if;
      if s.id is not null then
        insert into public.notifications(user_id,type,title,body,data)
        values(o.user_id,'shipping.update','Parcel is being repacked','Factory1800 will update tracking when the parcel is ready.',
          jsonb_build_object('order_id',target,'shipment_id',s.id));
      end if;
      result:=jsonb_build_object('package_id',p.id,'status','voided');
    when 'create_shipment','amend_shipment' then
      carrier:=nullif(btrim(payload->>'courier'),'');
      tracking:=nullif(btrim(payload->>'tracking'),'');
      url:=nullif(btrim(payload->>'url'),'');
      if (action_name='create_shipment' and s.id is not null)
        or (action_name='amend_shipment' and (s.id is null or s.shipped_at is not null or length(coalesce(note,''))<4))
        or length(coalesce(carrier,'')) not between 1 and 120
        or length(coalesce(tracking,'')) not between 1 and 160
        or length(coalesce(btrim(payload->>'pickup_location'),'')) not between 2 and 250
        or (url is not null and (length(url)>500 or url !~* '^https://[a-z0-9][a-z0-9.-]*(:[0-9]{1,5})?([/?#][^[:space:][:cntrl:]\\]*)?$'))
      then raise exception 'Enter a courier, tracking reference, pickup location and valid HTTPS URL'; end if;
      if action_name='amend_shipment' then
        result:=jsonb_build_object('previous_courier',s.provider,'previous_tracking',s.tracking_number,
          'previous_url',s.tracking_url,'previous_estimated',s.estimated_delivery_date);
        update public.shipments set provider=carrier,tracking_number=tracking,tracking_url=url,
          estimated_delivery_date=nullif(payload->>'estimated','')::date where id=s.id returning * into s;
      else
        insert into public.shipments(order_id,package_id,provider,tracking_number,tracking_url,
          estimated_delivery_date,status,manual_status)
        values(target,p.id,carrier,tracking,url,nullif(payload->>'estimated','')::date,'processing','created')
        returning * into s;
      end if;
      result:=result||jsonb_build_object('shipment_id',s.id,'status',s.manual_status);
    when 'shipment_status' then
      next_state:=payload->>'status';
      if s.id is null or (s.manual_status,next_state) not in (
        ('created','ready_for_handover'),('ready_for_handover','handed_over'),
        ('handed_over','in_transit'),('handed_over','out_for_delivery'),('handed_over','delivered'),
        ('in_transit','out_for_delivery'),('in_transit','delivered'),('out_for_delivery','delivered'),
        ('handed_over','delivery_exception'),('in_transit','delivery_exception'),('out_for_delivery','delivery_exception'),
        ('delivery_exception','in_transit'),('delivery_exception','out_for_delivery'),
        ('delivery_exception','delivered'),('delivery_exception','returned_to_origin'))
        or next_state is null then raise exception 'Invalid manual shipment transition'; end if;
      if next_state in ('handed_over','delivery_exception','returned_to_origin') and
        length(coalesce(note,''))<4 then raise exception 'Record handover evidence or the exception reason'; end if;
      if next_state='handed_over' then
        handover_at:=coalesce(nullif(payload->>'handover_at','')::timestamptz,now());
        if handover_at<p.packed_at or handover_at>now() then
          raise exception 'Handover time must follow packing and cannot be in the future';
        end if;
        if o.status<>'packed' or o.inventory_released_at is not null or not public.core_order_dispatch_payment(o)
          or exists(select 1 from public.core_package_items pi join public.order_items oi on oi.id=pi.item_id
            left join public.core_fulfilment_lines f on f.item_id=oi.id
            where pi.package_id=p.id and (oi.cancelled_at is not null or f.qc is distinct from 'passed'
              or f.picked is distinct from (select q.active from public.core_parcel_quantities(target) q where q.item_id=oi.id) or oi.variant_id is null))
        then raise exception 'Order, payment or inspected stock is not ready for handover'; end if;
        for entry in select oi.variant_id,sum(pi.quantity)::integer units
          from public.core_package_items pi join public.order_items oi on oi.id=pi.item_id
          where pi.package_id=p.id group by oi.variant_id order by oi.variant_id
        loop
          if coalesce((select sum(t.quantity_delta) from public.inventory_transactions t
            where t.variant_id=entry.variant_id and (
              (t.reference_type='order' and t.reference_id=target and t.transaction_type='reservation')
              or (t.reference_type='order_item' and t.transaction_type='release' and exists(
                select 1 from public.order_items x where x.id=t.reference_id and x.order_id=target))
              or (t.reference_type='core_package' and t.transaction_type='sale' and exists(
                select 1 from public.core_packages x where x.id=t.reference_id and x.order_id=target)))),0)
            <> (select coalesce(sum(q.active-q.dispatched),0) from public.core_parcel_quantities(target) q
              join public.order_items oi on oi.id=q.item_id where oi.variant_id=entry.variant_id)
          then raise exception 'Order reservation reconciliation required'; end if;
          update public.inventory set quantity_on_hand=quantity_on_hand-entry.units,
            quantity_reserved=quantity_reserved-entry.units
          where variant_id=entry.variant_id and quantity_reserved>=entry.units and quantity_on_hand>=quantity_reserved;
          if not found then raise exception 'Order reservation reconciliation required'; end if;
          insert into public.inventory_transactions(variant_id,transaction_type,quantity_delta,reference_type,
            reference_id,idempotency_key,note,created_by)
          values(entry.variant_id,'sale',-entry.units,'core_package',p.id,'core:parcel:'||p.id||':'||entry.variant_id,
            'Physical handover recorded',auth.uid());
        end loop;
      end if;
      update public.shipments set manual_status=next_state,
        status=case when next_state='delivered' then 'delivered'::public.fulfilment_status
          when next_state='handed_over' then 'shipped'::public.fulfilment_status else status end,
        shipped_at=case when next_state='handed_over' then handover_at else shipped_at end,
        delivered_at=case when next_state='delivered' then now() else delivered_at end
      where id=s.id;
      if next_state='handed_over' and not exists(select 1 from public.core_parcel_quantities(target) where active<>dispatched) then
        update public.orders set inventory_committed_at=now() where id=target;
        perform public.update_order_status(target,'shipped','All parcels handed over');
      elsif next_state='delivered' and not exists(select 1 from public.core_packages cp
        left join public.shipments sh on sh.package_id=cp.id where cp.order_id=target and cp.voided_at is null
          and sh.manual_status is distinct from 'delivered') then
        perform public.update_order_status(target,'delivered','All parcels delivered');
      end if;
      insert into public.notifications(user_id,type,title,body,data)
      values(o.user_id,'shipping.update','Parcel '||replace(next_state,'_',' '),'Factory1800 recorded a parcel update.',
        jsonb_build_object('order_id',target,'shipment_id',s.id,'status',next_state));
      result:=jsonb_build_object('shipment_id',s.id,'previous_status',s.manual_status,'status',next_state);
    when 'cancel' then
      if length(coalesce(note,''))<3 then raise exception 'Record the cancellation reason'; end if;
      if o.status='cancelled' then raise exception 'Order is already cancelled'; end if;
      perform public.update_order_status(target,'cancelled','Staff cancelled before handover');
    when 'cancel_line' then
      quantity:=coalesce((payload->>'quantity')::integer,active_units);
      if o.status not in ('confirmed','processing') or o.payment_method<>'cod' or o.payment_status<>'pending'
        or o.inventory_released_at is not null or o.inventory_committed_at is not null
        or length(coalesce(note,''))<3 or i.variant_id is null
        or exists(select 1 from public.core_packages where order_id=target and voided_at is null)
        or quantity not between 1 and active_units
        or (select sum(active) from public.core_parcel_quantities(target))<=quantity
      then raise exception 'Cancel eligible units of an unpacked, unpaid COD order. Use order cancellation for the last units.'; end if;
      if coalesce((select sum(t.quantity_delta) from public.inventory_transactions t
        where t.variant_id=i.variant_id and (
          (t.reference_type='order' and t.reference_id=target and t.transaction_type='reservation') or
          (t.reference_type='order_item' and t.reference_id=i.id and t.transaction_type='release'))),0)<>active_units
      then raise exception 'Order reservation reconciliation required'; end if;
      update public.inventory set quantity_reserved=quantity_reserved-quantity
        where variant_id=i.variant_id and quantity_reserved>=quantity and quantity_on_hand>=quantity_reserved;
      if not found then raise exception 'Order reservation reconciliation required'; end if;
      insert into public.inventory_transactions(variant_id,transaction_type,quantity_delta,reference_type,
        reference_id,idempotency_key,note,created_by)
      values(i.variant_id,'release',-quantity,'order_item',i.id,'core:line-release:'||operation,note,auth.uid());
      cancelled_units:=i.quantity-active_units;
      insert into public.core_item_cancellations(item_id,quantity) values(i.id,cancelled_units+quantity)
        on conflict(item_id) do update set quantity=excluded.quantity;
      if active_units=quantity then
        update public.order_items set cancelled_at=now(),cancellation_reason='Cancelled before dispatch' where id=i.id;
      end if;
      update public.core_fulfilment_lines set picked=0,issue=null,qc='pending' where item_id=i.id;
      amount:=coalesce((i.product_snapshot->>'tax_paise')::integer,0);
      discount_delta:=i.discount_paise::bigint*(cancelled_units+quantity)/i.quantity-i.discount_paise::bigint*cancelled_units/i.quantity;
      tax_delta:=amount::bigint*(cancelled_units+quantity)/i.quantity-amount::bigint*cancelled_units/i.quantity;
      update public.orders set subtotal_paise=subtotal_paise-quantity*i.unit_price_paise,
        discount_paise=discount_paise-discount_delta,tax_paise=tax_paise-tax_delta,
        total_paise=total_paise-quantity*i.unit_price_paise+discount_delta-tax_delta where id=target;
      update public.coupon_usage set discount_paise=o.discount_paise-discount_delta where order_id=target;
      insert into public.notifications(user_id,type,title,body,data)
      values(o.user_id,'order.item_cancelled','Order quantity cancelled','Your order total was updated.',
        jsonb_build_object('order_id',target,'item_id',i.id,'quantity',quantity));
      result:=jsonb_build_object('cancelled_quantity',quantity);
    when 'cod' then
      perform public.require_vendor_admin();
      collection:=payload->>'collection';
      amount:=(payload->>'amount_paise')::integer;
      collected_on:=(payload->>'collected_on')::date;
      tracking:=nullif(btrim(payload->>'reference'),'');
      if o.payment_method<>'cod' or o.status not in ('delivered','return_requested','returned')
        or o.payment_status<>'pending' or collection is null
        or collection not in ('confirmed','short','missing','disputed') or length(coalesce(note,''))<4
        or amount is null or amount<0 or collected_on is null
        or collected_on<timezone('Asia/Kolkata',(select max(delivered_at) from public.shipments where order_id=target))::date or collected_on>timezone('Asia/Kolkata',now())::date
        or (collection='confirmed' and (amount<>o.total_paise or length(coalesce(tracking,'')) not between 4 and 180))
        or (collection='short' and (amount<=0 or amount>=o.total_paise))
        or (collection='missing' and amount<>0)
      then raise exception 'Record a verified full receipt or an unresolved collection exception'; end if;
      if collection='confirmed' then perform public.core_record_cod_ledger(target,tracking); end if;
      result:=jsonb_build_object('status',collection);
    else raise exception 'Unknown fulfilment operation';
  end case;
  select * into o from public.orders where id=target;
  after_stage:=public.core_fulfilment_stage(o);
  result:=result||jsonb_build_object('stage',after_stage);
  insert into public.core_fulfilment_events(operation_id,order_id,actor_id,action,previous_state,new_state,details,result)
    values(operation,target,auth.uid(),action_name,before_stage,after_stage,payload,result);
  return result;
end
$$;

revoke all on function public.core_fulfilment_operation(uuid,uuid,text,jsonb),
  public.admin_record_catalog_cod_collection(uuid,text) from public,anon,authenticated;
grant execute on function public.core_fulfilment_operation(uuid,uuid,text,jsonb),
  public.admin_record_catalog_cod_collection(uuid,text) to authenticated;

commit;
