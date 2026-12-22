begin;

alter table public.shipping_methods add column logistics_default boolean not null default false;
create unique index core_logistics_default_shipping on public.shipping_methods(logistics_default) where logistics_default;

create table public.core_logistics_preferences (
  singleton boolean primary key default true check(singleton),
  tracking_prefix text not null default 'F18-D-' check(tracking_prefix ~ '^[A-Z0-9-]{2,15}-$'),
  default_packaging_paise integer not null default 0 check(default_packaging_paise>=0),
  require_handover_evidence boolean not null default false,
  require_delivery_evidence boolean not null default false
);
insert into public.core_logistics_preferences default values;

create table public.core_logistics_partner_profiles (
  partner_id uuid primary key references public.delivery_partners(id),
  details jsonb not null check(jsonb_typeof(details)='object' and octet_length(details::text)<=15000),
  updated_at timestamptz not null default now()
);

create table public.core_logistics_bookings (
  shipment_id uuid primary key references public.core_manual_shipment_details(shipment_id),
  booked_on date not null,
  awb text not null check(length(awb) between 2 and 160),
  tracking_url text constraint logistics_booking_https check(tracking_url is null or
    (tracking_url ~* '^https://[a-z0-9][a-z0-9.-]*([/?#][^[:space:][:cntrl:]]*)?$' and strpos(tracking_url,chr(92))=0)),
  estimated date not null,
  actual_charge_paise integer not null check(actual_charge_paise>=0),
  packaging_paise integer not null default 0 check(packaging_paise>=0),
  cancelled_at timestamptz,
  cancellation_note text check(length(cancellation_note) between 4 and 1200),
  updated_at timestamptz not null default now()
);

create table public.core_logistics_parcel_costs (
  shipment_id uuid primary key references public.core_manual_shipment_details(shipment_id),
  pickup_at timestamptz,
  packaging_paise integer check(packaging_paise>=0),
  actual_partner_paise integer check(actual_partner_paise>=0),
  failed_delivery_paise integer check(failed_delivery_paise>=0),
  note text check(length(note)<=2000)
);

create table public.core_logistics_evidence (
  id uuid primary key default gen_random_uuid(),
  shipment_id uuid not null references public.shipments(id),
  kind text not null check(kind in ('courier_receipt','handover','delivery','exception')),
  object_path text not null unique,
  actor uuid not null references auth.users(id),
  created_at timestamptz not null default now()
);

create table public.core_logistics_exceptions (
  id uuid primary key default gen_random_uuid(),
  shipment_id uuid not null references public.shipments(id),
  reason text not null check(reason in ('delay','customer_unavailable','incorrect_address','unreachable',
    'refused','failed_attempt','damaged','lost','partner_unavailable','return_to_origin')),
  note text not null check(length(note) between 4 and 2000),
  customer_message text check(length(customer_message)<=240),
  retry_on date,
  actor uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  resolved_by uuid references auth.users(id)
);

create table public.core_logistics_reverse (
  return_id uuid primary key references public.return_requests(id),
  partner_id uuid references public.delivery_partners(id),
  courier text check(length(courier)<=120),
  tracking_url text check(tracking_url is null or (length(tracking_url)<=500 and
    tracking_url ~* '^https://[a-z0-9][a-z0-9.-]*([/?#][^[:space:][:cntrl:]]*)?$' and strpos(tracking_url,chr(92))=0)),
  charge_paise integer check(charge_paise>=0),
  receipt_path text unique,
  collection_path text unique,
  note text check(length(note)<=2000),
  recorded_by uuid references auth.users(id)
);
alter table public.core_logistics_reverse enable row level security;
revoke all on public.core_logistics_reverse from public,anon,authenticated,service_role;

create index core_logistics_exceptions_open on public.core_logistics_exceptions(shipment_id) where resolved_at is null;

create table public.core_logistics_settlements (
  id uuid primary key default gen_random_uuid(),
  partner_id uuid not null references public.delivery_partners(id),
  period_from date not null,
  period_to date not null check(period_to>=period_from),
  cycle text not null check(cycle in ('daily','weekly','monthly')),
  reference text not null check(length(reference) between 2 and 160),
  adjustment_paise integer not null default 0,
  note text not null check(length(note) between 4 and 2000),
  status text not null default 'pending' check(status in ('pending','under_review','approved','partially_paid','paid','disputed')),
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  unique(partner_id,reference)
);
create table public.core_logistics_settlement_lines (
  shipment_id uuid primary key references public.core_manual_shipment_details(shipment_id),
  settlement_id uuid not null references public.core_logistics_settlements(id),
  amount_paise integer not null check(amount_paise>=0)
);
create table public.core_logistics_settlement_reverse_lines (
  return_id uuid primary key references public.core_logistics_reverse(return_id),
  settlement_id uuid not null references public.core_logistics_settlements(id),
  amount_paise integer not null check(amount_paise>=0)
);
create index core_logistics_reverse_lines_batch on public.core_logistics_settlement_reverse_lines(settlement_id);
create index core_logistics_settlement_lines_batch on public.core_logistics_settlement_lines(settlement_id);
create table public.core_logistics_settlement_payments (
  id uuid primary key default gen_random_uuid(),
  settlement_id uuid not null references public.core_logistics_settlements(id),
  bank_reference text not null unique check(length(bank_reference) between 2 and 160),
  amount_paise integer not null check(amount_paise>0),
  recorded_by uuid not null references auth.users(id),
  recorded_at timestamptz not null default now()
);
create index core_logistics_settlement_payments_batch on public.core_logistics_settlement_payments(settlement_id);

do $$ declare relation text; begin
  foreach relation in array array['core_logistics_preferences','core_logistics_partner_profiles','core_logistics_bookings','core_logistics_parcel_costs','core_logistics_evidence',
    'core_logistics_exceptions','core_logistics_settlements','core_logistics_settlement_lines','core_logistics_settlement_reverse_lines','core_logistics_settlement_payments'] loop
    execute format('alter table public.%I enable row level security',relation);
    execute format('revoke all on public.%I from public,anon,authenticated,service_role',relation);
  end loop;
end $$;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('logistics-evidence','logistics-evidence',false,10485760,array['application/pdf','image/jpeg','image/png','image/webp']);
create policy logistics_upload on storage.objects for insert to authenticated with check(
  bucket_id='logistics-evidence' and public.core_can_manage_orders() and (storage.foldername(name))[1]=auth.uid()::text);
create policy logistics_download on storage.objects for select to authenticated using(
  bucket_id='logistics-evidence' and public.core_can_manage_orders());
create policy logistics_read_guard on storage.objects as restrictive for select to anon,authenticated using(
  bucket_id<>'logistics-evidence' or public.core_can_manage_orders());
create policy logistics_insert_guard on storage.objects as restrictive for insert to anon,authenticated with check(
  bucket_id<>'logistics-evidence' or (public.core_can_manage_orders() and (storage.foldername(name))[1]=auth.uid()::text));
create policy logistics_update_guard on storage.objects as restrictive for update to anon,authenticated
  using(bucket_id<>'logistics-evidence') with check(bucket_id<>'logistics-evidence');
create policy logistics_delete_guard on storage.objects as restrictive for delete to anon,authenticated using(bucket_id<>'logistics-evidence');

create function public.core_logistics_shipment(target uuid, action text default 'read', details jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare parcel public.shipments; manual public.core_manual_shipment_details; item uuid; path text; next_message text; pickup timestamptz;
begin
  if not public.core_can_manage_orders() then raise exception 'Logistics authorization and MFA required' using errcode='42501'; end if;
  if jsonb_typeof(details)<>'object' or octet_length(details::text)>6000 then raise exception 'Invalid shipment information'; end if;
  select * into strict parcel from public.shipments where id=target;
  if action<>'read' then
    perform 1 from public.orders where id=parcel.order_id for update;
    select * into strict parcel from public.shipments where id=target;
    select * into strict manual from public.core_manual_shipment_details where shipment_id=target;
    if exists(select from public.core_shipment_provider_records where shipment_id=target) or parcel.manual_status='cancelled' then
      raise exception 'Only active manually managed parcels accept these updates';
    end if;
    if action='booking' then
      if not exists(select from public.delivery_partners where id=manual.partner_id and partner_kind='courier') then
        raise exception 'Assign an external courier first';
      end if;
      if exists(select from public.core_logistics_settlement_lines where shipment_id=target) then
        raise exception 'Shipment cost is already included in a settlement';
      end if;
      if (details->>'booked_on')::date>current_date or (details->>'estimated')::date<(details->>'booked_on')::date
        or length(details->>'tracking_url')>500 then raise exception 'Invalid booking dates or tracking URL'; end if;
      insert into public.core_logistics_bookings(shipment_id,booked_on,awb,tracking_url,estimated,actual_charge_paise,packaging_paise)
      values(target,(details->>'booked_on')::date,btrim(details->>'awb'),nullif(btrim(details->>'tracking_url'),''),
        (details->>'estimated')::date,(details->>'charge_paise')::integer,coalesce((details->>'packaging_paise')::integer,0))
      on conflict(shipment_id) do update set booked_on=excluded.booked_on,awb=excluded.awb,tracking_url=excluded.tracking_url,
        estimated=excluded.estimated,actual_charge_paise=excluded.actual_charge_paise,packaging_paise=excluded.packaging_paise,
        cancelled_at=null,cancellation_note=null,updated_at=now();
    elsif action='cancel_booking' then
      if parcel.shipped_at is not null then raise exception 'Use the delivery exception workflow after physical handover'; end if;
      if length(btrim(coalesce(details->>'note',''))) not between 4 and 1200 then raise exception 'Record external cancellation evidence'; end if;
      update public.core_logistics_bookings set cancelled_at=now(),cancellation_note=btrim(details->>'note'),updated_at=now()
      where shipment_id=target and cancelled_at is null;
      if not found then raise exception 'An active courier booking is required'; end if;
      insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
      select auth.uid(),'logistics.courier_cancellation_evidence','shipments',target::text,to_jsonb(b)
      from public.core_logistics_bookings b where b.shipment_id=target;
    elsif action='schedule' then
      pickup:=(details->>'pickup_at')::timestamptz;
      if pickup is null or pickup<now() or parcel.shipped_at is not null then raise exception 'Schedule a future pickup before handover'; end if;
      insert into public.core_logistics_parcel_costs(shipment_id,pickup_at) values(target,pickup)
      on conflict(shipment_id) do update set pickup_at=excluded.pickup_at;
    elsif action='reconcile_cost' then
      if parcel.shipped_at is null or length(btrim(coalesce(details->>'note','')))<4
        or exists(select from public.core_logistics_settlement_lines where shipment_id=target)
        then raise exception 'Reconcile dispatched parcel costs before settlement and record evidence'; end if;
      if (details->>'failed_delivery_paise') is not null and not (
        parcel.manual_status='returned_to_origin' and exists(select from public.core_parcel_return_inspections i where i.package_id=parcel.package_id)
      ) then raise exception 'Inspect the warehouse return before confirming a failed-delivery charge'; end if;
      insert into public.core_logistics_parcel_costs(shipment_id,packaging_paise,actual_partner_paise,failed_delivery_paise,note)
      values(target,(details->>'packaging_paise')::integer,(details->>'actual_partner_paise')::integer,
        (details->>'failed_delivery_paise')::integer,btrim(details->>'note'))
      on conflict(shipment_id) do update set packaging_paise=excluded.packaging_paise,actual_partner_paise=excluded.actual_partner_paise,
        failed_delivery_paise=excluded.failed_delivery_paise,note=excluded.note;
    elsif action='evidence' then
      path:=details->>'object_path';
      if not exists(select from storage.objects where bucket_id='logistics-evidence' and name=path
        and (storage.foldername(name))[1]=auth.uid()::text and (storage.foldername(name))[2]=target::text)
        then raise exception 'Upload shipment evidence first'; end if;
      insert into public.core_logistics_evidence(shipment_id,kind,object_path,actor)
      values(target,details->>'kind',path,auth.uid()) on conflict(object_path) do nothing;
    elsif action='exception' then
      if parcel.shipped_at is null and details->>'reason'<>'partner_unavailable' then
        raise exception 'Record physical handover before recording a delivery exception';
      end if;
      if parcel.delivered_at is not null and details->>'reason' not in ('damaged','lost') then
        raise exception 'Review delivery exceptions against an active parcel';
      end if;
      if (details->>'retry_on')::date<current_date then raise exception 'Choose a future reattempt date'; end if;
      next_message:=nullif(btrim(details->>'customer_message'),'');
      insert into public.core_logistics_exceptions(shipment_id,reason,note,customer_message,retry_on,actor)
      values(target,details->>'reason',btrim(details->>'note'),next_message,(details->>'retry_on')::date,auth.uid())
      returning id into item;
      if next_message is not null then
        update public.core_manual_shipment_details set public_update=next_message,updated_at=now(),updated_by=auth.uid()
        where shipment_id=target;
      end if;
    elsif action='resolve' then
      update public.core_logistics_exceptions set resolved_at=now(),resolved_by=auth.uid()
      where id=(details->>'id')::uuid and shipment_id=target and resolved_at is null;
      if not found then raise exception 'Open exception required'; end if;
    else raise exception 'Unknown shipment action';
    end if;
    insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'logistics.'||action,'shipments',target::text,jsonb_build_object('exception_id',item));
  end if;
  return jsonb_build_object(
    'courier',exists(select from public.core_manual_shipment_details m join public.delivery_partners p on p.id=m.partner_id
      where m.shipment_id=target and p.partner_kind='courier'),
    'shipped',parcel.shipped_at is not null,
    'costs',(select to_jsonb(c) from public.core_logistics_parcel_costs c where c.shipment_id=target),
    'booking',(select to_jsonb(b) from public.core_logistics_bookings b where b.shipment_id=target),
    'evidence',coalesce((select jsonb_agg(to_jsonb(e) order by created_at desc) from public.core_logistics_evidence e where e.shipment_id=target),'[]'),
    'exceptions',coalesce((select jsonb_agg(to_jsonb(e) order by created_at desc) from public.core_logistics_exceptions e where e.shipment_id=target),'[]'));
end
$$;

create view public.core_logistics_payable as
select m.shipment_id,m.partner_id,s.tracking_number,o.order_number,
  case when s.delivered_at is not null then coalesce(cost.actual_partner_paise,booking.actual_charge_paise,m.charge_paise)
    else cost.failed_delivery_paise end amount_paise,
  (coalesce(s.delivered_at,(select max(e.occurred_at) from public.core_fulfilment_events e where e.order_id=s.order_id
    and e.action='shipment_status' and e.details->>'package_id'=s.package_id::text
    and e.details->>'status'='returned_to_warehouse')) at time zone 'Asia/Kolkata')::date payable_date
from public.core_manual_shipment_details m join public.shipments s on s.id=m.shipment_id
join public.orders o on o.id=s.order_id
left join public.core_logistics_bookings booking on booking.shipment_id=s.id and booking.cancelled_at is null
left join public.core_logistics_parcel_costs cost on cost.shipment_id=s.id
where s.delivered_at is not null or (s.manual_status='returned_to_origin' and cost.failed_delivery_paise is not null);
revoke all on public.core_logistics_payable from public,anon,authenticated,service_role;

create view public.core_logistics_reverse_payable as
select r.id return_id,e.partner_id,r.reverse_tracking_reference tracking_number,o.order_number,e.charge_paise amount_paise,
  (r.reverse_picked_up_at at time zone 'Asia/Kolkata')::date payable_date
from public.core_logistics_reverse e join public.return_requests r on r.id=e.return_id
join public.orders o on o.id=r.order_id
where e.charge_paise is not null and e.partner_id is not null and r.reverse_picked_up_at is not null and r.status='completed';
revoke all on public.core_logistics_reverse_payable from public,anon,authenticated,service_role;

create function public.core_logistics_settlement_amount(target uuid) returns bigint
language sql stable security definer set search_path='' as $$
  select coalesce((select sum(amount_paise) from public.core_logistics_settlement_lines where settlement_id=target),0)
    +coalesce((select sum(amount_paise) from public.core_logistics_settlement_reverse_lines where settlement_id=target),0)
$$;
revoke all on function public.core_logistics_settlement_amount(uuid) from public,anon,authenticated,service_role;

create function public.core_logistics_finance(action text default 'read', details jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare batch public.core_logistics_settlements; target uuid; partner uuid; selected uuid[]; reverse_ids uuid[]; entries integer; reverse_entries integer; total bigint; paid bigint;
  credit integer; date_from date; date_to date; next_status text; bank_ref text;
begin
  if auth.uid() is null or not public.is_administrator() or coalesce(auth.jwt()->>'aal','')<>'aal2' then
    raise exception 'Finance authorization and MFA required' using errcode='42501';
  end if;
  if jsonb_typeof(details)<>'object' or octet_length(details::text)>16000 then raise exception 'Invalid settlement information'; end if;
  if action='create' then
    partner:=(details->>'partner_id')::uuid;
    date_from:=(details->>'from')::date;
    date_to:=(details->>'to')::date;
    select array_agg(distinct id::uuid) into selected from jsonb_array_elements_text(details->'shipments') id;
    select array_agg(distinct id::uuid) into reverse_ids from jsonb_array_elements_text(details->'returns') id;
    if coalesce(cardinality(selected),0)+coalesce(cardinality(reverse_ids),0) not between 1 and 200 or date_to>current_date then
      raise exception 'Select completed shipments and a closed period'; end if;
    perform 1 from public.orders o where o.id in (select s.order_id from public.shipments s where s.id=any(selected)
      union select r.order_id from public.return_requests r where r.id=any(reverse_ids)) order by o.id for update;
    insert into public.core_logistics_settlements(partner_id,period_from,period_to,cycle,reference,adjustment_paise,note,created_by)
    values(partner,date_from,date_to,details->>'cycle',btrim(details->>'reference'),
      coalesce((details->>'adjustment_paise')::integer,0),btrim(details->>'note'),auth.uid()) returning id into target;
    insert into public.core_logistics_settlement_lines(shipment_id,settlement_id,amount_paise)
    select item.shipment_id,target,item.amount_paise from public.core_logistics_payable item
    where item.shipment_id=any(selected) and item.partner_id=partner and item.payable_date between date_from and date_to;
    get diagnostics entries=row_count;
    insert into public.core_logistics_settlement_reverse_lines(return_id,settlement_id,amount_paise)
    select item.return_id,target,item.amount_paise from public.core_logistics_reverse_payable item
    where item.return_id=any(reverse_ids) and item.partner_id=partner and item.payable_date between date_from and date_to;
    get diagnostics reverse_entries=row_count;
    total:=public.core_logistics_settlement_amount(target);
    if entries<>coalesce(cardinality(selected),0) or reverse_entries<>coalesce(cardinality(reverse_ids),0) or total+coalesce((details->>'adjustment_paise')::integer,0)<0 then
      raise exception 'Each shipment must match the partner, period and payable balance'; end if;
  elsif action in ('status','payment') then
    target:=(details->>'id')::uuid;
    select * into strict batch from public.core_logistics_settlements where id=target for update;
    if action='status' then
      next_status:=details->>'status';
      if not coalesce((batch.status='pending' and next_status in ('under_review','disputed'))
        or (batch.status='under_review' and next_status in ('approved','disputed'))
        or (batch.status='disputed' and next_status='under_review'),false) then raise exception 'Invalid settlement transition'; end if;
      if next_status='approved' and batch.adjustment_paise+public.core_logistics_settlement_amount(target)=0 then
        next_status:='paid';
      end if;
    else
      if batch.status not in ('approved','partially_paid','paid') then raise exception 'Approve the settlement before recording payment'; end if;
      credit:=(details->>'amount_paise')::integer;
      bank_ref:=upper(btrim(details->>'bank_reference'));
      if exists(select from public.core_logistics_settlement_payments p where p.bank_reference=bank_ref and p.settlement_id=target and p.amount_paise=credit)
        then return jsonb_build_object('id',target); end if;
      select coalesce(sum(amount_paise),0) into paid from public.core_logistics_settlement_payments where settlement_id=target;
      total:=public.core_logistics_settlement_amount(target)+batch.adjustment_paise;
      if credit is null or credit<=0 or paid+credit>total then raise exception 'Payment exceeds the settlement balance'; end if;
      insert into public.core_logistics_settlement_payments(settlement_id,bank_reference,amount_paise,recorded_by)
      values(target,bank_ref,credit,auth.uid());
      next_status:=case when paid+credit=total then 'paid' else 'partially_paid' end;
    end if;
    update public.core_logistics_settlements set status=next_status where id=target;
  elsif action='eligible' then
    return coalesce((select jsonb_agg(to_jsonb(q) order by q.payable_date,q.id) from (
      select source.* from (
        select p.shipment_id id,'parcel' kind,p.tracking_number,p.order_number,p.amount_paise,p.payable_date,p.partner_id
        from public.core_logistics_payable p where not exists(select from public.core_logistics_settlement_lines l where l.shipment_id=p.shipment_id)
        union all
        select p.return_id,'return',p.tracking_number,p.order_number,p.amount_paise,p.payable_date,p.partner_id
        from public.core_logistics_reverse_payable p where not exists(select from public.core_logistics_settlement_reverse_lines l where l.return_id=p.return_id)
      ) source where source.partner_id=(details->>'partner_id')::uuid
        and source.payable_date between (details->>'from')::date and (details->>'to')::date
      order by source.payable_date,source.id limit 200
    ) q),'[]');
  elsif action='read' then
    return jsonb_build_object('batches',coalesce((select jsonb_agg(to_jsonb(list) order by created_at desc) from (
      select b.*,d.name partner,public.core_logistics_settlement_amount(b.id)+b.adjustment_paise total_paise,coalesce(p.paid,0) paid_paise,p.payments
      from public.core_logistics_settlements b join public.delivery_partners d on d.id=b.partner_id
      cross join lateral (select sum(amount_paise) paid,jsonb_agg(jsonb_build_object('reference',bank_reference,'amount_paise',amount_paise,
         'recorded_at',recorded_at) order by recorded_at) payments from public.core_logistics_settlement_payments where settlement_id=b.id) p
      where details->>'partner_id' is null or b.partner_id=(details->>'partner_id')::uuid
      order by b.created_at desc limit 100) list),'[]'),
      'pending', (select count(*) from public.core_logistics_settlements where status<>'paid'));
  else raise exception 'Unknown settlement action';
  end if;
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
  values(auth.uid(),'logistics.settlement_'||action,'core_logistics_settlements',target::text,jsonb_build_object('status',next_status));
  return jsonb_build_object('id',target);
end
$$;

revoke all on function public.core_logistics_shipment(uuid,text,jsonb),public.core_logistics_finance(text,jsonb)
  from public,anon,authenticated,service_role;
grant execute on function public.core_logistics_shipment(uuid,text,jsonb),public.core_logistics_finance(text,jsonb) to authenticated;
commit;
