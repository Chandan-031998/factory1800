begin;

alter table public.core_logistics_settlements add column approved_at timestamptz;
update public.core_logistics_settlements b set approved_at=coalesce((
  select min(a.created_at) from public.audit_logs a where a.table_name='core_logistics_settlements'
    and a.record_id=b.id::text and a.action='logistics.settlement_status' and a.new_data->>'status' in ('approved','paid')
),b.created_at) where b.status in ('approved','partially_paid','paid');
alter table public.core_logistics_settlement_payments add column method text not null default 'bank_reference'
  check(method in ('bank_reference','bank_transfer','upi','cheque','other'));
create index core_lp4_settlements_partner on public.core_logistics_settlements(partner_id,period_to desc,id);
create index core_lp4_payments_time on public.core_logistics_settlement_payments(settlement_id,recorded_at desc,id);

create function public.core_lp4_stamp_approval() returns trigger
language plpgsql set search_path='' as $$
begin
  if old.approved_at is null and new.status in ('approved','partially_paid','paid') then new.approved_at:=clock_timestamp(); end if;
  return new;
end
$$;
create trigger core_lp4_stamp_approval before update of status on public.core_logistics_settlements
for each row execute function public.core_lp4_stamp_approval();

-- Record the method as metadata on the payment created by the existing authorized finance RPC.
alter function public.core_logistics_finance(text,jsonb) rename to core_lp4_finance_base;
revoke all on function public.core_lp4_finance_base(text,jsonb) from public,anon,authenticated,service_role;
create function public.core_logistics_finance(action text default 'read',details jsonb default '{}') returns jsonb
language plpgsql security definer set search_path='' as $$
declare target uuid; ref text; method_value text; prior_method text; result jsonb;
begin
  if auth.uid() is null or not public.is_administrator() or coalesce(auth.jwt()->>'aal','')<>'aal2' then
    raise exception 'Finance authorization and MFA required' using errcode='42501';
  end if;
  if action='payment' and details ? 'method' then
    method_value:=details->>'method';
    if method_value is null or method_value not in ('bank_reference','bank_transfer','upi','cheque','other') then
      raise exception 'Select a recorded payment method';
    end if;
    target:=(details->>'id')::uuid;
    ref:=upper(btrim(details->>'bank_reference'));
    perform 1 from public.core_logistics_settlements where id=target for update;
    select p.method into prior_method from public.core_logistics_settlement_payments p where p.settlement_id=target and p.bank_reference=ref;
    if found and prior_method<>method_value then raise exception 'Payment reference already uses a different method' using errcode='PT409'; end if;
    result:=public.core_lp4_finance_base(action,details);
    if prior_method is null then
      update public.core_logistics_settlement_payments set method=method_value where settlement_id=target and bank_reference=ref;
    end if;
    return result;
  end if;
  return public.core_lp4_finance_base(action,details);
end
$$;

create view public.core_lp4_statements as
select b.id,b.partner_id,b.reference,b.period_from,b.period_to,b.cycle,b.status,b.created_at,b.approved_at,
  coalesce(f.amount,0) forward_paise,coalesce(r.amount,0) reverse_paise,
  case when b.approved_at is not null then b.adjustment_paise end adjustment_paise,
  case when b.approved_at is not null then amounts.total end approved_paise,
  case when b.approved_at is null then amounts.total end proposed_paise,
  coalesce(p.amount,0) paid_paise,
  case when b.approved_at is not null then amounts.total-coalesce(p.amount,0) end outstanding_paise
from public.core_logistics_settlements b
cross join lateral (select public.core_logistics_settlement_amount(b.id)+b.adjustment_paise total) amounts
cross join lateral (select sum(l.amount_paise) amount from public.core_logistics_settlement_lines l where l.settlement_id=b.id) f
cross join lateral (select sum(l.amount_paise) amount from public.core_logistics_settlement_reverse_lines l where l.settlement_id=b.id) r
cross join lateral (select sum(l.amount_paise) amount from public.core_logistics_settlement_payments l where l.settlement_id=b.id) p;

create view public.core_lp4_transactions as
select p.id,b.partner_id,b.id statement_id,b.reference statement_reference,p.recorded_at,p.amount_paise,p.method,
  '•••• '||right(p.bank_reference,least(4,greatest(length(p.bank_reference)-2,0))) payment_reference,'recorded'::text status
from public.core_logistics_settlement_payments p join public.core_logistics_settlements b on b.id=p.settlement_id
where b.approved_at is not null;

-- Only terminal physical outcomes contribute to the delivery success denominator.
create view public.core_lp4_outcomes as
select s.id,m.partner_id,s.tracking_number,o.order_number,
  case when s.delivered_at is not null then 'delivered' else 'returned_to_origin' end status,
  coalesce(s.delivered_at,rto.received_at) event_at,
  case when s.shipped_at is not null and s.delivered_at>=s.shipped_at
    then extract(epoch from s.delivered_at-s.shipped_at)::bigint end delivery_seconds
from public.shipments s join public.core_manual_shipment_details m on m.shipment_id=s.id
join public.orders o on o.id=s.order_id
join public.core_packages cp on cp.id=s.package_id and cp.voided_at is null
left join lateral (
  select max(e.occurred_at) received_at from public.core_fulfilment_events e where e.order_id=s.order_id
    and e.action='shipment_status' and e.details->>'package_id'=s.package_id::text and e.details->>'status' in ('returned_to_warehouse','returned_to_origin')
) rto on s.manual_status='returned_to_origin' and s.delivered_at is null
where (s.delivered_at is not null or rto.received_at is not null)
  and not exists(select from public.core_shipment_provider_records sp where sp.shipment_id=s.id);

create view public.core_lp4_report_rows as
select a.partner_id,'shipment_history'::text report,a.id,a.assigned_at event_at,s.tracking_number reference,o.order_number,
  case when a.superseded_at is not null then 'reassigned' when o.status='cancelled' then 'cancelled'
    else coalesce(s.manual_status,a.response) end status,
  jsonb_build_object('response',a.response,'estimated_paise',case when a.superseded_at is null and m.partner_id=a.partner_id
    and s.delivered_at is null and o.status<>'cancelled' and cp.voided_at is null and s.manual_status not in ('cancelled','returned_to_origin') then m.charge_paise end) detail
from public.core_lp2_assignments a join public.shipments s on s.id=a.shipment_id join public.orders o on o.id=s.order_id
join public.core_packages cp on cp.id=s.package_id join public.core_manual_shipment_details m on m.shipment_id=s.id
union all
select o.partner_id,k.report,o.id,o.event_at,o.tracking_number,o.order_number,o.status,
  jsonb_build_object('delivery_seconds',o.delivery_seconds)
from public.core_lp4_outcomes o cross join lateral (
  values('delivery_performance'),(case when o.status='delivered' then 'completed_deliveries' else 'return_to_origin' end)
) k(report)
union all
select a.partner_id,'delivery_exceptions',e.operation,coalesce((e.new_state#>>'{details,attempted_at}')::timestamptz,e.occurred_at),
  s.tracking_number,o.order_number,case when (e.new_state->>'attempt')::integer=c.attempt then c.status else 'reattempted' end,
  jsonb_build_object('reason',e.new_state#>>'{details,reason}','attempt',(e.new_state->>'attempt')::integer)
from public.core_lp3_events e join public.core_lp3_cases c on c.id=e.case_id and c.kind='exception'
join public.core_lp2_assignments a on a.id=c.assignment_id join public.shipments s on s.id=a.shipment_id join public.orders o on o.id=s.order_id
where e.action='report'
union all
select m.partner_id,'delivery_exceptions',x.id,x.created_at,s.tracking_number,o.order_number,
  case when x.resolved_at is null then 'open' else 'resolved' end,jsonb_build_object('reason',x.reason)
from public.core_logistics_exceptions x join public.shipments s on s.id=x.shipment_id
join public.core_manual_shipment_details m on m.shipment_id=s.id join public.orders o on o.id=s.order_id
where s.shipped_at is not null and x.created_at>=s.shipped_at
  and not exists(select from public.core_lp3_events e where e.action='report' and e.new_state->>'exception_id'=x.id::text)
union all
select a.partner_id,'reattempts',e.operation,e.occurred_at,s.tracking_number,o.order_number,'reattempt',
  jsonb_build_object('retry_on',e.new_state#>>'{details,retry_on}','previous_attempt',(e.new_state->>'attempt')::integer)
from public.core_lp3_events e join public.core_lp3_cases c on c.id=e.case_id
join public.core_lp2_assignments a on a.id=c.assignment_id join public.shipments s on s.id=a.shipment_id join public.orders o on o.id=s.order_id
where e.action='reattempt'
union all
select c.partner_id,'reverse_pickup',c.id,c.created_at,c.details->>'tracking_number',o.order_number,
  case when c.superseded_at is not null then 'reassigned' when r.status='cancelled' then 'cancelled' else c.status end,
  jsonb_build_object('scheduled_at',c.details->>'scheduled_at')
from public.core_lp3_cases c join public.return_requests r on r.id=c.return_id join public.orders o on o.id=r.order_id
where c.kind='reverse'
union all
select b.partner_id,'settlement_history',b.id,b.created_at,b.reference,null,b.status,
  to_jsonb(b)-array['id','partner_id','created_at','status','reference']
from public.core_lp4_statements b
union all
select p.partner_id,'recorded_payments',p.id,p.recorded_at,p.statement_reference,null,p.status,
  jsonb_build_object('amount_paise',p.amount_paise,'method',p.method,'payment_reference',p.payment_reference,'statement_id',p.statement_id)
from public.core_lp4_transactions p
union all
select p.partner_id,'eligible_charges',p.shipment_id,p.payable_date::timestamp at time zone 'Asia/Kolkata',
  p.tracking_number,p.order_number,'eligible_unapproved',jsonb_build_object('charge_kind','forward','amount_paise',p.amount_paise)
from public.core_logistics_payable p where p.payable_date is not null and p.amount_paise is not null
  and not exists(select from public.core_logistics_settlement_lines l where l.shipment_id=p.shipment_id)
union all
select p.partner_id,'eligible_charges',p.return_id,p.payable_date::timestamp at time zone 'Asia/Kolkata',
  p.tracking_number,p.order_number,'eligible_unapproved',jsonb_build_object('charge_kind','reverse','amount_paise',p.amount_paise)
from public.core_logistics_reverse_payable p where p.payable_date is not null
  and not exists(select from public.core_logistics_settlement_reverse_lines l where l.return_id=p.return_id);
revoke all on public.core_lp4_statements,public.core_lp4_transactions,public.core_lp4_outcomes,public.core_lp4_report_rows
  from public,anon,authenticated,service_role;

create function public.core_lp4_partner_required() returns uuid
language plpgsql stable security definer set search_path='' as $$
declare partner uuid:=public.core_lp2_partner();
begin
  if partner is null then raise exception 'Active operational membership and MFA required' using errcode='42501'; end if;
  return partner;
end
$$;

create function public.core_lp4_date_valid(from_day date,to_day date) returns boolean
language sql immutable set search_path='' as $$
  select (from_day is null or isfinite(from_day)) and (to_day is null or isfinite(to_day))
    and (from_day is null or to_day is null or (from_day<=to_day))
$$;

create function public.core_lp4_report(report text,page integer default 1,from_day date default null,
  to_day date default null,status text default '',search text default '',target uuid default null) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare partner uuid:=public.core_lp4_partner_required();
begin
  if report is null or report not in ('shipment_history','completed_deliveries','delivery_performance','delivery_exceptions',
      'reattempts','return_to_origin','reverse_pickup','settlement_history','recorded_payments','eligible_charges')
    or page is null or page<1 or length(status)>40 or length(search)>160
    or not public.core_lp4_date_valid(from_day,to_day) then raise exception 'Invalid report filters'; end if;
  return (with filtered as materialized (
    select r.id,r.event_at,r.reference,r.order_number,r.status,r.detail from public.core_lp4_report_rows r
    where r.partner_id=partner and r.report=core_lp4_report.report and (target is null or r.id=target)
      and (from_day is null or r.event_at >= (from_day::timestamp at time zone 'Asia/Kolkata'))
      and (to_day is null or r.event_at < ((to_day+1)::timestamp at time zone 'Asia/Kolkata'))
      and (coalesce(core_lp4_report.status,'')='' or r.status=core_lp4_report.status)
      and (coalesce(btrim(search),'')='' or strpos(lower(concat_ws(' ',r.reference,r.order_number,r.detail->>'payment_reference')),lower(btrim(search)))>0)
  ), visible as (
    select * from filtered order by event_at desc,id offset (page::bigint-1)*25 limit 25
  ), charts as (
    select case when report in ('shipment_history','delivery_performance','settlement_history','recorded_payments') then
      coalesce((select jsonb_agg(to_jsonb(g) order by g.bucket) from (
        select case when from_day is not null and to_day is not null and to_day-from_day<=45
          then to_char(event_at at time zone 'Asia/Kolkata','YYYY-MM-DD')
          else to_char(event_at at time zone 'Asia/Kolkata','YYYY-MM') end bucket,
          count(*) records,
          count(*) filter(where f.status='delivered') delivered,
          count(*) filter(where f.status='returned_to_origin') returned,
          coalesce(sum((detail->>'approved_paise')::bigint),0) approved_paise,
          coalesce(sum((detail->>'amount_paise')::bigint),0) paid_paise
        from filtered f group by 1
      ) g),'[]') else '[]'::jsonb end points
  )
  select jsonb_build_object('count',(select count(*) from filtered),'rows',
    coalesce((select jsonb_agg(to_jsonb(v) order by v.event_at desc,v.id) from visible v),'[]'),
    'chart',(select points from charts),'metrics',case when report='delivery_performance' then
      (select jsonb_build_object('delivered',count(*) filter(where f.status='delivered'),
        'returned',count(*) filter(where f.status='returned_to_origin'),
        'average_delivery_seconds',round(avg((detail->>'delivery_seconds')::bigint)),
        'timed_deliveries',count(detail->>'delivery_seconds')) from filtered f) end));
end
$$;

create function public.core_lp4_statement(target uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare partner uuid:=public.core_lp4_partner_required(); statement jsonb;
begin
  select to_jsonb(s)-'partner_id' into statement from public.core_lp4_statements s where s.id=target and s.partner_id=partner;
  if not found then raise exception 'Settlement unavailable' using errcode='PT404'; end if;
  return statement||jsonb_build_object('lines',coalesce((select jsonb_agg(to_jsonb(l) order by l.kind,l.reference,l.id) from (
    select 'forward'::text kind,s.tracking_number reference,l.shipment_id id,l.amount_paise
      from public.core_logistics_settlement_lines l join public.shipments s on s.id=l.shipment_id where l.settlement_id=target
    union all
    select 'reverse',r.reverse_tracking_reference,l.return_id,l.amount_paise
      from public.core_logistics_settlement_reverse_lines l join public.return_requests r on r.id=l.return_id where l.settlement_id=target
  ) l),'[]'));
end
$$;

create function public.core_lp4_dashboard(from_day date,to_day date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare partner uuid:=public.core_lp4_partner_required();
  start_at timestamptz; end_at timestamptz;
begin
  if from_day is null or to_day is null or not public.core_lp4_date_valid(from_day,to_day) then raise exception 'Choose a valid date range'; end if;
  start_at:=from_day::timestamp at time zone 'Asia/Kolkata';
  end_at:=(to_day+1)::timestamp at time zone 'Asia/Kolkata';
  return (with operational as (
    select a.response,a.superseded_at,s.shipped_at,s.manual_status,p.voided_at,
      a.partner_id=m.partner_id and o.status<>'cancelled' active_assignment
    from public.core_lp2_assignments a join public.shipments s on s.id=a.shipment_id join public.orders o on o.id=s.order_id
    join public.core_packages p on p.id=s.package_id join public.core_manual_shipment_details m on m.shipment_id=s.id
    where a.partner_id=partner and a.assigned_at>=start_at and a.assigned_at<end_at
  ), assignment_metrics as (
    select count(*) assigned,
      count(*) filter(where response='new' and superseded_at is null and shipped_at is null and voided_at is null
        and active_assignment and manual_status in ('created','ready_for_handover')) awaiting_acceptance,
      count(*) filter(where response='accepted' and superseded_at is null and shipped_at is null and voided_at is null
        and active_assignment and manual_status in ('created','ready_for_handover')) pending_pickups
    from operational
  ), active as (
    select count(*) active_deliveries from public.shipments s join public.core_manual_shipment_details m on m.shipment_id=s.id
    join public.core_packages p on p.id=s.package_id and p.voided_at is null join public.orders o on o.id=s.order_id
    where o.status<>'cancelled' and m.partner_id=partner and s.shipped_at>=start_at and s.shipped_at<end_at and s.delivered_at is null
      and s.manual_status in ('handed_over','in_transit','out_for_delivery','delivery_exception')
      and not exists(select from public.core_shipment_provider_records sp where sp.shipment_id=s.id)
  ), activity as (
    select count(*) filter(where r.report='completed_deliveries') completed,
      count(*) filter(where r.report='return_to_origin') returned,
      count(*) filter(where r.report='delivery_exceptions') exceptions,
      count(*) filter(where r.report='reverse_pickup' and r.status not in ('cancelled','reassigned')) reverse_pickups
    from public.core_lp4_report_rows r where r.partner_id=partner and r.event_at>=start_at and r.event_at<end_at
  ), approved as (
    select coalesce(sum(b.approved_paise),0) approved_paise,coalesce(sum(b.outstanding_paise),0) outstanding_paise
    from public.core_lp4_statements b where b.partner_id=partner and b.approved_at>=start_at and b.approved_at<end_at
  ), payments as (
    select coalesce(sum(p.amount_paise),0) paid_paise from public.core_lp4_transactions p
    where p.partner_id=partner and p.recorded_at>=start_at and p.recorded_at<end_at
  )
  select to_jsonb(a)||to_jsonb(b)||to_jsonb(c)||to_jsonb(d)||to_jsonb(e)
    from assignment_metrics a cross join active b cross join activity c cross join approved d cross join payments e);
end
$$;

create function public.core_lp4_admin_performance(from_day date default null,to_day date default null,partner uuid default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if not public.core_can_manage_orders() then raise exception 'Warehouse MFA required' using errcode='42501'; end if;
  if not public.core_lp4_date_valid(from_day,to_day) then raise exception 'Choose a valid date range'; end if;
  return coalesce((select jsonb_agg(to_jsonb(p) order by p.partner) from (
    select d.name partner,count(*) filter(where o.status='delivered') delivered,count(*) filter(where o.status='returned_to_origin') returned,
      round(avg(o.delivery_seconds)) average_delivery_seconds,count(o.delivery_seconds) timed_deliveries
    from public.core_lp4_outcomes o join public.delivery_partners d on d.id=o.partner_id
    where (core_lp4_admin_performance.partner is null or o.partner_id=core_lp4_admin_performance.partner)
      and (from_day is null or o.event_at >= (from_day::timestamp at time zone 'Asia/Kolkata'))
      and (to_day is null or o.event_at < ((to_day+1)::timestamp at time zone 'Asia/Kolkata'))
    group by d.id,d.name
  ) p),'[]');
end
$$;

create table public.core_lp4_notifications (
  id uuid primary key default gen_random_uuid(),
  partner_id uuid not null references public.delivery_partners(id),
  event_key text not null,
  category text not null check(category in ('assignment','pickup','proof','exception','reverse','finance')),
  title text not null,
  body text not null,
  route text not null check(route in ('shipments','pickups','proof','delivery-exceptions','reverse-pickups','settlements','transactions')),
  subject uuid not null,
  occurred_at timestamptz not null default clock_timestamp(),
  unique(partner_id,event_key)
);
create index core_lp4_notifications_partner on public.core_lp4_notifications(partner_id,occurred_at desc,id);
create table public.core_lp4_notification_reads (
  notification_id uuid not null references public.core_lp4_notifications(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  read_at timestamptz not null default clock_timestamp(),
  primary key(notification_id,user_id)
);
alter table public.core_lp4_notifications enable row level security;
alter table public.core_lp4_notification_reads enable row level security;
revoke all on public.core_lp4_notifications,public.core_lp4_notification_reads from public,anon,authenticated,service_role;

create function public.core_lp4_notify(partner uuid,event_key text,category text,title text,body text,route text,subject uuid)
returns void language sql security definer set search_path='' as $$
  insert into public.core_lp4_notifications(partner_id,event_key,category,title,body,route,subject)
  select partner,event_key,category,title,body,route,subject from public.core_lp2_enrolled_partners where partner_id=partner
  on conflict do nothing
$$;

create function public.core_lp4_notify_assigned() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if tg_op='INSERT' then
    perform public.core_lp4_notify(new.partner_id,new.id||':assigned','assignment','New shipment assignment',
      'Open the parcel to review the assignment.','shipments',new.id);
  elsif old.superseded_at is null and new.superseded_at is not null then
    perform public.core_lp4_notify(new.partner_id,new.id||':withdrawn','assignment','Shipment assignment withdrawn',
      'This parcel is no longer assigned to your team.','shipments',new.id);
  elsif (old.pickup_at,old.availability) is distinct from (new.pickup_at,new.availability) then
    perform public.core_lp4_notify(new.partner_id,new.id||':pickup:'||new.revision,'pickup','Pickup coordination changed',
      'Open the parcel for the latest pickup information.','pickups',new.id);
  end if;
  return new;
end
$$;
create trigger core_lp4_notify_assigned after insert or update of superseded_at,pickup_at,availability
on public.core_lp2_assignments for each row execute function public.core_lp4_notify_assigned();

create function public.core_lp4_notify_pickup() returns trigger
language plpgsql security definer set search_path='' as $$
declare a public.core_lp2_assignments;
begin
  select * into a from public.core_lp2_assignments where shipment_id=new.shipment_id and superseded_at is null;
  if a.id is not null and (tg_op='INSERT' and new.pickup_at is not null
    or tg_op='UPDATE' and old.pickup_at is distinct from new.pickup_at) then
    perform public.core_lp4_notify(a.partner_id,a.id||':staff-pickup:'||txid_current(),'pickup','Warehouse pickup schedule changed',
      'Review the latest warehouse pickup schedule in the parcel.','pickups',a.id);
  end if;
  return new;
end
$$;
create trigger core_lp4_notify_pickup after insert or update of pickup_at on public.core_logistics_parcel_costs
for each row execute function public.core_lp4_notify_pickup();

create function public.core_lp4_notify_shipment_status() returns trigger
language plpgsql security definer set search_path='' as $$
declare a public.core_lp2_assignments;
begin
  if new.manual_status='cancelled' and old.manual_status is distinct from new.manual_status then
    select * into a from public.core_lp2_assignments where shipment_id=new.id and superseded_at is null;
    if a.id is not null then
      perform public.core_lp4_notify(a.partner_id,a.id||':withdrawn','assignment','Shipment assignment withdrawn',
        'This parcel is no longer available.','shipments',a.id);
    end if;
  end if;
  return new;
end
$$;
create trigger core_lp4_notify_shipment_status after update of manual_status on public.shipments
for each row execute function public.core_lp4_notify_shipment_status();

create function public.core_lp4_notify_order_cancelled() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if new.status='cancelled' and old.status is distinct from new.status then
    perform public.core_lp4_notify(a.partner_id,a.id||':withdrawn','assignment','Shipment assignment withdrawn',
      'This parcel is no longer available.','shipments',a.id)
    from public.core_lp2_assignments a join public.shipments s on s.id=a.shipment_id
    where s.order_id=new.id and a.superseded_at is null;
  end if;
  return new;
end
$$;
create trigger core_lp4_notify_order_cancelled after update of status on public.orders
for each row execute function public.core_lp4_notify_order_cancelled();
revoke all on function public.core_lp4_notify_order_cancelled() from public,anon,authenticated,service_role;

create function public.core_lp4_notify_case() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if new.kind='reverse' then
    if tg_op='INSERT' then
      perform public.core_lp4_notify(new.partner_id,new.id||':assigned','reverse','New reverse pickup assignment',
        'Review the approved pickup in Returns & Reverse Pickup.','reverse-pickups',new.id);
    elsif old.superseded_at is null and new.superseded_at is not null then
      perform public.core_lp4_notify(new.partner_id,new.id||':withdrawn','reverse','Reverse pickup assignment withdrawn',
        'This pickup is no longer assigned to your team.','reverse-pickups',new.id);
    elsif old.details->'pickup_at' is distinct from new.details->'pickup_at' then
      perform public.core_lp4_notify(new.partner_id,new.id||':pickup:'||new.revision,'pickup','Reverse pickup schedule changed',
        'Review the updated pickup time.','reverse-pickups',new.id);
    end if;
  end if;
  return new;
end
$$;
create trigger core_lp4_notify_case after insert or update of superseded_at,details on public.core_lp3_cases
for each row execute function public.core_lp4_notify_case();

create function public.core_lp4_notify_return_cancelled() returns trigger
language plpgsql security definer set search_path='' as $$
declare c public.core_lp3_cases;
begin
  if new.status='cancelled' and old.status is distinct from new.status then
    select * into c from public.core_lp3_cases where return_id=new.id and superseded_at is null;
    if c.id is not null then
      perform public.core_lp4_notify(c.partner_id,c.id||':withdrawn','reverse','Reverse pickup assignment withdrawn',
        'This pickup is no longer available.','reverse-pickups',c.id);
    end if;
  end if;
  return new;
end
$$;
create trigger core_lp4_notify_return_cancelled after update of status on public.return_requests
for each row execute function public.core_lp4_notify_return_cancelled();
revoke all on function public.core_lp4_notify_return_cancelled() from public,anon,authenticated,service_role;

create function public.core_lp4_notify_review() returns trigger
language plpgsql security definer set search_path='' as $$
declare c public.core_lp3_cases; title text;
begin
  if new.action in ('approve','reject','correction','investigate','reattempt','rto_authorize','rto_receive') then
    select * into strict c from public.core_lp3_cases where id=new.case_id;
    title:=case new.action when 'approve' then 'Delivery proof approved' when 'reject' then 'Delivery proof rejected'
      when 'correction' then 'Delivery proof needs correction' when 'investigate' then 'Delivery exception under investigation'
      when 'reattempt' then 'Delivery reattempt approved' when 'rto_authorize' then 'Return to origin authorized'
      when 'rto_receive' then 'Warehouse receipt verified' end;
    perform public.core_lp4_notify(c.partner_id,'review:'||new.operation,c.kind,title,
      'Open the record for the decision and next steps.',
      case c.kind when 'proof' then 'proof' else 'delivery-exceptions' end,c.assignment_id);
  end if;
  return new;
end
$$;
create trigger core_lp4_notify_review after insert on public.core_lp3_events
for each row execute function public.core_lp4_notify_review();

create function public.core_lp4_notify_approval() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if old.approved_at is null and new.approved_at is not null then
    perform public.core_lp4_notify(new.partner_id,new.id||':approved','finance','Settlement statement approved',
      'Your approved statement is available in Settlements.','settlements',new.id);
  end if;
  return new;
end
$$;
create trigger core_lp4_notify_approval after update of status on public.core_logistics_settlements
for each row execute function public.core_lp4_notify_approval();

create function public.core_lp4_notify_payment() returns trigger
language plpgsql security definer set search_path='' as $$
declare partner uuid;
begin
  select partner_id into partner from public.core_logistics_settlements where id=new.settlement_id and approved_at is not null;
  if partner is not null then
    perform public.core_lp4_notify(partner,new.id||':payment','finance','Settlement payment recorded',
      'View the recorded payment in Transactions.','transactions',new.id);
  end if;
  return new;
end
$$;
create trigger core_lp4_notify_payment after insert on public.core_logistics_settlement_payments
for each row execute function public.core_lp4_notify_payment();

create function public.core_lp4_pickup_reminders(partner uuid) returns void
language sql security definer set search_path='' as $$
  insert into public.core_lp4_notifications(partner_id,event_key,category,title,body,route,subject)
  select partner,id||':upcoming:'||extract(epoch from scheduled)::text,'pickup','Pickup due within 24 hours',
    'Review the confirmed schedule before collection.',route,id
  from (
    select a.id,coalesce(cost.pickup_at,a.pickup_at) scheduled,'pickups'::text route
    from public.core_lp2_assignments a join public.shipments s on s.id=a.shipment_id
    join public.core_manual_shipment_details m on m.shipment_id=s.id and m.partner_id=a.partner_id
    join public.core_packages p on p.id=s.package_id and p.voided_at is null
    join public.orders o on o.id=s.order_id and o.status<>'cancelled'
    left join public.core_logistics_parcel_costs cost on cost.shipment_id=s.id
    where a.partner_id=partner and a.response='accepted' and a.superseded_at is null and a.pickup_acknowledged_at is null
      and s.shipped_at is null and s.manual_status in ('created','ready_for_handover')
    union all
    select c.id,coalesce(c.details->>'pickup_at',c.details->>'scheduled_at')::timestamptz,'reverse-pickups'
    from public.core_lp3_cases c join public.return_requests r on r.id=c.return_id
    where c.partner_id=partner and c.kind='reverse' and c.superseded_at is null
      and c.status in ('assigned','accepted','available') and r.status='approved'
  ) eligible where scheduled>now() and scheduled<=now()+interval '24 hours'
  on conflict do nothing
$$;

create function public.core_lp4_inbox(page integer default 1,unread_only boolean default false) returns jsonb
language plpgsql security definer set search_path='' as $$
declare partner uuid:=public.core_lp4_partner_required(); actor uuid:=auth.uid();
begin
  if page is null or page<1 then raise exception 'Invalid inbox page'; end if;
  perform public.core_lp3_lock_partner(partner);
  perform public.core_lp4_pickup_reminders(partner);
  return (with own as materialized (
    select n.id,n.category,n.title,n.body,n.route,n.subject,n.occurred_at,r.read_at
    from public.core_lp4_notifications n left join public.core_lp4_notification_reads r
      on r.notification_id=n.id and r.user_id=actor where n.partner_id=partner
  ), visible as (
    select * from own where not coalesce(unread_only,false) or read_at is null
    order by occurred_at desc,id offset (page::bigint-1)*25 limit 25
  )
  select jsonb_build_object('unread',(select count(*) from own where read_at is null),
    'count',(select count(*) from own where not coalesce(unread_only,false) or read_at is null),
    'rows',coalesce((select jsonb_agg(to_jsonb(v) order by v.occurred_at desc,v.id) from visible v),'[]')));
end
$$;

create function public.core_lp4_mark_notification(target uuid,is_read boolean default true) returns void
language plpgsql security definer set search_path='' as $$
declare partner uuid:=public.core_lp4_partner_required();
begin
  perform public.core_lp3_lock_partner(partner);
  if not exists(select from public.core_lp4_notifications n where n.id=target and n.partner_id=partner) then
    raise exception 'Notification unavailable' using errcode='PT404';
  end if;
  if coalesce(is_read,true) then
    insert into public.core_lp4_notification_reads(notification_id,user_id) values(target,auth.uid()) on conflict do nothing;
  else
    delete from public.core_lp4_notification_reads where notification_id=target and user_id=auth.uid();
  end if;
end
$$;

-- Include only the authorized parcel's warehouse pickup schedule in the established portal projection.
alter function public.core_lp2_shipments(text,text,integer,uuid) rename to core_lp4_shipments_base;
revoke all on function public.core_lp4_shipments_base(text,text,integer,uuid) from public,anon,authenticated,service_role;
create function public.core_lp2_shipments(queue text default 'all',search text default '',page integer default 1,target uuid default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare original jsonb:=public.core_lp4_shipments_base(queue,search,page,target);
begin
  return jsonb_set(original,'{rows}',coalesce((
    select jsonb_agg(v.row||jsonb_build_object('warehouse_pickup_at',cost.pickup_at) order by v.position)
    from jsonb_array_elements(original->'rows') with ordinality v(row,position)
    left join public.core_lp2_assignments a on a.id=(v.row->>'id')::uuid and a.superseded_at is null
      and (v.row->>'current')::boolean and v.row->>'response'<>'declined' and v.row->>'shipped_at' is null
    left join public.core_logistics_parcel_costs cost on cost.shipment_id=a.shipment_id
  ),'[]'));
end
$$;
revoke all on function public.core_lp2_shipments(text,text,integer,uuid) from public,anon,authenticated,service_role;
grant execute on function public.core_lp2_shipments(text,text,integer,uuid) to authenticated;

revoke all on function public.core_lp4_stamp_approval(),public.core_lp4_finance_base(text,jsonb),public.core_logistics_finance(text,jsonb),
  public.core_lp4_partner_required(),public.core_lp4_date_valid(date,date),public.core_lp4_report(text,integer,date,date,text,text,uuid),
  public.core_lp4_statement(uuid),public.core_lp4_dashboard(date,date),public.core_lp4_admin_performance(date,date,uuid),
  public.core_lp4_notify(uuid,text,text,text,text,text,uuid),public.core_lp4_notify_assigned(),public.core_lp4_notify_pickup(),
  public.core_lp4_notify_shipment_status(),public.core_lp4_notify_case(),public.core_lp4_notify_review(),
  public.core_lp4_notify_approval(),public.core_lp4_notify_payment(),public.core_lp4_pickup_reminders(uuid),
  public.core_lp4_inbox(integer,boolean),public.core_lp4_mark_notification(uuid,boolean)
from public,anon,authenticated,service_role;
grant execute on function public.core_logistics_finance(text,jsonb),public.core_lp4_report(text,integer,date,date,text,text,uuid),
  public.core_lp4_statement(uuid),public.core_lp4_dashboard(date,date),public.core_lp4_admin_performance(date,date,uuid),
  public.core_lp4_inbox(integer,boolean),public.core_lp4_mark_notification(uuid,boolean) to authenticated;
commit;
