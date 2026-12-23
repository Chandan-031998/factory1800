begin;

create table public.core_hd5_rates (
  partner_id uuid primary key references public.core_hd1_riders(partner_id),
  delivery_paise integer check(delivery_paise>=0),
  reverse_paise integer check(reverse_paise>=0),
  hold_days integer not null default 0 check(hold_days between 0 and 90),
  require_otp boolean not null default false
);
create table public.core_hd5_collection_settings (
  singleton boolean primary key default true check(singleton),
  enabled boolean not null default false,
  merchant_account text check(length(btrim(merchant_account)) between 4 and 120)
);
insert into public.core_hd5_collection_settings default values;
create table public.core_hd5_collections (
  order_id uuid primary key references public.orders(id),
  assignment_id uuid not null unique references public.core_lp2_assignments(id),
  partner_id uuid not null references public.core_hd1_riders(partner_id),
  expected_paise integer not null check(expected_paise>0),
  reported_paise integer check(reported_paise>=0),
  channel text check(channel in ('cash','upi')),
  verified_at timestamptz,
  verified_by uuid references auth.users(id),
  created_at timestamptz not null default clock_timestamp()
);
create index core_hd5_collections_partner on public.core_hd5_collections(partner_id,created_at);
create table public.core_hd5_collection_events (
  operation uuid primary key,
  order_id uuid not null references public.core_hd5_collections(order_id),
  actor uuid not null references auth.users(id),
  action text not null check(action in ('open','report','receipt','verify')),
  facts jsonb not null,
  amount_paise integer check(amount_paise>=0),
  receipt_key text unique,
  evidence_path text unique,
  recorded_at timestamptz not null default clock_timestamp()
);
create index core_hd5_collection_events_order on public.core_hd5_collection_events(order_id);
alter table public.core_logistics_settlements add column rider_extras jsonb not null default '[]'
  check(jsonb_typeof(rider_extras)='array' and jsonb_array_length(rider_extras)<=20);

alter table public.core_hd5_rates enable row level security;
alter table public.core_hd5_collection_settings enable row level security;
alter table public.core_hd5_collections enable row level security;
alter table public.core_hd5_collection_events enable row level security;
revoke all on public.core_hd5_rates,public.core_hd5_collection_settings,public.core_hd5_collections,public.core_hd5_collection_events
  from public,anon,authenticated,service_role;

-- Normal delivery rates are copied when the parcel is assigned. HD2 promised fees take precedence.
create function public.core_hd5_snapshot_rate() returns trigger
language plpgsql security definer set search_path='' as $$
declare fee integer;
begin
  if tg_op='UPDATE' and old.partner_id is not distinct from new.partner_id then
    if exists(select from public.core_hd5_rates where partner_id=new.partner_id) then new.charge_paise:=old.charge_paise; end if;
    return new;
  end if;
  if tg_table_name='core_manual_shipment_details' then
    if exists(select from public.shipments s join public.core_hd2_reservations r on r.order_id=s.order_id
      where s.id=new.shipment_id) then return new; end if;
    select delivery_paise into fee from public.core_hd5_rates where partner_id=new.partner_id;
  else
    select reverse_paise into fee from public.core_hd5_rates where partner_id=new.partner_id;
  end if;
  new.charge_paise:=coalesce(fee,new.charge_paise);
  return new;
end
$$;
create trigger core_hd5_delivery_rate before insert or update of partner_id on public.core_manual_shipment_details
for each row execute function public.core_hd5_snapshot_rate();
create trigger core_hd5_reverse_rate before insert or update of partner_id on public.core_logistics_reverse
for each row execute function public.core_hd5_snapshot_rate();

create function public.core_hd5_finance_required() returns void
language plpgsql stable set search_path='' as $$
begin
  if auth.uid() is null or not public.is_administrator() or coalesce(auth.jwt()->>'aal','')<>'aal2' then
    raise exception 'Finance authorization and MFA required' using errcode='42501';
  end if;
end
$$;

create view public.core_hd5_reconciliation as
select c.*,s.tracking_number,o.order_number,receipts.received_paise,
  case when c.verified_at is not null then 'verified'
    when c.reported_paise is null then 'awaiting_report'
    when c.reported_paise<>c.expected_paise then 'discrepancy'
    when receipts.received_paise<>c.expected_paise then case when c.channel='cash' then 'awaiting_deposit' else 'awaiting_bank_credit' end
    else 'ready_for_review' end state,
  case when c.channel='cash' then greatest(coalesce(c.reported_paise,0)-receipts.received_paise,0) else 0 end cash_held_paise
from public.core_hd5_collections c join public.orders o on o.id=c.order_id
join public.core_lp2_assignments a on a.id=c.assignment_id join public.shipments s on s.id=a.shipment_id
cross join lateral (select coalesce(sum(e.amount_paise),0) received_paise from public.core_hd5_collection_events e
  where e.order_id=c.order_id and e.action='receipt') receipts;
revoke all on public.core_hd5_reconciliation from public,anon,authenticated,service_role;

create function public.core_hd5_collection(target uuid,operation_id uuid,action text,details jsonb default '{}') returns jsonb
language plpgsql security definer set search_path='' as $$
declare o public.orders; a public.core_lp2_assignments; s public.shipments; c public.core_hd5_collections;
  prior public.core_hd5_collection_events; owner_id uuid; amount integer; received bigint; method text;
  evidence text; reference text; account text; note text; actor_id uuid:=auth.uid();
begin
  if action='report' then
    owner_id:=public.core_lp4_partner_required();
    if not exists(select from public.core_hd1_riders where partner_id=owner_id and user_id=actor_id) then
      raise exception 'Managed rider access required' using errcode='42501';
    end if;
  else
    perform public.core_hd5_finance_required();
  end if;
  if action is null or action not in ('open','report','receipt','verify') or operation_id is null
    or jsonb_typeof(details) is distinct from 'object' or octet_length(details::text)>4000 then
    raise exception 'Invalid collection operation';
  end if;
  if (action='open' and details<>'{}'::jsonb)
    or (action='report' and details-array['channel','amount_paise']<>'{}'::jsonb)
    or (action='receipt' and details-array['note','amount_paise','reference','evidence_path','merchant_account']<>'{}'::jsonb)
    or (action='verify' and details-'note'<>'{}'::jsonb) then
    raise exception 'Unexpected collection fields';
  end if;
  if action in ('open','report') then
    select * into a from public.core_lp2_assignments where id=target and (owner_id is null or partner_id=owner_id);
    if not found then raise exception 'Collection assignment unavailable' using errcode='PT404'; end if;
    select * into strict s from public.shipments where id=a.shipment_id;
    select * into strict o from public.orders where id=s.order_id for update;
    if owner_id is not null then perform public.core_lp3_lock_partner(owner_id); end if;
    select * into strict a from public.core_lp2_assignments where id=a.id for update;
    select * into strict s from public.shipments where id=s.id;
    if a.superseded_at is not null or a.response<>'accepted' or s.shipped_at is null
      or not exists(select from public.core_manual_shipment_details where shipment_id=s.id and partner_id=a.partner_id) then
      raise exception 'Current handed-over assignment required';
    end if;
  else
    select * into strict o from public.orders where id=target for update;
  end if;
  select * into c from public.core_hd5_collections where order_id=o.id for update;
  select * into prior from public.core_hd5_collection_events where operation=operation_id;
  if found then
    if (prior.order_id,prior.actor,prior.action,prior.facts) is distinct from
      (o.id,actor_id,action,jsonb_build_object('target',target,'details',details)) then
      raise exception 'Collection operation reference already used' using errcode='PT409';
    end if;
    return jsonb_build_object('order_id',o.id);
  end if;
  if not exists(select from public.core_hd5_collection_settings where singleton and enabled for share) then
    raise exception 'Doorstep collection is disabled' using errcode='PT403';
  end if;
  if o.payment_method is distinct from 'cod' or o.payment_status<>'pending'
    or o.status not in ('shipped','out_for_delivery','delivered') or o.inventory_released_at is not null then
    raise exception 'An in-flight or delivered unpaid COD order is required';
  end if;
  if action='open' then
    if c.order_id is not null or s.manual_status not in ('out_for_delivery','delivered') then
      raise exception 'Choose an out-for-delivery parcel with no existing collection case';
    end if;
    insert into public.core_hd5_collections(order_id,assignment_id,partner_id,expected_paise)
      values(o.id,a.id,a.partner_id,o.total_paise);
  else
    if c.order_id is null or c.verified_at is not null or c.expected_paise<>o.total_paise then
      raise exception 'Collection unavailable or order amount changed' using errcode='PT409';
    end if;
    amount:=(details->>'amount_paise')::integer;
    select coalesce(sum(e.amount_paise),0) into received from public.core_hd5_collection_events e
      where e.order_id=o.id and e.action='receipt';
    if action='report' then
      method:=details->>'channel';
      if c.assignment_id<>a.id or c.partner_id<>owner_id or s.manual_status not in ('out_for_delivery','delivered')
        or coalesce(method,'') not in ('cash','upi') or amount is null or amount<0
        or (received>0 and method<>c.channel) then raise exception 'Enter the collection for the designated parcel'; end if;
      update public.core_hd5_collections set channel=method,reported_paise=amount where order_id=o.id;
    else
      note:=btrim(details->>'note');
      if coalesce(length(note),0)<8 then raise exception 'Enter a finance reconciliation note'; end if;
      if action='receipt' then
        evidence:=details->>'evidence_path';
        reference:=upper(btrim(details->>'reference'));
        select merchant_account into account from public.core_hd5_collection_settings where singleton;
        if c.channel is null or amount is null or amount<=0 or received+amount>c.expected_paise
          or coalesce(length(reference),0) not between 4 and 160
          or (c.channel='upi' and (account is null or details->>'merchant_account' is distinct from account))
          or split_part(coalesce(evidence,''),'/',1)<>actor_id::text
          or split_part(coalesce(evidence,''),'/',2)<>'hd5-finance'
          or split_part(coalesce(evidence,''),'/',3)<>o.id::text
          or not exists(select from storage.objects file where file.bucket_id='logistics-evidence' and file.name=evidence
            and file.metadata->>'mimetype' in ('application/pdf','image/jpeg','image/png','image/webp')
            and case when file.metadata->>'size' ~ '^[0-9]{1,8}$'
              then (file.metadata->>'size')::integer between 1 and 10485760 else false end) then
          raise exception 'Record a confirmed deposit or merchant credit with unique private finance evidence';
        end if;
      elsif o.status<>'delivered' or c.reported_paise is distinct from c.expected_paise or received<>c.expected_paise then
        raise exception 'Resolve the discrepancy and confirm the full received amount before verifying';
      else
        update public.core_hd5_collections set verified_at=clock_timestamp(),verified_by=actor_id where order_id=o.id;
      end if;
    end if;
  end if;
  insert into public.core_hd5_collection_events(operation,order_id,actor,action,facts,amount_paise,receipt_key,evidence_path)
    values(operation_id,o.id,actor_id,action,jsonb_build_object('target',target,'details',details),amount,reference,evidence);
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(actor_id,'logistics.hd5_'||action,'core_hd5_collections',o.id::text,jsonb_build_object('operation',operation_id));
  return jsonb_build_object('order_id',o.id);
end
$$;

create function public.core_hd5_hold(parcel uuid,partner uuid,earned date) returns text
language sql stable set search_path='' as $$
  select case
    when settings.require_otp and not exists(select from public.core_hd4_challenges h join public.core_lp2_assignments a on a.id=h.assignment_id
      where h.shipment_id=s.id and a.partner_id=partner and a.superseded_at is null and h.used_at is not null)
      then 'delivery_code_review'
    when o.payment_method='cod' and (case when c.order_id is null then o.payment_status<>'paid'
        else c.verified_at is null end) then 'collection_review'
    when earned+coalesce(settings.hold_days,0)>(statement_timestamp() at time zone 'Asia/Kolkata')::date then 'waiting_period'
    end
  from public.shipments s join public.orders o on o.id=s.order_id join public.core_hd1_riders rider on rider.partner_id=partner
  left join public.core_hd5_rates settings on settings.partner_id=rider.partner_id
  left join public.core_hd5_collections c on c.order_id=o.id
  where s.id=parcel
$$;

-- Keep the original fee computation and protect existing consumers through their existing views.
do $$
begin
  execute 'create view public.core_hd5_forward_source as '||pg_get_viewdef('public.core_logistics_payable'::regclass);
  execute 'create view public.core_hd5_reverse_source as '||pg_get_viewdef('public.core_logistics_reverse_payable'::regclass);
end
$$;
create or replace view public.core_logistics_payable as
select src.* from public.core_hd5_forward_source src
where public.core_hd5_hold(src.shipment_id,src.partner_id,src.payable_date) is null;
create or replace view public.core_logistics_reverse_payable as
select src.* from public.core_hd5_reverse_source src
left join public.core_hd5_rates config on config.partner_id=src.partner_id
where coalesce(config.hold_days,0)=0
  or src.payable_date+config.hold_days<=(statement_timestamp() at time zone 'Asia/Kolkata')::date;
revoke all on public.core_hd5_forward_source,public.core_hd5_reverse_source from public,anon,authenticated,service_role;

alter function public.core_logistics_finance(text,jsonb) rename to core_hd5_finance_base;
revoke all on function public.core_hd5_finance_base(text,jsonb) from public,anon,authenticated,service_role;
create function public.core_logistics_finance(action text default 'read',details jsonb default '{}') returns jsonb
language plpgsql security definer set search_path='' as $$
declare output jsonb; extras jsonb; line jsonb; total bigint:=0; amount integer; batch public.core_logistics_settlements;
  next_status text:=details->>'status'; normalized_reference text:=upper(btrim(details->>'bank_reference'));
begin
  perform public.core_hd5_finance_required();
  if action='create' and details ? 'rider_extras' then
    extras:=details->'rider_extras';
    if jsonb_typeof(extras) is distinct from 'array' or jsonb_array_length(extras)>20
      or details ? 'adjustment_paise' or not exists(select from public.core_hd1_riders where partner_id=(details->>'partner_id')::uuid) then
      raise exception 'Choose a managed rider and enter valid settlement extras';
    end if;
    for line in select value from jsonb_array_elements(extras) loop
      amount:=(line->>'amount_paise')::integer;
      if coalesce(line->>'kind','') not in ('additional_charge','incentive','adjustment')
        or coalesce(length(btrim(line->>'note')),0) not between 4 and 400
        or amount is null or amount=0 or (line->>'kind'<>'adjustment' and amount<0)
        then raise exception 'Enter a documented charge, incentive or adjustment'; end if;
      if line<>jsonb_build_object('kind',line->>'kind','amount_paise',amount,'note',line->>'note') then
        raise exception 'Unexpected settlement extras fields';
      end if;
      total:=total+amount;
    end loop;
    output:=public.core_hd5_finance_base(action,(details-'rider_extras')||jsonb_build_object('adjustment_paise',total::integer));
    update public.core_logistics_settlements set rider_extras=extras where id=(output->>'id')::uuid;
    return output;
  end if;
  if (action='status' and next_status='approved') or action='payment' then
    select * into strict batch from public.core_logistics_settlements where id=(details->>'id')::uuid for update;
    if action='payment' and exists(select from public.core_logistics_settlement_payments where settlement_id=batch.id
      and bank_reference=normalized_reference and amount_paise=(details->>'amount_paise')::integer) then
      return public.core_hd5_finance_base(action,details);
    end if;
    perform 1 from public.orders o where o.id in (
      select s.order_id from public.core_logistics_settlement_lines l join public.shipments s on s.id=l.shipment_id where l.settlement_id=batch.id
      union select r.order_id from public.core_logistics_settlement_reverse_lines l join public.return_requests r on r.id=l.return_id
      where l.settlement_id=batch.id) order by o.id for update;
    if exists(select from public.core_logistics_settlement_lines l join public.core_hd5_forward_source src on src.shipment_id=l.shipment_id
      where l.settlement_id=batch.id and public.core_hd5_hold(l.shipment_id,batch.partner_id,src.payable_date) is not null)
      or exists(select from public.core_logistics_settlement_reverse_lines l join public.core_hd5_reverse_source src on src.return_id=l.return_id
        join public.core_hd5_rates r on r.partner_id=batch.partner_id where l.settlement_id=batch.id
        and src.payable_date+r.hold_days>(statement_timestamp() at time zone 'Asia/Kolkata')::date) then
      raise exception 'Settlement has a reconciliation hold. Send it for finance review.' using errcode='PT409';
    end if;
  end if;
  return public.core_hd5_finance_base(action,details);
end
$$;

-- A tracked collection must be reconciled before the existing finance workflow marks payment paid.
create function public.core_hd5_guard_collection_payment() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if old.payment_status is distinct from new.payment_status and new.payment_status='paid'
    and new.payment_method='cod' and exists(select from public.core_hd5_collections where order_id=new.id and verified_at is null) then
    raise exception 'Verify the tracked doorstep collection before confirming payment';
  end if;
  return new;
end
$$;
create trigger core_hd5_collection_payment before update of payment_status on public.orders
for each row execute function public.core_hd5_guard_collection_payment();

create function public.core_hd5_summary(partner uuid,period text) returns jsonb
language plpgsql stable set search_path='' as $$
declare today date:=(statement_timestamp() at time zone 'Asia/Kolkata')::date; start_day date; utc_start timestamptz; utc_end timestamptz;
begin
  start_day:=case period when 'daily' then today when 'weekly' then date_trunc('week',today::timestamp)::date
    when 'monthly' then date_trunc('month',today::timestamp)::date end;
  if start_day is null then raise exception 'Choose a day, week or month'; end if;
  utc_start:=start_day::timestamp at time zone 'Asia/Kolkata';
  utc_end:=(today+1)::timestamp at time zone 'Asia/Kolkata';
  return (with activity as (
    select count(*) filter(where a.assigned_at>=utc_start and a.assigned_at<utc_end) assigned,
      count(*) filter(where s.delivered_at>=utc_start and s.delivered_at<utc_end) delivered,
      count(*) filter(where s.delivered_at>=utc_start and s.delivered_at<utc_end
        and exists(select from public.core_lp3_cases c where c.assignment_id=a.id and c.kind='proof' and c.status='verified')) verified,
      count(*) filter(where s.delivered_at>=utc_start and s.delivered_at<utc_end
        and exists(select from public.core_hd4_challenges h where h.assignment_id=a.id and h.used_at is not null)) otp_verified
    from public.core_lp2_assignments a join public.shipments s on s.id=a.shipment_id
    join public.core_packages p on p.id=s.package_id
    where a.partner_id=partner and a.superseded_at is null and p.voided_at is null
  ), eligible as (
    select count(*) filter(where kind='parcel') eligible_deliveries,
      count(*) filter(where kind='reverse') eligible_reverse_pickups,
      coalesce(sum(amount),0) eligible_paise
    from (
      select 'parcel' kind,amount_paise amount from public.core_logistics_payable p where p.partner_id=partner
        and p.payable_date between start_day and today
        and not exists(select from public.core_logistics_settlement_lines l where l.shipment_id=p.shipment_id)
      union all
      select 'reverse',amount_paise from public.core_logistics_reverse_payable p where p.partner_id=partner
        and p.payable_date between start_day and today
        and not exists(select from public.core_logistics_settlement_reverse_lines l where l.return_id=p.return_id)
    ) fees
  ), statements as (
    select coalesce(sum(s.proposed_paise) filter(where s.created_at>=utc_start and s.created_at<utc_end),0) proposed_paise,
      coalesce(sum(s.approved_paise) filter(where s.approved_at>=utc_start and s.approved_at<utc_end),0) approved_paise,
      coalesce(sum(s.outstanding_paise),0) outstanding_paise
    from public.core_lp4_statements s where s.partner_id=partner
  ), payments as (
    select coalesce(sum(p.amount_paise),0) paid_paise from public.core_lp4_transactions p
    where p.partner_id=partner and p.recorded_at>=utc_start and p.recorded_at<utc_end
  )
  select jsonb_build_object('from',start_day,'to',today)||to_jsonb(activity)||to_jsonb(eligible)||to_jsonb(statements)||to_jsonb(payments)
    from activity cross join eligible cross join statements cross join payments);
end
$$;

create function public.core_hd5_my_earnings(period text default 'weekly') returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare partner uuid:=public.core_lp4_partner_required();
begin
  if not exists(select from public.core_hd1_riders where partner_id=partner and user_id=auth.uid()) then
    raise exception 'Managed rider access required' using errcode='42501';
  end if;
  return public.core_hd5_summary(partner,period);
end
$$;

create function public.core_hd5_my_collection(target uuid) returns jsonb
language sql stable security definer set search_path='' as $$
  select jsonb_build_object('expected_paise',r.expected_paise,'reported_paise',r.reported_paise,'channel',r.channel,
    'state',r.state,'can_report',r.verified_at is null and settings.enabled
      and o.payment_status='pending' and o.status in ('shipped','out_for_delivery','delivered')
      and s.manual_status in ('out_for_delivery','delivered'))
  from public.core_hd5_reconciliation r join public.core_lp2_assignments a on a.id=r.assignment_id
  join public.shipments s on s.id=a.shipment_id join public.orders o on o.id=r.order_id
  join public.core_hd5_collection_settings settings on settings.singleton
  join public.core_hd1_riders rider on rider.partner_id=r.partner_id and rider.user_id=auth.uid()
  where r.assignment_id=target and r.partner_id=public.core_lp2_partner() and a.superseded_at is null and a.response='accepted'
$$;

create function public.core_hd5_admin(action text default 'read',details jsonb default '{}') returns jsonb
language plpgsql security definer set search_path='' as $$
declare selected_partner uuid:=(details->>'partner_id')::uuid; period text:=coalesce(details->>'period','weekly');
  summary jsonb; totals jsonb;
begin
  perform public.core_hd5_finance_required();
  if jsonb_typeof(details) is distinct from 'object' or octet_length(details::text)>4000 then raise exception 'Invalid finance details'; end if;
  if action='rates' then
    insert into public.core_hd5_rates(partner_id,delivery_paise,reverse_paise,hold_days,require_otp)
    values(selected_partner,(details->>'delivery_paise')::integer,(details->>'reverse_paise')::integer,
      (details->>'hold_days')::integer,(details->>'require_otp')::boolean)
    on conflict(partner_id) do update set delivery_paise=excluded.delivery_paise,reverse_paise=excluded.reverse_paise,
      hold_days=excluded.hold_days,require_otp=excluded.require_otp;
    insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'logistics.hd5_rates','core_hd5_rates',selected_partner::text,details);
    return jsonb_build_object('partner_id',selected_partner);
  elsif action<>'read' then raise exception 'Unknown rider finance action';
  end if;
  if selected_partner is not null and exists(select from public.core_hd1_riders where partner_id=selected_partner) then
    summary:=public.core_hd5_summary(selected_partner,period);
    select jsonb_build_object('cash_held_paise',coalesce(sum(r.cash_held_paise),0),
      'cash_deposited_paise',coalesce(sum(r.received_paise) filter(where r.channel='cash'),0),
      'upi_received_paise',coalesce(sum(r.received_paise) filter(where r.channel='upi'),0),
      'discrepancies',count(*) filter(where r.state='discrepancy'),
      'held_deliveries',(select count(*) from public.core_hd5_forward_source p where p.partner_id=selected_partner
        and public.core_hd5_hold(p.shipment_id,selected_partner,p.payable_date) is not null
        and not exists(select from public.core_logistics_settlement_lines l where l.shipment_id=p.shipment_id)))
    into totals from public.core_hd5_reconciliation r where r.partner_id=selected_partner;
  end if;
  return jsonb_build_object('summary',summary,'balances',totals,
    'rates',(select to_jsonb(r) from public.core_hd5_rates r where r.partner_id=selected_partner),
    'collection_enabled',(select enabled from public.core_hd5_collection_settings where singleton),
    'merchant_account',(select merchant_account from public.core_hd5_collection_settings where singleton),
    'riders',coalesce((select jsonb_agg(jsonb_build_object('id',r.partner_id,'name',p.name) order by p.name,p.id)
      from public.core_hd1_riders r join public.delivery_partners p on p.id=r.partner_id),'[]'),
    'candidates',coalesce((select jsonb_agg(to_jsonb(q) order by q.order_number,q.tracking_number) from (
      select a.id,o.order_number,s.tracking_number from public.core_lp2_assignments a
      join public.shipments s on s.id=a.shipment_id join public.orders o on o.id=s.order_id
      where a.partner_id=selected_partner and a.superseded_at is null and a.response='accepted' and s.shipped_at is not null
        and s.manual_status in ('out_for_delivery','delivered') and o.payment_method='cod' and o.payment_status='pending'
        and not exists(select from public.core_hd5_collections c where c.order_id=o.id)
      order by o.order_number,s.id limit 100) q),'[]'),
    'collections',coalesce((select jsonb_agg(to_jsonb(q) order by q.created_at desc) from (
      select r.order_id,r.order_number,r.tracking_number,r.expected_paise,r.reported_paise,r.channel,r.received_paise,
        r.cash_held_paise,r.state,r.created_at,
        (select coalesce(jsonb_agg(jsonb_build_object('reference',e.receipt_key,'amount_paise',e.amount_paise,
          'path',e.evidence_path,'recorded_at',e.recorded_at) order by e.recorded_at),'[]')
         from public.core_hd5_collection_events e where e.order_id=r.order_id and e.action='receipt') receipts
      from public.core_hd5_reconciliation r where r.partner_id=selected_partner
      order by r.created_at desc limit 100) q),'[]'));
end
$$;

revoke all on function public.core_hd5_snapshot_rate(),public.core_hd5_finance_required(),public.core_hd5_hold(uuid,uuid,date),
  public.core_hd5_summary(uuid,text),public.core_hd5_guard_collection_payment(),public.core_hd5_collection(uuid,uuid,text,jsonb),
  public.core_hd5_my_earnings(text),public.core_hd5_my_collection(uuid),public.core_hd5_admin(text,jsonb),
  public.core_logistics_finance(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.core_hd5_collection(uuid,uuid,text,jsonb),public.core_hd5_my_earnings(text),
  public.core_hd5_my_collection(uuid),public.core_hd5_admin(text,jsonb),public.core_logistics_finance(text,jsonb) to authenticated;

commit;
