begin;

alter table public.delivery_partners add column partner_kind text check(partner_kind in
  ('individual','agency','courier','intercity','own'));
alter table public.delivery_partners add column suspended_at timestamptz;
alter table public.delivery_partners add constraint logistics_suspended_inactive check(suspended_at is null or not active);


-- One operational row per parcel, legacy shipment, or paid order awaiting its first parcel.
create view public.core_logistics_queue as
select o.id order_id, o.order_number, coalesce(o.shipping_address->>'recipient_name',o.email) customer,
  o.shipping_address->>'city' city, o.shipping_address->>'state' state, o.shipping_address->>'postal_code' pin,
  o.delivery_method, o.shipping_paise, p.id package_id, s.id shipment_id, s.tracking_number,
  s.provider partner, m.partner_id, m.partner_reference, s.estimated_delivery_date,
  m.charge_paise, coalesce(s.created_at,p.packed_at,o.created_at) activity_at,
  s.shipped_at, s.delivered_at,
  case when s.id is not null then coalesce(m.milestone,s.manual_status,s.status::text)
    when p.id is not null then 'awaiting_assignment' else 'awaiting_packing' end milestone,
  null::integer packaging_paise,false open_exception
from public.orders o
join public.core_fulfilments f on f.order_id=o.id
left join public.core_packages p on p.order_id=o.id and p.voided_at is null
left join public.shipments s on s.package_id=p.id
left join public.core_manual_shipment_details m on m.shipment_id=s.id
where s.id is not null or (o.status in ('confirmed','processing','packed') and public.core_order_dispatch_payment(o))
union all
select o.id,o.order_number,coalesce(o.shipping_address->>'recipient_name',o.email),
  o.shipping_address->>'city',o.shipping_address->>'state',o.shipping_address->>'postal_code',
  o.delivery_method,o.shipping_paise,s.package_id,s.id,s.tracking_number,s.provider,m.partner_id,
  m.partner_reference,s.estimated_delivery_date,m.charge_paise,s.created_at,s.shipped_at,s.delivered_at,
  coalesce(m.milestone,s.manual_status,s.status::text),null::integer,false
from public.shipments s join public.orders o on o.id=s.order_id
left join public.core_manual_shipment_details m on m.shipment_id=s.id
where not exists(select 1 from public.core_packages p join public.core_fulfilments f on f.order_id=p.order_id
  where p.id=s.package_id and p.voided_at is null);

revoke all on public.core_logistics_queue from public,anon,authenticated,service_role;

create function public.core_logistics_read(
  queue text default 'all', page integer default 1, search text default '', city text default '',
  partner uuid default null, milestone text default '', from_day date default null, to_day date default null
) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if not public.core_can_manage_orders() then raise exception 'Logistics access requires order permissions and MFA' using errcode='42501'; end if;
  if queue not in ('all','dispatch','exceptions','overview','couriers','reports') or page not between 1 and 100000
    or length(search)>160 or length(city)>100 or length(milestone)>60 or from_day>to_day then
    raise exception 'Invalid logistics filters';
  end if;
  return (with filtered as materialized (
    select q.* from public.core_logistics_queue q
    where (from_day is null or q.activity_at >= (from_day::timestamp at time zone 'Asia/Kolkata'))
      and (to_day is null or q.activity_at < ((to_day+1)::timestamp at time zone 'Asia/Kolkata'))
      and (core_logistics_read.city='' or lower(q.city)=lower(btrim(core_logistics_read.city)))
      and (core_logistics_read.partner is null or q.partner_id=core_logistics_read.partner)
      and (core_logistics_read.milestone='' or q.milestone=core_logistics_read.milestone)
      and (search='' or strpos(lower(concat_ws(' ',q.order_number,q.customer,q.tracking_number,q.partner_reference)),lower(btrim(search)))>0)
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

revoke all on function public.core_logistics_read(text,integer,text,text,uuid,text,date,date) from public,anon,authenticated,service_role;
grant execute on function public.core_logistics_read(text,integer,text,text,uuid,text,date,date) to authenticated;
commit;
