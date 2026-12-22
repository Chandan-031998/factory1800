begin;

create table public.core_lp2_settings (
  singleton boolean primary key default true check(singleton),
  enabled boolean not null default false
);
insert into public.core_lp2_settings default values;

create table public.core_lp2_enrolled_partners (
  partner_id uuid primary key references public.delivery_partners(id)
);

create table public.core_lp2_assignments (
  id uuid primary key default gen_random_uuid(),
  shipment_id uuid not null references public.core_manual_shipment_details(shipment_id),
  partner_id uuid not null references public.delivery_partners(id),
  source_operation uuid unique references public.core_fulfilment_events(operation_id),
  instructions text not null default '' check(length(instructions)<=1200),
  response text not null default 'new' check(response in ('new','accepted','declined')),
  decline_reason text,
  availability text check(availability in ('available','delayed')),
  pickup_at timestamptz,
  pickup_acknowledged_at timestamptz,
  assigned_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  superseded_at timestamptz,
  revision integer not null default 0
);
create unique index core_lp2_current_shipment on public.core_lp2_assignments(shipment_id) where superseded_at is null;
create index core_lp2_partner_assignments on public.core_lp2_assignments(partner_id,assigned_at desc,id);

create table public.core_lp2_events (
  operation uuid primary key,
  assignment_id uuid not null references public.core_lp2_assignments(id),
  actor uuid not null references auth.users(id),
  action text not null check(action in ('accept','decline','available','delay','acknowledge','picked_up','in_transit','out_for_delivery')),
  request jsonb not null,
  previous_state jsonb not null,
  new_state jsonb,
  public_message text,
  occurred_at timestamptz not null default clock_timestamp()
);
create index core_lp2_events_assignment on public.core_lp2_events(assignment_id,occurred_at);
alter table public.core_lp2_settings enable row level security;
alter table public.core_lp2_enrolled_partners enable row level security;
alter table public.core_lp2_assignments enable row level security;
alter table public.core_lp2_events enable row level security;
revoke all on public.core_lp2_settings,public.core_lp2_enrolled_partners,public.core_lp2_assignments,public.core_lp2_events
  from public,anon,authenticated,service_role;

-- Adopt undispatched manual assignments only. Previously shipped parcels stay with the existing staff workflow.
insert into public.core_lp2_assignments(shipment_id,partner_id,assigned_at,updated_at)
select s.id,m.partner_id,s.created_at,s.created_at from public.core_manual_shipment_details m
join public.shipments s on s.id=m.shipment_id
join public.core_packages p on p.id=s.package_id and p.voided_at is null
join public.orders o on o.id=s.order_id
where s.shipped_at is null and s.manual_status in ('created','ready_for_handover') and o.status='packed'
  and not exists(select from public.core_shipment_provider_records r where r.shipment_id=s.id);

create function public.core_lp2_partner() returns uuid
language sql stable security definer set search_path='' as $$
  select a.partner_id from public.core_logistics_applications a
  join public.delivery_partners p on p.id=a.partner_id and p.active and p.suspended_at is null
  join public.core_lp2_enrolled_partners e on e.partner_id=p.id
  join public.core_lp2_settings g on g.singleton and g.enabled
  where a.user_id=auth.uid() and a.email=public.core_logistics_portal_identity()
    and a.status='approved' and auth.jwt()->>'aal'='aal2'
$$;
create function public.core_lp2_access() returns boolean
language sql stable security definer set search_path='' as $$select public.core_lp2_partner() is not null$$;

-- Wrap the existing assignment workflow. The old operation remains in charge of paid, packed, booking and eligibility guards.
alter function public.core_fulfilment_operation(uuid,uuid,text,jsonb) rename to core_lp2_admin_fulfilment;
revoke all on function public.core_lp2_admin_fulfilment(uuid,uuid,text,jsonb) from public,anon,authenticated,service_role;
create function public.core_fulfilment_operation(target uuid,operation uuid,action_name text,payload jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare applied jsonb; shipment uuid; instruction text; replay boolean;
begin
  if not public.core_can_manage_orders() then raise exception 'Warehouse MFA required' using errcode='42501'; end if;
  if action_name='assign_delivery_partner' then
    instruction:=coalesce(btrim(payload->>'partner_instructions'),'');
    if length(instruction)>1200 then raise exception 'Partner instructions must be at most 1200 characters'; end if;
    perform 1 from public.orders where id=target for update;
    select exists(select from public.core_fulfilment_events where operation_id=operation) into replay;
  end if;
  applied:=public.core_lp2_admin_fulfilment(target,operation,action_name,payload);
  if action_name='assign_delivery_partner' and not replay then
    shipment:=(applied->>'shipment_id')::uuid;
    update public.core_lp2_assignments set superseded_at=clock_timestamp()
    where shipment_id=shipment and superseded_at is null;
    insert into public.core_lp2_assignments(shipment_id,partner_id,source_operation,instructions)
    values(shipment,(payload->>'partner_id')::uuid,operation,instruction);
  end if;
  return applied;
end
$$;

-- The canonical dispatcher is private. Its only non-staff authorization is a pending row
-- created by the scoped partner RPC in the same transaction, bound to the exact action and parcel.
create function public.core_lp2_transit_authorized(target uuid,operation uuid,action_name text,payload jsonb) returns boolean
language sql stable security definer set search_path='' as $$
  select action_name='shipment_status' and exists(
    select from public.core_lp2_events e
    join public.core_lp2_assignments a on a.id=e.assignment_id and a.superseded_at is null
    join public.core_manual_shipment_details m on m.shipment_id=a.shipment_id and m.partner_id=a.partner_id
    join public.shipments s on s.id=a.shipment_id and s.shipped_at is not null
    where e.operation=$2 and e.actor=auth.uid() and e.new_state is null and a.response='accepted'
      and a.partner_id=public.core_lp2_partner() and s.order_id=target and s.package_id::text=payload->>'package_id'
      and e.action=payload->>'status' and e.action in ('in_transit','out_for_delivery')
      and (s.manual_status,e.action) in (('handed_over','in_transit'),('in_transit','out_for_delivery'))
  )
$$;
do $$
declare definition text; needle text:='not public.core_can_manage_orders() or (action_name=''cod'' and not public.is_administrator())';
begin
  definition:=pg_get_functiondef('public.core_fulfilment_base_operation(uuid,uuid,text,jsonb)'::regprocedure);
  if strpos(definition,needle)=0 or (length(definition)-length(replace(definition,needle,'')))<>length(needle)
    then raise exception 'Canonical fulfilment authorization changed before LP2'; end if;
  execute replace(definition,needle,
    '(not public.core_can_manage_orders() and not public.core_lp2_transit_authorized(target,operation,action_name,payload)) or (action_name=''cod'' and not public.is_administrator())');
end
$$;

create function public.core_lp2_act(target uuid, operation uuid, action text, version integer, details jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare partner uuid; parcel public.shipments; assignment public.core_lp2_assignments; o public.orders;
  prior public.core_lp2_events; actor uuid:=auth.uid(); note text:=nullif(btrim(details->>'note'),''); pickup timestamptz;
  before_state jsonb; after_state jsonb; message text; recorded_at timestamptz; body jsonb;
begin
  if operation is null or version is null or action is null or jsonb_typeof(details) is distinct from 'object'
    or octet_length(details::text)>4000 or length(note)>600
    then raise exception 'Invalid assignment operation'; end if;
  partner:=public.core_lp2_partner();
  if partner is null then raise exception 'Active operational membership and MFA required' using errcode='42501'; end if;
  select s.* into parcel from public.core_lp2_assignments a join public.shipments s on s.id=a.shipment_id
  where a.id=target and a.partner_id=partner;
  if not found then raise exception 'Assignment unavailable' using errcode='PT404'; end if;

  -- Match the Admin order/parcel lock sequence and serialize membership, partner and rollout changes.
  select * into strict o from public.orders where id=parcel.order_id for update;
  perform 1 from public.core_lp2_settings where singleton and enabled for share;
  perform 1 from public.core_lp2_enrolled_partners where partner_id=partner for share;
  perform 1 from public.delivery_partners where id=partner and active and suspended_at is null for share;
  perform 1 from public.core_logistics_applications where user_id=actor and partner_id=partner and status='approved' for share;
  perform 1 from auth.users where id=actor and email_confirmed_at is not null for share;
  if public.core_lp2_partner() is distinct from partner then raise exception 'Operational access changed' using errcode='42501'; end if;

  select * into strict assignment from public.core_lp2_assignments where id=target for update;
  select * into strict parcel from public.shipments where id=assignment.shipment_id;
  if assignment.partner_id<>partner or assignment.superseded_at is not null
    or parcel.manual_status in ('cancelled','returned_to_origin') or o.status='cancelled'
    or not exists(select from public.core_packages p where p.id=parcel.package_id and p.voided_at is null)
    or not exists(select from public.core_manual_shipment_details m where m.shipment_id=parcel.id and m.partner_id=partner)
    then raise exception 'Assignment is no longer current' using errcode='PT409'; end if;
  body:=jsonb_build_object('version',version,'details',details);
  select * into prior from public.core_lp2_events where core_lp2_events.operation=core_lp2_act.operation;
  if found then
    if (prior.assignment_id,prior.actor,prior.action,prior.request) is distinct from (target,actor,action,body)
      then raise exception 'Operation reference already used' using errcode='PT409'; end if;
    return prior.new_state;
  end if;
  if assignment.revision<>version then raise exception 'Assignment changed. Refresh before continuing.' using errcode='PT409'; end if;
  if not public.core_order_dispatch_payment(o) or o.inventory_released_at is not null
    or not exists(select from public.core_package_items where package_id=parcel.package_id)
    or exists(select from public.core_package_items pi join public.order_items oi on oi.id=pi.item_id
      left join public.core_fulfilment_lines l on l.item_id=oi.id
      where pi.package_id=parcel.package_id and (oi.cancelled_at is not null or l.qc is distinct from 'passed'))
    then raise exception 'Verified payment and inspected packing are required'; end if;

  recorded_at:=clock_timestamp();
  before_state:=jsonb_build_object('response',assignment.response,'pickup',assignment.availability,
    'pickup_at',assignment.pickup_at,'acknowledged_at',assignment.pickup_acknowledged_at,'milestone',parcel.manual_status,'revision',assignment.revision);
  case action
    when 'accept','decline' then
      if assignment.response<>'new' or parcel.shipped_at is not null or o.status<>'packed'
        or (action='decline' and coalesce(length(note),0)<4) then raise exception 'A new pre-dispatch assignment and decline reason when applicable are required'; end if;
      assignment.response:=case when action='accept' then 'accepted' else 'declined' end;
      assignment.decline_reason:=case when action='decline' then note end;
    when 'available','delay' then
      pickup:=nullif(details->>'pickup_at','')::timestamptz;
      if assignment.response<>'accepted' or parcel.shipped_at is not null or o.status<>'packed'
        or assignment.pickup_acknowledged_at is not null or (action='available' and (pickup is null or pickup<=now()))
        or (pickup is not null and pickup<=now()) or (action='delay' and coalesce(length(note),0)<4)
        then raise exception 'An accepted parcel, future pickup window, or delay reason is required'; end if;
      assignment.availability:=case when action='available' then 'available' else 'delayed' end;
      assignment.pickup_at:=pickup;
    when 'acknowledge' then
      if assignment.response<>'accepted' or parcel.shipped_at is not null or o.status<>'packed'
        or parcel.manual_status<>'ready_for_handover' or assignment.pickup_acknowledged_at is not null
        then raise exception 'Pickup acknowledgement requires an accepted parcel ready for handover'; end if;
      assignment.pickup_acknowledged_at:=recorded_at;
    when 'picked_up','in_transit','out_for_delivery' then
      if assignment.response<>'accepted' or parcel.shipped_at is null
        or not ((parcel.manual_status='handed_over' and action in ('picked_up','in_transit'))
          or (parcel.manual_status='in_transit' and action='out_for_delivery'))
        or (action='picked_up' and exists(select from public.core_lp2_events e where e.assignment_id=target and e.action='picked_up'))
        then raise exception 'Physical handover and the next valid parcel milestone are required'; end if;
      message:=case action when 'picked_up' then 'Your parcel was picked up and is awaiting transit.'
        when 'in_transit' then 'Your parcel is in transit.' else 'Your parcel is out for delivery.' end;
    else raise exception 'Unknown assignment action';
  end case;
  insert into public.core_lp2_events(operation,assignment_id,actor,action,request,previous_state,public_message,occurred_at)
  values(operation,target,actor,action,body,before_state,message,recorded_at);
  if action in ('in_transit','out_for_delivery') then
    perform public.core_fulfilment_base_operation(o.id,operation,'shipment_status',
      jsonb_build_object('package_id',parcel.package_id,'status',action,'public_update',message));
    update public.core_manual_shipment_details set milestone=action,public_update=message,updated_by=actor,updated_at=recorded_at
    where shipment_id=parcel.id;
    parcel.manual_status:=action;
  elsif action='picked_up' then
    update public.core_manual_shipment_details set public_update=message,updated_by=actor,updated_at=recorded_at where shipment_id=parcel.id;
  end if;
  update public.core_lp2_assignments set response=assignment.response,decline_reason=assignment.decline_reason,
    availability=assignment.availability,pickup_at=assignment.pickup_at,pickup_acknowledged_at=assignment.pickup_acknowledged_at,
    revision=assignment.revision+1,updated_at=recorded_at where id=target;
  after_state:=jsonb_build_object('response',assignment.response,'pickup',assignment.availability,
    'pickup_at',assignment.pickup_at,'acknowledged_at',assignment.pickup_acknowledged_at,'milestone',parcel.manual_status,'revision',assignment.revision+1);
  update public.core_lp2_events set new_state=after_state where core_lp2_events.operation=core_lp2_act.operation;
  insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
  values(actor,'logistics.lp2_'||action,'shipments',parcel.id::text,before_state,after_state||jsonb_build_object('assignment_id',target));
  return after_state;
end
$$;

create function public.core_lp2_shipments(queue text default 'all',search text default '',page integer default 1,target uuid default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare partner uuid:=public.core_lp2_partner();
begin
  if partner is null then raise exception 'Active operational membership and MFA required' using errcode='42501'; end if;
  if queue not in ('all','new','accepted','declined','pickup','active','completed') or page not between 1 and 10000 or length(search)>120
    then raise exception 'Invalid shipment filter'; end if;
  return (with own as (
    select a.*,s.tracking_number,s.estimated_delivery_date,s.manual_status,s.shipped_at,s.package_id,
      m.pickup_location,m.delivery_city,m.delivery_pin,o.order_number,o.shipping_address,o.phone,
      p.package_type,p.grams,p.length_mm,p.width_mm,p.height_mm,
      a.superseded_at is null and m.partner_id=a.partner_id and p.voided_at is null
        and s.manual_status not in ('cancelled','returned_to_origin','delivered') and o.status<>'cancelled' is_current,
      m.partner_id=a.partner_id and p.voided_at is null
        and s.manual_status='delivered' and a.superseded_at is null is_delivered
    from public.core_lp2_assignments a join public.shipments s on s.id=a.shipment_id
    join public.core_manual_shipment_details m on m.shipment_id=s.id
    join public.core_packages p on p.id=s.package_id join public.orders o on o.id=s.order_id
    where a.partner_id=partner and (target is null or a.id=target)
    and (btrim(search)='' or strpos(lower(concat_ws(' ',s.tracking_number,o.order_number,m.delivery_city)),lower(btrim(search)))>0)
  ), filtered as materialized (
    select * from own where case queue
      when 'new' then is_current and response='new' and shipped_at is null
      when 'accepted' then is_current and response='accepted'
      when 'declined' then response='declined'
      when 'pickup' then is_current and response='accepted' and shipped_at is null
      when 'active' then is_current and shipped_at is not null
      when 'completed' then is_delivered or not is_current
      else true end
  ), visible as (
    select * from filtered order by assigned_at desc,id offset (page-1)*25 limit 25
  )
  select jsonb_build_object('count',(select count(*) from filtered),
    'rows',coalesce((select jsonb_agg(jsonb_build_object(
      'id',v.id,'tracking_number',v.tracking_number,'order_number',v.order_number,
      'status',case when v.superseded_at is not null then 'reassigned' else v.manual_status end,
      'response',v.response,'decline_reason',v.decline_reason,'revision',v.revision,'current',v.is_current,
      'availability',v.availability,'pickup_at',v.pickup_at,'pickup_acknowledged_at',v.pickup_acknowledged_at,
      'assigned_at',v.assigned_at,'updated_at',v.updated_at,'shipped_at',v.shipped_at,'estimated',v.estimated_delivery_date,
      'destination',case when v.is_current then concat_ws(' ',v.delivery_city,v.delivery_pin) else v.delivery_city end,
      'pickup_location',case when v.is_current and v.response<>'declined' then v.pickup_location end,
      'instructions',case when v.is_current and v.response<>'declined' then v.instructions end,
      'parcel',jsonb_build_object('type',v.package_type,'grams',v.grams,'length_mm',v.length_mm,'width_mm',v.width_mm,'height_mm',v.height_mm),
      'recipient',case when v.is_current and v.response='accepted' and v.shipped_at is not null
        and v.manual_status in ('handed_over','in_transit','out_for_delivery') then jsonb_strip_nulls(jsonb_build_object(
        'name',v.shipping_address->>'recipient_name','phone',coalesce(v.shipping_address->>'phone',v.phone),
        'line1',v.shipping_address->>'line1','line2',v.shipping_address->>'line2','city',v.shipping_address->>'city',
        'state',v.shipping_address->>'state','postal_code',v.shipping_address->>'postal_code')) end,
      'history',case when target is not null then (select coalesce(jsonb_agg(jsonb_build_object(
        'action',e.action,'at',e.occurred_at) order by e.occurred_at),'[]')
        from public.core_lp2_events e where e.assignment_id=v.id) end
    ) order by v.assigned_at desc,v.id) from visible v),'[]')));
end
$$;

create function public.core_lp2_admin_history(target uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if not public.core_can_manage_orders() then raise exception 'Warehouse MFA required' using errcode='42501'; end if;
  return coalesce((select jsonb_agg(to_jsonb(a)||jsonb_build_object('partner',p.name,
    'assigned_by',f.actor_id,'updates',(select coalesce(jsonb_agg(to_jsonb(e) order by e.occurred_at desc),'[]')
      from public.core_lp2_events e where e.assignment_id=a.id))
    order by a.assigned_at desc,a.id) from public.core_lp2_assignments a
    join public.delivery_partners p on p.id=a.partner_id
    left join public.core_fulfilment_events f on f.operation_id=a.source_operation
    where a.shipment_id=target),'[]');
end
$$;

alter function public.track_my_order(text) rename to core_lp2_tracking_base;
revoke all on function public.core_lp2_tracking_base(text) from public,anon,authenticated,service_role;
create function public.track_my_order(p_order_number text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare original jsonb;
begin
  original:=public.core_lp2_tracking_base(p_order_number);
  if jsonb_typeof(original->'platform_packages') is distinct from 'array' then return original; end if;
  return jsonb_set(original,'{platform_packages}',coalesce((
    select jsonb_agg(parcel.value||jsonb_build_object(
      'latest_update_source',case when exists(
        select from public.core_lp2_assignments a join public.core_lp2_events e on e.assignment_id=a.id
        where a.shipment_id=s.id and e.public_message is not null and e.occurred_at=m.updated_at) then 'partner' else 'staff' end,
      'timeline',coalesce((select jsonb_agg(t.update order by t.event_at,t.tie) from (
        select event.value||jsonb_build_object('source',case when exists(
          select from public.core_fulfilment_events fe join public.core_lp2_events pe on pe.operation=fe.operation_id
          where fe.order_id=s.order_id and fe.details->>'package_id'=s.package_id::text
            and fe.occurred_at=(event.value->>'recorded_at')::timestamptz and fe.details->>'status'=event.value->>'status'
        ) then 'partner' else 'staff' end) update,
        (event.value->>'recorded_at')::timestamptz event_at,event.position tie
        from jsonb_array_elements(parcel.value->'timeline') with ordinality event(value,position)
        union all
        select jsonb_build_object('status','picked_up','recorded_at',e.occurred_at,'message',e.public_message,'source','partner'),
          e.occurred_at,0
        from public.core_lp2_assignments a join public.core_lp2_events e on e.assignment_id=a.id
        where a.shipment_id=s.id and e.action='picked_up' and e.new_state is not null
      ) t),'[]')
    ) order by parcel.position)
    from jsonb_array_elements(original->'platform_packages') with ordinality parcel(value,position)
    left join public.shipments s on s.id=(parcel.value->>'id')::uuid
    left join public.core_manual_shipment_details m on m.shipment_id=s.id
  ),'[]'));
end
$$;

revoke all on function public.core_lp2_partner(),public.core_lp2_transit_authorized(uuid,uuid,text,jsonb),
  public.core_lp2_access(),public.core_lp2_act(uuid,uuid,text,integer,jsonb),public.core_lp2_shipments(text,text,integer,uuid),
  public.core_lp2_admin_history(uuid),public.track_my_order(text),public.core_fulfilment_operation(uuid,uuid,text,jsonb)
  from public,anon,authenticated,service_role;
grant execute on function public.core_lp2_access(),public.core_lp2_act(uuid,uuid,text,integer,jsonb),
  public.core_lp2_shipments(text,text,integer,uuid),public.core_lp2_admin_history(uuid),
  public.track_my_order(text),public.core_fulfilment_operation(uuid,uuid,text,jsonb) to authenticated;

alter function public.core_logistics_read(text,integer,text,text,uuid,text,date,date) rename to core_lp2_admin_queue_base;
revoke all on function public.core_lp2_admin_queue_base(text,integer,text,text,uuid,text,date,date)
  from public,anon,authenticated,service_role;
create function public.core_logistics_read(
  queue text default 'all', page integer default 1, search text default '', city text default '',
  partner uuid default null, milestone text default '', from_day date default null, to_day date default null, assignment text default ''
) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if not public.core_can_manage_orders() then raise exception 'Logistics access requires order permissions and MFA' using errcode='42501'; end if;
  if queue not in ('all','dispatch','exceptions','overview','couriers','reports') or page not between 1 and 100000
    or length(search)>160 or length(city)>100 or length(milestone)>60 or assignment not in ('','new','accepted','declined','delayed','acknowledged') or from_day>to_day then
    raise exception 'Invalid logistics filters';
  end if;
  return (with filtered as materialized (
    select q.*,a.response assignment_response,a.availability pickup_availability,a.pickup_acknowledged_at,
      a.updated_at assignment_updated_at
    from public.core_logistics_queue q
    left join public.core_lp2_assignments a on a.shipment_id=q.shipment_id and a.superseded_at is null
    where (from_day is null or q.activity_at >= (from_day::timestamp at time zone 'Asia/Kolkata'))
      and (to_day is null or q.activity_at < ((to_day+1)::timestamp at time zone 'Asia/Kolkata'))
      and (core_logistics_read.city='' or lower(q.city)=lower(btrim(core_logistics_read.city)))
      and (core_logistics_read.partner is null or q.partner_id=core_logistics_read.partner)
      and (core_logistics_read.milestone='' or q.milestone=core_logistics_read.milestone)
      and (search='' or strpos(lower(concat_ws(' ',q.order_number,q.customer,q.tracking_number,q.partner_reference)),lower(btrim(search)))>0)
      and (assignment='' or a.response=assignment
        or (assignment='delayed' and a.availability='delayed')
        or (assignment='acknowledged' and a.pickup_acknowledged_at is not null))
      and case queue
        when 'dispatch' then q.shipped_at is null and q.milestone in ('awaiting_packing','awaiting_assignment','created','ready_for_handover')
        when 'all' then q.shipment_id is not null
        when 'couriers' then q.shipment_id is not null and exists(select from public.delivery_partners d where d.id=q.partner_id and d.partner_kind='courier')
        when 'exceptions' then q.open_exception or q.milestone in ('delivery_delayed','delivery_failed','delivery_exception','returned_to_origin','returned_to_warehouse')
        else true end
  ), visible as (
    select * from filtered where queue<>'overview'
    order by activity_at desc,order_id,package_id,shipment_id offset (page-1)*50 limit 50
  ), metrics as (
    select count(shipment_id) shipments,
      count(*) filter(where fm.milestone='awaiting_packing') awaiting_packing,
      count(*) filter(where fm.milestone='awaiting_assignment') awaiting_assignment,
      count(*) filter(where shipped_at is null and fm.milestone in ('awaiting_packing','awaiting_assignment','created','ready_for_handover')) pending_dispatch,
      count(*) filter(where fm.milestone='ready_for_handover') ready_for_handover,
      count(*) filter(where fm.milestone='in_transit') in_transit,
      count(*) filter(where fm.milestone='out_for_delivery') out_for_delivery,
      count(*) filter(where fm.milestone='delivered') delivered,
      count(*) filter(where fm.milestone='delivery_delayed') delayed,
      count(*) filter(where fm.milestone in ('delivery_failed','delivery_exception')) failed,
      count(*) filter(where fm.milestone in ('returned_to_origin','returned_to_warehouse')) returned,
      coalesce(sum(coalesce(charge_paise,0)::bigint+coalesce(packaging_paise,0)) filter(where shipped_at is not null),0) expense_paise
    from filtered fm
  )
  select jsonb_build_object('count',(select count(*) from filtered),
    'rows',coalesce((select jsonb_agg(to_jsonb(visible) order by activity_at desc,order_id,package_id,shipment_id) from visible),'[]'),
    'metrics',(select to_jsonb(metrics) from metrics),
    'active_partners',(select count(*) from public.delivery_partners d where d.active),
    'partners',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'name',name) order by name,id),'[]') from public.delivery_partners),
    'cities',(select coalesce(jsonb_agg(cities.city order by cities.city),'[]') from (select distinct q.city from public.core_logistics_queue q where q.city is not null) cities),
    'charts',case when queue='overview' then jsonb_build_object(
      'city',(select jsonb_object_agg(label,n) from (select f.city label,count(*) n from filtered f where shipment_id is not null and f.city is not null group by f.city) a),
      'status',(select jsonb_object_agg(filtered.milestone,n) from (select f.milestone,count(*) n from filtered f where shipment_id is not null group by f.milestone) filtered),
      'day',(select jsonb_object_agg(label,n) from (select (activity_at at time zone 'Asia/Kolkata')::date label,count(*) n from filtered where shipment_id is not null group by 1 order by 1 desc limit 31) a),
      'month',(select jsonb_object_agg(label,n) from (select to_char(activity_at at time zone 'Asia/Kolkata','YYYY-MM') label,count(*) n from filtered where shipment_id is not null group by 1 order by 1 desc limit 24) a),
      'expenses',(select jsonb_object_agg(label,paise) from (select to_char(activity_at at time zone 'Asia/Kolkata','YYYY-MM') label,sum(coalesce(charge_paise,0)::bigint+coalesce(packaging_paise,0)) paise from filtered where shipped_at is not null group by 1 order by 1 desc limit 24) a),
      'partners',(select coalesce(jsonb_agg(to_jsonb(a) order by total desc,name),'[]') from (
        select f.partner_id,coalesce(max(f.partner),'Unassigned') name,count(*) total,
          count(*) filter(where f.milestone='delivered') delivered,
          count(*) filter(where f.milestone in ('delivery_failed','delivery_exception','returned_to_origin','returned_to_warehouse')) unsuccessful
        from filtered f where f.shipment_id is not null group by f.partner_id) a)
    ) end));
end
$$;

revoke all on function public.core_logistics_read(text,integer,text,text,uuid,text,date,date,text)
  from public,anon,authenticated,service_role;
grant execute on function public.core_logistics_read(text,integer,text,text,uuid,text,date,date,text) to authenticated;
commit;
