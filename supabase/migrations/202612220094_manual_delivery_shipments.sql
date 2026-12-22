begin;
create sequence public.core_manual_tracking_reference start 10000001;
revoke all on sequence public.core_manual_tracking_reference from public,anon,authenticated,service_role;

create table public.core_manual_shipment_details (
  shipment_id uuid primary key references public.shipments(id),
  partner_id uuid not null references public.delivery_partners(id),
  partner_reference text check(length(partner_reference)<=160),
  pickup_location text not null check(length(pickup_location) between 2 and 250),
  delivery_city text not null,
  delivery_pin text not null,
  charge_paise integer not null check(charge_paise>=0),
  milestone text not null default 'created' check(milestone in ('created','ready_for_handover','handed_over',
    'in_transit','out_for_delivery','delivered','delivery_delayed','delivery_failed','returned_to_warehouse')),
  internal_remarks text not null default '' check(length(internal_remarks)<=2000),
  public_update text check(length(public_update)<=240),
  updated_by uuid not null references auth.users(id),
  updated_at timestamptz not null default now()
);
alter table public.core_manual_shipment_details enable row level security;
revoke all on public.core_manual_shipment_details from public,anon,authenticated,service_role;

alter function public.core_fulfilment_operation(uuid,uuid,text,jsonb) rename to core_fulfilment_base_operation;
revoke all on function public.core_fulfilment_base_operation(uuid,uuid,text,jsonb) from public,anon,authenticated,service_role;

create function public.core_fulfilment_operation(target uuid, operation uuid, action_name text, payload jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare o public.orders; p public.core_packages; s public.shipments; partner public.delivery_partners;
  details public.core_manual_shipment_details; prior public.core_fulfilment_events; applied jsonb;
  ref text; next text; base_status text; customer_message text:=nullif(trim(payload->>'public_update'),'');
  remarks text:=coalesce(trim(payload->>'note'),''); stage text;
begin
  if not public.core_can_manage_orders() then raise exception 'Warehouse MFA required' using errcode='42501'; end if;
  if operation is null or jsonb_typeof(payload) is distinct from 'object' or octet_length(payload::text)>18000
    or length(remarks)>2000 or length(customer_message)>240 then raise exception 'Invalid shipment operation details'; end if;
  select * into strict o from public.orders where id=target for update;
  select * into prior from public.core_fulfilment_events where operation_id=operation;
  if found then
    if (prior.order_id,prior.actor_id,prior.action,prior.details) is distinct from (target,auth.uid(),action_name,payload)
      then raise exception 'Operation reference already used'; end if;
    return prior.result;
  end if;

  if action_name not in ('assign_delivery_partner','create_shipment','amend_shipment','shipment_status') then
    return public.core_fulfilment_base_operation(target,operation,action_name,payload);
  end if;
  select * into p from public.core_packages where id=(payload->>'package_id')::uuid and order_id=target and voided_at is null;
  if p.id is null or o.status='cancelled' then raise exception 'Active package required'; end if;
  select * into s from public.shipments where package_id=p.id and order_id=target;
  select * into details from public.core_manual_shipment_details where shipment_id=s.id;

  if action_name in ('create_shipment','amend_shipment') then
    if o.local_delivery_required or details.shipment_id is not null
      then raise exception 'Assign an eligible local delivery partner'; end if;
    return public.core_fulfilment_base_operation(target,operation,action_name,payload);
  end if;

  if action_name='assign_delivery_partner' then
    if o.status<>'packed' or o.inventory_released_at is not null or not public.core_order_dispatch_payment(o)
      or not exists(select 1 from public.core_package_items where package_id=p.id)
      or exists(select 1 from public.core_package_items pi join public.order_items oi on oi.id=pi.item_id
        left join public.core_fulfilment_lines l on l.item_id=oi.id
        where pi.package_id=p.id and (oi.cancelled_at is not null or l.qc is distinct from 'passed'))
      or (s.id is not null and (s.shipped_at is not null or s.manual_status not in ('created','ready_for_handover')))
      or (s.id is not null and exists(select 1 from public.core_shipment_provider_records r where r.shipment_id=s.id))
      then raise exception 'Payment and inspected package must be ready before partner assignment'; end if;
    select * into partner from public.delivery_partners d where d.id=(payload->>'partner_id')::uuid and d.active
      and lower(d.city)=lower(trim(o.shipping_address->>'city')) and lower(d.state)=lower(trim(o.shipping_address->>'state'))
      and o.shipping_address->>'postal_code'=any(d.pins) for share;
    if not found then raise exception 'Choose an active delivery partner covering this city, state and PIN'; end if;
    ref:=case when details.shipment_id is not null then s.tracking_number
      else 'F18-D-'||nextval('public.core_manual_tracking_reference') end;
    if nullif(payload->>'estimated','')::date<current_date then raise exception 'Enter a current or future delivery date'; end if;
    if s.id is not null and length(remarks)<4 then raise exception 'Record the reason for correcting the shipment'; end if;
    applied:=public.core_fulfilment_base_operation(target,operation,case when s.id is null then 'create_shipment' else 'amend_shipment' end,
      jsonb_build_object('package_id',p.id,'courier',partner.name,'tracking',ref,'pickup_location',trim(payload->>'pickup_location'),
        'estimated',payload->>'estimated','note',remarks));
    insert into public.core_manual_shipment_details(shipment_id,partner_id,partner_reference,pickup_location,
      delivery_city,delivery_pin,charge_paise,milestone,internal_remarks,public_update,updated_by)
    values((applied->>'shipment_id')::uuid,partner.id,nullif(trim(payload->>'partner_reference'),''),
      trim(payload->>'pickup_location'),o.shipping_address->>'city',o.shipping_address->>'postal_code',
      coalesce((payload->>'charge_paise')::integer,partner.charge_paise),
      case when s.manual_status='ready_for_handover' then s.manual_status else 'created' end,remarks,customer_message,auth.uid())
    on conflict(shipment_id) do update set partner_id=excluded.partner_id,partner_reference=excluded.partner_reference,
      pickup_location=excluded.pickup_location,charge_paise=excluded.charge_paise,internal_remarks=excluded.internal_remarks,
      public_update=excluded.public_update,updated_by=excluded.updated_by,updated_at=now();
  else
    next:=payload->>'status';
    if s.id is null then raise exception 'Assign a shipment before recording tracking'; end if;
    if o.local_delivery_required and details.shipment_id is null and s.shipped_at is null
      then raise exception 'Assign a delivery partner before dispatch'; end if;
    if details.shipment_id is null then
      return public.core_fulfilment_base_operation(target,operation,action_name,payload);
    end if;
    if not coalesce(next in ('ready_for_handover','handed_over','in_transit','out_for_delivery','delivered',
      'delivery_delayed','delivery_failed','returned_to_warehouse'),false) then raise exception 'Invalid manual delivery milestone'; end if;
    base_status:=case when next in ('delivery_delayed','delivery_failed') then 'delivery_exception'
      when next='returned_to_warehouse' then 'returned_to_origin' else next end;
    if next in ('delivery_delayed','delivery_failed','returned_to_warehouse') and length(remarks)<4
      then raise exception 'Enter the delivery exception or return evidence'; end if;
    if next='delivered' and length(remarks)<4 then raise exception 'Record delivery confirmation evidence'; end if;
    if payload->>'handover_at' is not null and next='handed_over' and not coalesce(
      (payload->>'handover_at')::timestamptz between p.packed_at and now(),false)
      then raise exception 'Handover time must be after packing and cannot be in the future'; end if;
    if base_status='delivery_exception' and s.manual_status='delivery_exception' and next<>details.milestone then
      stage:=public.core_fulfilment_stage(o);
      applied:=jsonb_build_object('shipment_id',s.id,'stage',stage,'status',next,'previous_status',details.milestone);
      insert into public.core_fulfilment_events(operation_id,order_id,actor_id,action,previous_state,new_state,details,result)
        values(operation,target,auth.uid(),action_name,stage,stage,payload,applied);
    else
      applied:=public.core_fulfilment_base_operation(target,operation,action_name,payload||jsonb_build_object('status',base_status));
    end if;
    update public.core_manual_shipment_details set milestone=next,internal_remarks=remarks,public_update=customer_message,
      updated_by=auth.uid(),updated_at=now() where shipment_id=s.id;
  end if;
  update public.core_fulfilment_events set action=action_name,details=payload where operation_id=operation;
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'core.manual_delivery_'||action_name,'shipments',applied->>'shipment_id',
      jsonb_build_object('order_id',target,'operation_id',operation,'milestone',next,'partner_id',partner.id));
  return applied;
end
$$;

create or replace function public.core_fulfilment_state(target uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare original jsonb;
begin
  original:=public.core_fulfilment_state_without_carrier(target);
  if jsonb_typeof(original->'packages') is distinct from 'array' then return original; end if;
  return jsonb_set(original,'{packages}',coalesce((select jsonb_agg(parcel.value||jsonb_build_object(
    'local_delivery',to_jsonb(m),
    'historical_booking',r.shipment_id is not null,
    'historical_hold',r.shipment_id is not null and r.booking_state is distinct from 'cancelled'
  ) order by parcel.position) from jsonb_array_elements(original->'packages') with ordinality parcel(value,position)
    left join public.core_manual_shipment_details m on m.shipment_id=(parcel.value#>>'{shipment,id}')::uuid
    left join public.core_shipment_provider_records r on r.shipment_id=(parcel.value#>>'{shipment,id}')::uuid),'[]'));
end
$$;

alter function public.track_my_order(text) rename to core_track_order_base;
revoke all on function public.core_track_order_base(text) from public,anon,authenticated,service_role;
create function public.track_my_order(p_order_number text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare original jsonb;
begin
  original:=public.core_track_order_base(p_order_number);
  return jsonb_set(original,'{platform_packages}',coalesce((select jsonb_agg(
    (parcel.value-'reference')||jsonb_build_object(
      'status',case when parcel.value->>'status'='cancelled' then 'cancelled' else coalesce(m.milestone,parcel.value->>'status') end,
      'partner_reference',m.partner_reference,'latest_update',m.public_update,'updated_at',m.updated_at,
      'tracking_url',case when r.shipment_id is null then parcel.value->>'tracking_url' end
    ) order by parcel.position) from jsonb_array_elements(original->'platform_packages') with ordinality parcel(value,position)
    left join public.core_manual_shipment_details m on m.shipment_id=(parcel.value->>'id')::uuid
    left join public.core_shipment_provider_records r on r.shipment_id=(parcel.value->>'id')::uuid),'[]'));
end
$$;

revoke all on function public.core_fulfilment_operation(uuid,uuid,text,jsonb),public.track_my_order(text)
  from public,anon,authenticated,service_role;
grant execute on function public.core_fulfilment_operation(uuid,uuid,text,jsonb),public.track_my_order(text) to authenticated;
commit;
