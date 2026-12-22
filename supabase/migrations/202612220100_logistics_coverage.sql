begin;

-- Coverage applies to the designated dispatch origin. Existing methods retain
-- their legacy local rules until staff explicitly configure an origin.
create table public.core_logistics_origins (
  method_code text primary key references public.shipping_methods(code),
  name text not null check(length(name) between 2 and 160),
  city text not null check(length(city) between 2 and 100),
  state text not null check(length(state) between 2 and 100)
);
create table public.core_logistics_coverage (
  id uuid primary key default gen_random_uuid(),
  method_code text not null references public.core_logistics_origins(method_code),
  partner_id uuid not null references public.delivery_partners(id),
  city text not null check(length(city) between 2 and 100),
  state text not null check(length(state) between 2 and 100),
  area text not null default '' check(length(area)<=160),
  pin text not null check(pin ~ '^[1-9][0-9]{5}$'),
  priority text not null check(priority in ('primary','backup')),
  capability text not null check(capability in ('local','intercity','interstate')),
  prepaid boolean not null,
  cod boolean not null default false,
  active boolean not null default true,
  days_min integer not null check(days_min between 0 and 60),
  days_max integer not null check(days_max between days_min and 60),
  unique(method_code,partner_id,city,state,pin)
);
create index core_logistics_coverage_destination on public.core_logistics_coverage(method_code,lower(city),lower(state),pin) where active;
alter table public.core_logistics_origins enable row level security;
alter table public.core_logistics_coverage enable row level security;
revoke all on public.core_logistics_origins,public.core_logistics_coverage from public,anon,authenticated,service_role;

create function public.core_logistics_eligible(method text,destination_city text,destination_state text,pin text,payment text)
returns table(partner_id uuid,priority text,days_min integer,days_max integer)
language sql stable security definer set search_path='' as $$
  select d.id,c.priority,c.days_min,c.days_max from public.core_logistics_coverage c
  join public.core_logistics_origins origin on origin.method_code=c.method_code
  join public.delivery_partners d on d.id=c.partner_id and d.active
  where c.method_code=method and c.active and lower(c.city)=lower(btrim(destination_city))
    and lower(c.state)=lower(btrim(destination_state)) and c.pin=core_logistics_eligible.pin
    and case payment when 'cashfree' then c.prepaid when 'cod' then c.cod else false end
    and case c.capability
      when 'local' then lower(origin.city)=lower(c.city) and lower(origin.state)=lower(c.state)
      when 'intercity' then lower(origin.state)=lower(c.state) and d.partner_kind in ('courier','intercity')
      when 'interstate' then d.partner_kind in ('courier','intercity') end
  union all
  select d.id,'primary',d.days_min,d.days_max from public.delivery_partners d
  where not exists(select from public.core_logistics_origins origin where origin.method_code=method)
    and d.active and coalesce(d.partner_kind,'agency') not in ('courier','intercity')
    and lower(d.city)=lower(btrim(destination_city)) and lower(d.state)=lower(btrim(destination_state))
    and core_logistics_eligible.pin=any(d.pins)
$$;

create or replace function public.core_check_local_delivery(method text, city text, region text, pin text, payment text)
returns boolean language sql stable security definer set search_path='' as $$
  select coalesce(payment in ('cod','cashfree') and exists(
    select from public.core_shipping_pins rule join public.shipping_methods m on m.code=rule.method_code
    where m.is_active and rule.method_code=method and rule.pin=core_check_local_delivery.pin
      and (payment<>'cod' or rule.cod_enabled)
  ) and exists(select from public.core_logistics_eligible(method,city,region,pin,payment)),false)
$$;

create or replace function public.core_require_local_delivery() returns trigger
language plpgsql security definer set search_path='' as $$
declare pilot boolean; qualified uuid;
begin
  if new.checkout_intent is null then return new; end if;
  select enabled into pilot from public.core_fulfilment_config where singleton for share;
  new.local_delivery_required:=new.payment_method='cashfree' or (pilot and new.payment_method='cod');
  if new.local_delivery_required then
    perform 1 from public.core_shipping_pins r join public.shipping_methods m on m.code=r.method_code
      where r.method_code=new.delivery_method and r.pin=new.shipping_address->>'postal_code' and m.is_active
      and (new.payment_method<>'cod' or r.cod_enabled) for share of r,m;
    if not found then raise exception 'Delivery is unavailable for this PIN and payment method'; end if;
    perform 1 from public.core_logistics_origins where method_code=new.delivery_method for share;
    perform 1 from public.core_logistics_coverage where method_code=new.delivery_method
      and pin=new.shipping_address->>'postal_code' for share;
    select d.id into qualified from public.core_logistics_eligible(new.delivery_method,new.shipping_address->>'city',
      new.shipping_address->>'state',new.shipping_address->>'postal_code',new.payment_method) eligible
      join public.delivery_partners d on d.id=eligible.partner_id and d.active
      order by eligible.priority desc,eligible.days_max,d.id limit 1 for share of d;
    if qualified is null then raise exception 'Delivery is unavailable for this city, state and PIN' using errcode='PT422'; end if;
  end if;
  return new;
end
$$;

create or replace function public.core_delivery_partners_for_order(target uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if not public.core_can_manage_orders() then raise exception 'Warehouse MFA required' using errcode='42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'name',d.name,'city',d.city,'charge_paise',d.charge_paise,
    'days_min',coverage.days_min,'days_max',coverage.days_max,'priority',coverage.priority,'kind',d.partner_kind,
    'pickup_location',origin.name) order by coverage.priority desc,d.charge_paise,coverage.days_max,d.name,d.id)
    from public.orders o join public.core_fulfilments f on f.order_id=o.id
    cross join lateral public.core_logistics_eligible(o.delivery_method,o.shipping_address->>'city',
      o.shipping_address->>'state',o.shipping_address->>'postal_code',o.payment_method) coverage
    join public.delivery_partners d on d.id=coverage.partner_id
    left join public.core_logistics_origins origin on origin.method_code=o.delivery_method where o.id=target),'[]');
end
$$;

create function public.core_logistics_config(action text default 'read', details jsonb default '{}') returns jsonb
language plpgsql security definer set search_path='' as $$
declare saved jsonb; target uuid; previous timestamptz; selected_method text; method_active boolean;
begin
  if auth.uid() is null or coalesce(auth.jwt()->>'aal','')<>'aal2'
    or not (public.is_administrator() or public.has_permission('settings.manage')) then
    raise exception 'Settings authorization and MFA required' using errcode='42501';
  end if;
  if jsonb_typeof(details)<>'object' or octet_length(details::text)>18000 then raise exception 'Invalid logistics settings'; end if;
  if action='partner_save' then
    saved:=public.core_delivery_partner_admin(details->'base');
    target:=(saved->>'id')::uuid;
    update public.delivery_partners set partner_kind=nullif(details->>'kind','') where id=target;
    insert into public.core_logistics_partner_profiles(partner_id,details)
    values(target,coalesce(details->'profile','{}')) on conflict(partner_id) do update set details=excluded.details,updated_at=now();
    return saved||jsonb_build_object('partner_kind',nullif(details->>'kind',''));
  elsif action in ('suspend','resume','profile') then
    target:=(details->>'id')::uuid;
    if action='profile' then
      return coalesce((select p.details from public.core_logistics_partner_profiles p where partner_id=target),'{}');
    end if;
    select updated_at into strict previous from public.delivery_partners where id=target for update;
    if previous is distinct from (details->>'version')::timestamptz then raise exception 'Partner changed. Reload and try again.' using errcode='PT409'; end if;
    if action='suspend' then
      update public.delivery_partners set suspended_at=now(),active=false,updated_at=clock_timestamp() where id=target;
    else
      update public.delivery_partners set suspended_at=null,updated_at=clock_timestamp() where id=target;
    end if;
  elsif action in ('origin','coverage') then
    selected_method:=details->>'method_code';
    select is_active into strict method_active from public.shipping_methods method where method.code=selected_method for update;
    if action='origin' then
      if method_active and not exists(select from public.core_logistics_origins where method_code=selected_method) then
        raise exception 'Disable the method temporarily before switching to explicit origin coverage';
      end if;
      insert into public.core_logistics_origins(method_code,name,city,state)
      values(selected_method,btrim(details->>'name'),btrim(details->>'city'),btrim(details->>'state'))
      on conflict(method_code) do update set name=excluded.name,city=excluded.city,state=excluded.state;
    else
      target:=coalesce((details->>'id')::uuid,gen_random_uuid());
      insert into public.core_logistics_coverage(id,method_code,partner_id,city,state,area,pin,priority,capability,
        prepaid,cod,active,days_min,days_max)
      values(target,selected_method,(details->>'partner_id')::uuid,lower(btrim(details->>'city')),lower(btrim(details->>'state')),
        btrim(coalesce(details->>'area','')),details->>'pin',details->>'priority',details->>'capability',
        (details->>'prepaid')::boolean,false,(details->>'active')::boolean,
        (details->>'days_min')::integer,(details->>'days_max')::integer)
      on conflict(id) do update set method_code=excluded.method_code,partner_id=excluded.partner_id,city=excluded.city,
        state=excluded.state,area=excluded.area,pin=excluded.pin,priority=excluded.priority,capability=excluded.capability,
        prepaid=excluded.prepaid,active=excluded.active,days_min=excluded.days_min,days_max=excluded.days_max;
    end if;
  elsif action='read' then
    return jsonb_build_object(
      'origins',coalesce((select jsonb_agg(to_jsonb(o) order by method_code) from public.core_logistics_origins o),'[]'),
      'coverage',coalesce((select jsonb_agg(to_jsonb(c) order by state,city,pin,priority) from public.core_logistics_coverage c),'[]'),
      'partners',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',name,'kind',partner_kind,
        'version',updated_at,'active',active,'suspended',suspended_at is not null) order by name,id) from public.delivery_partners),'[]'));
  else raise exception 'Unknown logistics configuration action';
  end if;
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
  values(auth.uid(),'logistics.config_'||action,'core_logistics_configuration',coalesce(target::text,selected_method),'{}');
  return jsonb_build_object('id',target);
end
$$;

revoke all on function public.core_logistics_config(text,jsonb),public.core_logistics_eligible(text,text,text,text,text)
  from public,anon,authenticated,service_role;
grant execute on function public.core_logistics_config(text,jsonb) to authenticated;

create or replace function public.core_fulfilment_operation(target uuid, operation uuid, action_name text, payload jsonb)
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

  if action_name='void_package' and exists(select from public.shipments parcel join public.core_logistics_bookings booking
    on booking.shipment_id=parcel.id where parcel.package_id=(payload->>'package_id')::uuid and parcel.order_id=target
    and booking.cancelled_at is null) then raise exception 'Record courier cancellation before voiding the parcel'; end if;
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
    perform 1 from public.core_logistics_origins where method_code=o.delivery_method for share;
    perform 1 from public.core_logistics_coverage where method_code=o.delivery_method
      and pin=o.shipping_address->>'postal_code' for share;
    select d.* into partner from public.core_logistics_eligible(o.delivery_method,o.shipping_address->>'city',
      o.shipping_address->>'state',o.shipping_address->>'postal_code',o.payment_method) eligible
      join public.delivery_partners d on d.id=eligible.partner_id and d.active
      where d.id=(payload->>'partner_id')::uuid for share of d;
    if not found then raise exception 'Choose an active delivery partner covering this city, state and PIN'; end if;
    if exists(select from public.core_logistics_origins origin where origin.method_code=o.delivery_method
      and lower(origin.name) is distinct from lower(trim(payload->>'pickup_location')))
      then raise exception 'Use the verified pickup location configured for this shipping method'; end if;
    if s.id is not null and exists(select from public.core_logistics_bookings where shipment_id=s.id and cancelled_at is null)
      and details.partner_id is distinct from partner.id then raise exception 'Resolve the existing courier booking before reassigning this parcel'; end if;
    ref:=case when details.shipment_id is not null then s.tracking_number
      else (select tracking_prefix from public.core_logistics_preferences where singleton)
        ||nextval('public.core_manual_tracking_reference') end;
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
    if next='handed_over' and details.shipment_id is not null
      and exists(select from public.delivery_partners where id=details.partner_id and partner_kind='courier')
      and not exists(select from public.core_logistics_bookings where shipment_id=s.id and cancelled_at is null)
      then raise exception 'Record the external courier booking before handover'; end if;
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

commit;
