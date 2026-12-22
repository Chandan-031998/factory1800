begin;

create table public.shiprocket_unmatched_events (
  awb text not null,
  event_key text not null,
  recorded_at timestamptz not null default now(),
  primary key(awb,event_key)
);
alter table public.shiprocket_unmatched_events enable row level security;
revoke all on public.shiprocket_unmatched_events from public,anon,authenticated;

create function public.shiprocket_complete(target uuid, task text, result jsonb) returns void
language plpgsql security definer set search_path='' as $$
declare s public.shipments; r public.core_shipment_provider_records;
begin
  select * into strict s from public.shipments where id=target;
  perform 1 from public.orders where id=s.order_id for update;
  select * into strict r from public.core_shipment_provider_records where shipment_id=target and provider_code='shiprocket' for update;
  if task='costs' then
    update public.core_shipment_provider_records set final_cost_paise=(result->>'cost')::integer,
      final_tax_paise=(result->>'tax')::integer,final_cod_cost_paise=(result->>'cod')::integer where shipment_id=target;
    return;
  end if;
  if task in ('create','awb','label','pickup','manifest','cancel') and not exists(
    select 1 from public.shiprocket_operations where shipment_id=target and action=task and completed_at is null
  ) then return; end if;
  if task='create' and r.booking_state='creating' then
    update public.core_shipment_provider_records set booking_state='booked',provider_status='created',exception=null,
      external_order_id=result->>'order_id',provider_shipment_reference=result->>'shipment_id' where shipment_id=target;
  elsif task='awb' then
    if r.booking_state<>'booked' or r.courier_id is distinct from result->>'courier_id'
      or nullif(result->>'awb','') is null then raise exception 'Carrier AWB identity mismatch'; end if;
    update public.core_shipment_provider_records set awb=result->>'awb',
      provider_status=case when confirmed_tracking_at is null then 'awb_assigned' else provider_status end where shipment_id=target;
    perform set_config('fact18.shiprocket_apply','true',true);
    update public.shipments set tracking_number=result->>'awb',provider=coalesce(result->>'courier','Shiprocket')
      where id=target;
    perform set_config('fact18.shiprocket_apply','false',true);
  elsif task='pickup' then
    update public.core_shipment_provider_records set pickup_reference=result->>'pickup_reference',
      provider_status=case when confirmed_tracking_at is null then 'pickup_requested' else provider_status end where shipment_id=target;
  elsif task='label' then update public.core_shipment_provider_records set label_url=result->>'url' where shipment_id=target;
  elsif task='manifest' then update public.core_shipment_provider_records set manifest_url=result->>'url' where shipment_id=target;
  elsif task='exception' then
    update public.core_shipment_provider_records set exception=result->>'code' where shipment_id=target;
    return;
  elsif task='cancel' then
    -- Request acceptance is not confirmation. Only tracking can clear the booking guard.
    update public.core_shipment_provider_records set provider_status='cancellation_pending' where shipment_id=target;
  end if;
  update public.shiprocket_operations set completed_at=now() where shipment_id=target and action=task;
end
$$;

create function public.shiprocket_tracking(awb_input text,event_key text,external_id text,
  occurred timestamptz,raw_status integer,estimated date default null) returns text
language plpgsql security definer set search_path='' as $$
declare r public.core_shipment_provider_records; s public.shipments; o public.orders; next_state text; previous text;
begin
  if nullif(awb_input,'') is null or length(awb_input)>70 or length(event_key) not between 1 and 140
    or occurred is null or occurred>now()+interval '5 minutes' then raise exception 'Invalid carrier event'; end if;
  select * into r from public.core_shipment_provider_records where provider_code='shiprocket' and awb=awb_input;
  if not found then
    insert into public.shiprocket_unmatched_events values(awb_input,event_key,now()) on conflict do nothing;
    return 'unmatched';
  end if;
  select * into strict s from public.shipments where id=r.shipment_id;
  select * into strict o from public.orders where id=s.order_id for update;
  select * into strict s from public.shipments where id=s.id for update;
  select * into strict r from public.core_shipment_provider_records where shipment_id=s.id for update;
  if r.provider_shipment_reference is distinct from external_id then
    update public.core_shipment_provider_records set exception='provider_identity_mismatch' where shipment_id=s.id;
    return 'mismatch';
  end if;
  insert into public.core_shipment_provider_events(shipment_id,provider_event_id,occurred_at,event_data)
    values(s.id,event_key,occurred,jsonb_build_object('status_code',raw_status,'source','authenticated_tracking'))
    on conflict do nothing;
  previous:=r.provider_status;
  next_state:=case raw_status
    when 1 then 'awb_assigned' when 2 then 'awb_assigned' when 5 then 'awb_assigned'
    when 3 then 'pickup_scheduled' when 4 then 'pickup_requested' when 15 then 'pickup_scheduled' when 19 then 'pickup_scheduled'
    when 6 then 'handed_over' when 42 then 'handed_over' when 51 then 'handed_over'
    when 18 then 'in_transit' when 38 then 'in_transit' when 17 then 'out_for_delivery' when 7 then 'delivered'
    when 13 then 'pickup_exception' when 20 then 'pickup_exception'
    when 21 then 'delivery_exception' when 22 then 'delivery_exception' when 23 then 'delivery_exception'
    when 12 then 'delivery_exception' when 24 then 'delivery_exception' when 25 then 'delivery_exception' when 39 then 'delivery_exception'
    when 16 then 'cancellation_pending' when 8 then 'cancelled' when 45 then 'cancelled'
    when 9 then 'rto_initiated' when 14 then 'rto_initiated' when 40 then 'rto_initiated'
    when 41 then 'rto_initiated' when 46 then 'rto_initiated' when 10 then 'returned_to_origin'
    when 11 then 'created' when 52 then 'created' end;
  if next_state is null then
    update public.core_shipment_provider_records set exception='unknown_carrier_status' where shipment_id=s.id;
    return 'unknown';
  end if;
  -- A duplicate can be reapplied after staff records missing handover. A stale milestone cannot regress a parcel.
  if r.provider_occurred_at is not null and occurred<r.provider_occurred_at then return 'stale'; end if;
  if (s.manual_status='delivered' and next_state<>'delivered') or (previous='cancelled' and
    next_state in ('handed_over','in_transit','out_for_delivery','delivered','rto_initiated','returned_to_origin')) then
    update public.core_shipment_provider_records set exception='carrier_terminal_state_conflict' where shipment_id=s.id;
    return 'review';
  end if;
  if previous in ('delivered','returned_to_origin','cancelled') then return 'stale'; end if;
  if (r.booking_state='cancellation_pending' and next_state not in ('cancellation_pending','cancelled'))
    or (next_state='cancelled' and s.shipped_at is not null) then
    update public.core_shipment_provider_records set exception='carrier_cancellation_conflict' where shipment_id=s.id;
    return 'review';
  end if;
  if next_state in ('handed_over','in_transit','out_for_delivery','delivered','delivery_exception','rto_initiated','returned_to_origin')
    and s.shipped_at is null then
    update public.core_shipment_provider_records set exception='carrier_event_before_handover' where shipment_id=s.id;
    return 'review';
  end if;
  if previous is distinct from next_state and not (case
    when previous in ('created','awb_assigned','pickup_requested','pickup_scheduled','pickup_exception') then
      next_state not in ('created','awb_assigned') or previous in ('created','awb_assigned')
    when previous='handed_over' then next_state in ('in_transit','out_for_delivery','delivered','delivery_exception','rto_initiated','returned_to_origin')
    when previous='in_transit' then next_state in ('out_for_delivery','delivered','delivery_exception','rto_initiated','returned_to_origin')
    when previous='out_for_delivery' then next_state in ('delivered','delivery_exception','rto_initiated','returned_to_origin')
    when previous='delivery_exception' then next_state in ('in_transit','out_for_delivery','delivered','rto_initiated','returned_to_origin')
    when previous='rto_initiated' then next_state='returned_to_origin'
    when previous='cancellation_pending' then next_state='cancelled'
    else false end) then return 'stale'; end if;

  update public.core_shipment_provider_records set provider_status=next_state,
    provider_occurred_at=occurred,confirmed_tracking_at=now(),
    booking_state=case when next_state='cancelled' then 'cancelled' else booking_state end,
    exception=case when next_state in ('rto_initiated','returned_to_origin') then 'warehouse_rto_review'
      when next_state='delivery_exception' then 'carrier_delivery_review'
      when next_state='pickup_exception' then 'carrier_pickup_review' end where shipment_id=s.id;
  if next_state in ('in_transit','out_for_delivery','delivered','delivery_exception','returned_to_origin') and s.shipped_at is not null
    and s.manual_status not in ('delivered','returned_to_origin') then
    update public.shipments set manual_status=next_state,estimated_delivery_date=coalesce(estimated,estimated_delivery_date),
      status=case when next_state='delivered' then 'delivered'::public.fulfilment_status else status end,
      delivered_at=case when next_state='delivered' then greatest(s.shipped_at,occurred) else delivered_at end where id=s.id;
    if next_state='delivered' and o.status in ('shipped','out_for_delivery') and o.inventory_committed_at is not null
      and not exists(select 1 from public.core_packages p left join public.shipments sh on sh.package_id=p.id
        where p.order_id=o.id and p.voided_at is null and sh.manual_status is distinct from 'delivered') then
      update public.orders set status='delivered' where id=o.id;
      insert into public.order_status_history(order_id,from_status,to_status,note)
        values(o.id,o.status,'delivered','Carrier delivery verified');
    end if;
  elsif next_state='cancelled' then
    update public.shipments set manual_status='cancelled' where id=s.id;
  end if;
  if next_state is distinct from previous and next_state in ('out_for_delivery','delivered','delivery_exception','returned_to_origin') then
    insert into public.notifications(user_id,type,title,body,data)
      values(o.user_id,'shipping.update','Parcel update','Your carrier shared an update for this parcel.',
        jsonb_build_object('order_id',o.id,'shipment_id',s.id,'status',next_state));
  end if;
  return 'verified';
end
$$;

create function public.shiprocket_customer_tracking(target uuid) returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_object_agg(s.id,jsonb_build_object('status',r.provider_status,'updated_at',r.provider_occurred_at,
    'verified',r.confirmed_tracking_at is not null)), '{}')
  from public.shipments s join public.orders o on o.id=s.order_id
    join public.core_shipment_provider_records r on r.shipment_id=s.id and r.provider_code='shiprocket'
  where o.id=target and (select auth.uid())=o.user_id
$$;

create function public.shiprocket_guard_cashfree_cancellation() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if new.return_id is null and exists(
    select 1 from public.core_shipment_provider_records p join public.shipments s on s.id=p.shipment_id
    where s.order_id=new.order_id and p.provider_code='shiprocket' and p.booking_state is distinct from 'cancelled'
  ) then raise exception 'Confirm carrier cancellation before requesting the refund'; end if;
  return new;
end
$$;
create trigger shiprocket_guard_cashfree_cancellation before insert on public.cashfree_refund_requests
  for each row execute function public.shiprocket_guard_cashfree_cancellation();

revoke all on function public.shiprocket_complete(uuid,text,jsonb),
  public.shiprocket_tracking(text,text,text,timestamptz,integer,date),public.shiprocket_customer_tracking(uuid),
  public.shiprocket_guard_cashfree_cancellation() from public,anon,authenticated;
grant execute on function public.shiprocket_complete(uuid,text,jsonb),
  public.shiprocket_tracking(text,text,text,timestamptz,integer,date) to service_role;
grant execute on function public.shiprocket_customer_tracking(uuid) to authenticated;
alter function public.core_fulfilment_state(uuid) rename to core_fulfilment_state_without_carrier;
revoke all on function public.core_fulfilment_state_without_carrier(uuid) from public,anon,authenticated;
create function public.core_fulfilment_state(target uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare base jsonb;
begin
  base:=public.core_fulfilment_state_without_carrier(target);
  if jsonb_typeof(base->'packages') is distinct from 'array' then return base; end if;
  return jsonb_set(base,'{packages}',coalesce((select jsonb_agg(p.value||jsonb_build_object(
    'carrier_managed',r.shipment_id is not null,'carrier_active',r.booking_state is distinct from 'cancelled' and r.shipment_id is not null
  ) order by p.position) from jsonb_array_elements(base->'packages') with ordinality p(value,position)
    left join public.core_shipment_provider_records r on r.shipment_id=(p.value#>>'{shipment,id}')::uuid
    and r.provider_code='shiprocket'),'[]'::jsonb));
end
$$;
revoke all on function public.core_fulfilment_state(uuid) from public,anon,authenticated;
grant execute on function public.core_fulfilment_state(uuid) to authenticated;
commit;
