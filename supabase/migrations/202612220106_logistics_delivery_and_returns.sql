begin;

create table public.core_lp3_cases (
  id uuid primary key default gen_random_uuid(),
  kind text not null check(kind in ('proof','exception','reverse')),
  assignment_id uuid references public.core_lp2_assignments(id),
  return_id uuid references public.return_requests(id),
  partner_id uuid not null references public.delivery_partners(id),
  status text not null,
  revision integer not null default 0,
  attempt integer not null default 0,
  exception_id uuid references public.core_logistics_exceptions(id),
  details jsonb not null default '{}',
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  superseded_at timestamptz,
  check((kind='reverse' and return_id is not null and assignment_id is null)
     or (kind<>'reverse' and assignment_id is not null and return_id is null))
);
create unique index core_lp3_delivery_case on public.core_lp3_cases(assignment_id,kind) where assignment_id is not null;
create unique index core_lp3_reverse_case on public.core_lp3_cases(return_id) where superseded_at is null and return_id is not null;
create index core_lp3_partner_case on public.core_lp3_cases(partner_id,updated_at desc);
create table public.core_lp3_events (
  operation uuid primary key,
  case_id uuid not null references public.core_lp3_cases(id),
  actor uuid not null references auth.users(id),
  action text not null,
  previous_state jsonb not null,
  new_state jsonb not null,
  request jsonb not null,
  evidence_path text unique,
  customer_message text,
  occurred_at timestamptz not null default clock_timestamp()
);
create index core_lp3_case_event on public.core_lp3_events(case_id,occurred_at desc);
alter table public.core_lp3_cases enable row level security;
alter table public.core_lp3_events enable row level security;
revoke all on public.core_lp3_cases,public.core_lp3_events from public,anon,authenticated,service_role;

alter table public.core_logistics_exceptions drop constraint core_logistics_exceptions_reason_check;
alter table public.core_logistics_exceptions add constraint core_logistics_exceptions_reason_check check(reason in
  ('delay','customer_unavailable','incorrect_address','unreachable','refused','failed_attempt','damaged','lost',
    'partner_unavailable','return_to_origin','operational_issue','other'));

create function public.core_lp3_lock_partner(partner uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
  perform 1 from public.core_lp2_settings where singleton and enabled for share;
  perform 1 from public.core_lp2_enrolled_partners where partner_id=partner for share;
  perform 1 from public.delivery_partners where id=partner and active and suspended_at is null for share;
  perform 1 from public.core_logistics_applications where user_id=auth.uid() and partner_id=partner and status='approved' for share;
  perform 1 from auth.users where id=auth.uid() and email_confirmed_at is not null for share;
  if partner is null or public.core_lp2_partner() is distinct from partner then
    raise exception 'Active operational membership and MFA required' using errcode='42501';
  end if;
end
$$;

create function public.core_lp3_delivery_current(target uuid,partner uuid) returns boolean
language sql stable security definer set search_path='' as $$
  select exists(select from public.core_lp2_assignments a
    join public.core_manual_shipment_details m on m.shipment_id=a.shipment_id and m.partner_id=a.partner_id
    join public.shipments s on s.id=a.shipment_id
    join public.orders o on o.id=s.order_id
    join public.core_packages p on p.id=s.package_id and p.voided_at is null
    where a.id=target and a.partner_id=partner and a.superseded_at is null and a.response='accepted'
      and s.shipped_at is not null and s.delivered_at is null
      and s.manual_status in ('handed_over','in_transit','out_for_delivery','delivery_exception')
      and o.status<>'cancelled' and o.inventory_released_at is null and public.core_order_dispatch_payment(o)
      and not exists(select from public.core_shipment_provider_records sr where sr.shipment_id=s.id))
$$;

create function public.core_lp3_reverse_current(target uuid,partner uuid) returns boolean
language sql stable security definer set search_path='' as $$
  select exists(select from public.core_lp3_cases c join public.return_requests r on r.id=c.return_id
    join public.core_logistics_reverse lr on lr.return_id=r.id and lr.partner_id=c.partner_id
    where c.id=target and c.kind='reverse' and c.partner_id=partner and c.superseded_at is null
      and c.status not in ('declined','received') and r.status='approved')
$$;

create function public.core_lp3_evidence_access(path text) returns boolean
language plpgsql stable security definer set search_path='' as $$
declare parts text[]:=string_to_array(path,'/'); partner uuid:=public.core_lp2_partner();
begin
  if partner is null or cardinality(parts) is distinct from 5 or parts[1] is distinct from auth.uid()::text or parts[2]<>'lp3'
    or not (parts[4] ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
      and parts[5] ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$') then return false; end if;
  return case parts[3]
    when 'proof' then public.core_lp3_delivery_current(parts[4]::uuid,partner)
    when 'exception' then public.core_lp3_delivery_current(parts[4]::uuid,partner)
    when 'reverse' then public.core_lp3_reverse_current(parts[4]::uuid,partner)
    else false end;
end
$$;

alter policy logistics_read_guard on storage.objects using (
  bucket_id<>'logistics-evidence' or public.core_can_manage_orders() or public.core_lp3_evidence_access(name));
alter policy logistics_insert_guard on storage.objects with check (
  bucket_id<>'logistics-evidence' or (public.core_can_manage_orders() and (storage.foldername(name))[1]=auth.uid()::text)
  or public.core_lp3_evidence_access(name));
create function public.core_lp3_image_metadata(meta jsonb) returns boolean
language sql immutable set search_path='' as $$
  select coalesce(meta->>'mimetype' in ('image/jpeg','image/png','image/webp')
    and case when meta->>'size' ~ '^[0-9]{1,10}$' then (meta->>'size')::bigint between 1 and 10485760 else false end,false)
$$;
-- Storage can issue an initial metadata-free reservation. The bucket enforces the transport cap,
-- and finalized Storage metadata is checked again before it can become evidence.
create policy lp3_evidence_upload on storage.objects for insert to authenticated with check (
  bucket_id='logistics-evidence' and public.core_lp3_evidence_access(name)
  and (metadata is null or public.core_lp3_image_metadata(metadata)));
create policy lp3_evidence_preview on storage.objects for select to authenticated using (
  bucket_id='logistics-evidence' and public.core_lp3_evidence_access(name));

create function public.core_lp3_check_evidence(path text,kind text,target uuid) returns void
language plpgsql security definer set search_path='' as $$
declare meta jsonb;
begin
  if path is null or split_part(path,'/',3)<>kind or split_part(path,'/',4)<>target::text
    or not public.core_lp3_evidence_access(path) then raise exception 'Upload evidence for this assignment first'; end if;
  select metadata into meta from storage.objects where bucket_id='logistics-evidence' and name=path;
  if not found or not public.core_lp3_image_metadata(meta) then
    raise exception 'Evidence must be a JPEG, PNG or WebP image up to 10 MB';
  end if;
end
$$;

alter function public.core_schedule_local_return(uuid,uuid,text,timestamptz) rename to core_lp3_schedule_base;
revoke all on function public.core_lp3_schedule_base(uuid,uuid,text,timestamptz) from public,anon,authenticated,service_role;
create function public.core_schedule_local_return(target uuid,partner uuid,reference text default null,pickup_at timestamptz default null)
returns void language plpgsql security definer set search_path='' as $$
declare r public.return_requests; c public.core_lp3_cases; replacement boolean;
begin
  perform public.require_vendor_admin();
  select * into strict r from public.return_requests where id=target;
  perform 1 from public.orders where id=r.order_id for update;
  select * into strict r from public.return_requests where id=target for update;
  select * into c from public.core_lp3_cases where return_id=target and superseded_at is null for update;
  replacement:=c.id is null or c.partner_id<>partner or c.status='declined'
    or r.reverse_scheduled_at is distinct from pickup_at
    or (nullif(btrim(reference),'') is not null and r.reverse_tracking_reference is distinct from btrim(reference));
  if c.id is not null and replacement then
    if c.status in ('collected','reverse_transit','reverse_handover','received') then
      raise exception 'A collected return cannot be reassigned';
    end if;
    update public.core_lp3_cases set superseded_at=clock_timestamp() where id=c.id;
  end if;
  perform public.core_lp3_schedule_base(target,partner,reference,pickup_at);
  if replacement and exists(select from public.core_lp2_settings where singleton and enabled)
    and exists(select from public.core_lp2_enrolled_partners e join public.delivery_partners p on p.id=e.partner_id
    where p.id=partner and p.active and p.suspended_at is null) then
    insert into public.core_lp3_cases(kind,return_id,partner_id,status,details)
    values('reverse',target,partner,'assigned',jsonb_build_object('scheduled_at',pickup_at,'tracking_number',
      (select rr.reverse_tracking_reference from public.return_requests rr where rr.id=target))) returning * into c;
    insert into public.core_lp3_events(operation,case_id,actor,action,previous_state,new_state,request)
      values(gen_random_uuid(),c.id,auth.uid(),'schedule','{}',to_jsonb(c),'{}');
  end if;
end
$$;

create function public.core_lp3_guard_shipment() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if old.manual_status is not distinct from new.manual_status then return new; end if;
  if exists(select from public.core_lp3_cases c join public.core_lp2_assignments a on a.id=c.assignment_id
    where a.shipment_id=new.id and a.superseded_at is null
      and ((c.kind='proof' and c.status in ('submitted','rejected','correction') and new.manual_status='delivered')
        or (c.kind='exception' and c.status in ('reported','investigating','rto_authorized','rto_acknowledged','rto_transit','rto_handover')
          and new.manual_status<>'delivery_exception'))) then
    raise exception 'Complete the pending logistics review before changing this parcel';
  end if;
  return new;
end
$$;
create trigger core_lp3_guard_shipment before update of manual_status on public.shipments
for each row execute function public.core_lp3_guard_shipment();

create function public.core_lp3_guard_return() returns trigger
language plpgsql security definer set search_path='' as $$
declare state text;
begin
  select status into state from public.core_lp3_cases where return_id=new.id and superseded_at is null;
  if state is null then return new; end if;
  if (new.reverse_scheduled_at,new.reverse_carrier,new.reverse_tracking_reference) is distinct from
      (old.reverse_scheduled_at,old.reverse_carrier,old.reverse_tracking_reference) then
    raise exception 'Use the assigned return workflow to reschedule this pickup';
  end if;
  if (new.reverse_picked_up_at is distinct from old.reverse_picked_up_at and state<>'collected')
    or (new.status='received' and old.status<>'received' and state<>'received')
    or (new.status='cancelled' and old.status<>'cancelled' and state in ('collected','reverse_transit','reverse_handover','received')) then
    raise exception 'Verify the return custody steps in the assigned return workflow';
  end if;
  return new;
end
$$;
create trigger core_lp3_guard_return before update of status,reverse_scheduled_at,reverse_carrier,reverse_tracking_reference,reverse_picked_up_at
on public.return_requests for each row execute function public.core_lp3_guard_return();

create function public.core_lp3_action(target uuid, kind text, operation uuid, action text, version integer, details jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare c public.core_lp3_cases; s public.shipments; a public.core_lp2_assignments; r public.return_requests;
  order_id uuid; owner_partner uuid; previous public.core_lp3_events; state_before jsonb; state_after jsonb;
  staff boolean; note text:=nullif(btrim(details->>'note'),''); path text:=nullif(details->>'evidence_path','');
  moment timestamptz; message text; update_status text; next_status text; reason text;
  request_body jsonb:=jsonb_build_object('version',version,'details',details);
begin
  if operation is null or version is null or version<0 or kind is null or kind not in ('proof','exception','reverse')
    or action is null or jsonb_typeof(details) is distinct from 'object' or octet_length(details::text)>6000
    or coalesce(length(note),0)>1200 then raise exception 'Invalid logistics action'; end if;
  staff:=action in ('approve','reject','correction','reattempt','investigate','rto_authorize','rto_receive','reverse_receive');
  if staff then
    if not public.core_can_manage_orders() then raise exception 'Warehouse MFA required' using errcode='42501'; end if;
  else
    owner_partner:=public.core_lp2_partner();
    if owner_partner is null then raise exception 'Active operational membership and MFA required' using errcode='42501'; end if;
  end if;

  if kind='reverse' then
    select * into c from public.core_lp3_cases x where x.id=target and x.kind='reverse'
      and (staff or x.partner_id=owner_partner);
    select * into r from public.return_requests x where x.id=c.return_id;
    order_id:=r.order_id;
  else
    if staff then
      select * into c from public.core_lp3_cases x where x.id=target and x.kind=core_lp3_action.kind;
    end if;
    select * into a from public.core_lp2_assignments x where x.id=case when staff then c.assignment_id else target end
      and (staff or x.partner_id=owner_partner);
    select * into s from public.shipments x where x.id=a.shipment_id;
    order_id:=s.order_id;
  end if;
  if order_id is null then raise exception 'Logistics case unavailable' using errcode='PT404'; end if;
  perform 1 from public.orders o where o.id=order_id for update;
  if not staff then perform public.core_lp3_lock_partner(owner_partner); end if;

  if kind='reverse' then
    select * into strict c from public.core_lp3_cases x where x.id=target for update;
    select * into strict r from public.return_requests x where x.id=c.return_id for update;
    if c.superseded_at is not null or not exists(select from public.core_logistics_reverse lr
      where lr.return_id=r.id and lr.partner_id=c.partner_id) then raise exception 'Return assignment changed' using errcode='PT409'; end if;
  else
    select * into strict a from public.core_lp2_assignments x where x.id=a.id for update;
    select * into strict s from public.shipments x where x.id=a.shipment_id;
    if a.superseded_at is not null then raise exception 'Delivery assignment changed' using errcode='PT409'; end if;
    select * into c from public.core_lp3_cases x where x.assignment_id=a.id and x.kind=core_lp3_action.kind for update;
    if not staff and c.id is null then
      if version<>0 or not public.core_lp3_delivery_current(a.id,owner_partner) then
        raise exception 'Delivery assignment is no longer active' using errcode='PT409';
      end if;
      insert into public.core_lp3_cases(kind,assignment_id,partner_id,status)
      values(kind,a.id,a.partner_id,'new') returning * into c;
    end if;
  end if;
  select * into previous from public.core_lp3_events e where e.operation=core_lp3_action.operation;
  if found then
    if (previous.case_id,previous.actor,previous.action,previous.request) is distinct from
      (c.id,auth.uid(),action,request_body) then raise exception 'Operation reference already used' using errcode='PT409'; end if;
    return previous.new_state;
  end if;
  if c.id is null or c.revision<>version then raise exception 'Logistics case changed. Refresh and retry.' using errcode='PT409'; end if;
  if kind='reverse' then
    if r.status<>'approved' or not public.core_lp3_reverse_current(c.id,c.partner_id) then
      raise exception 'Return pickup is no longer active' using errcode='PT409'; end if;
  elsif not public.core_lp3_delivery_current(a.id,a.partner_id) then
    raise exception 'Delivery assignment is no longer active' using errcode='PT409';
  end if;
  state_before:=to_jsonb(c);
  if staff and coalesce(length(note),0)<4 then raise exception 'Enter a staff decision note'; end if;
  if path is not null and action not in ('submit','report','collect','rto_handover','reverse_handover') then
    raise exception 'Evidence is unavailable for this action';
  end if;

  case kind
    when 'proof' then
      if action='submit' and c.status in ('new','rejected','correction') then
        if s.manual_status<>'out_for_delivery' or exists(select from public.core_lp3_cases x
          where x.assignment_id=a.id and x.kind='exception' and x.status not in ('reattempt','rto_received')) then
          raise exception 'The parcel must be out for delivery with no open exception';
        end if;
        moment:=nullif(details->>'delivered_at','')::timestamptz;
        if moment is null or moment<s.shipped_at or moment>clock_timestamp() or details->>'acknowledged' is distinct from 'true'
          or coalesce(details->>'method','') not in ('recipient','authorized_recipient','authorized_location')
          or coalesce(details->>'evidence_type','') not in ('photo','signature') then
          raise exception 'Enter delivery time, delivery method, recipient acknowledgment and evidence type';
        end if;
        perform public.core_lp3_check_evidence(path,kind,a.id);
        c.details:=jsonb_build_object('delivered_at',moment,'method',details->>'method','acknowledged',true,
          'evidence_type',details->>'evidence_type','note',note);
        next_status:='submitted';
      elsif c.status='submitted' and action in ('approve','reject','correction') then
        next_status:=case action when 'approve' then 'verified' when 'reject' then 'rejected' else 'correction' end;
        c.details:=c.details||jsonb_build_object('review_note',note);
        if action='approve' then
          select e.evidence_path into path from public.core_lp3_events e where e.case_id=c.id and e.action='submit'
          order by e.occurred_at desc,e.operation limit 1;
          if path is null or not exists(select from storage.objects where bucket_id='logistics-evidence' and name=path) then
            raise exception 'Submitted proof is unavailable';
          end if;
          insert into public.core_logistics_evidence(shipment_id,kind,object_path,actor)
            values(s.id,'delivery',path,auth.uid());
          path:=null;
          update_status:='delivered';
          message:='Factory1800 verified delivery of your parcel.';
        end if;
      end if;
    when 'exception' then
      if action='report' and c.status in ('new','reattempt') then
        reason:=details->>'reason';
        moment:=nullif(details->>'attempted_at','')::timestamptz;
        if reason is null or reason not in ('customer_unavailable','incorrect_address','refused','delay','operational_issue','damaged','lost','other')
          or moment is null or moment<s.shipped_at or moment>clock_timestamp()
          or moment<=nullif(c.details->>'attempted_at','')::timestamptz or coalesce(length(note),0)<4
          or exists(select from public.core_lp3_cases x where x.assignment_id=a.id and x.kind='proof' and x.status='submitted')
          then raise exception 'Enter the attempt time, exception reason and details for an active parcel'; end if;
        if path is not null or reason in ('damaged','lost') then perform public.core_lp3_check_evidence(path,kind,a.id); end if;
        insert into public.core_logistics_exceptions(shipment_id,reason,note,actor)
        values(s.id,reason,note,auth.uid()) returning id into c.exception_id;
        c.attempt:=c.attempt+1;
        c.details:=jsonb_build_object('reason',reason,'attempted_at',moment,'note',note);
        next_status:='reported';
      elsif c.status in ('reported','investigating') and action in ('investigate','reattempt','rto_authorize') then
        c.details:=c.details||jsonb_build_object('review_note',note);
        case action
          when 'investigate' then
            next_status:='investigating';
            message:='Factory1800 is reviewing a delivery issue.';
            update_status:='delivery_failed';
          when 'reattempt' then
            if (details->>'retry_on')::date is null or (details->>'retry_on')::date < (now() at time zone 'Asia/Kolkata')::date then
              raise exception 'Enter a valid reattempt date';
            end if;
            next_status:='reattempt';
            c.details:=c.details||jsonb_build_object('retry_on',details->>'retry_on');
            update public.core_logistics_exceptions set retry_on=(details->>'retry_on')::date,resolved_at=now(),resolved_by=auth.uid() where id=c.exception_id;
            message:='Factory1800 is arranging another delivery attempt.';
            if s.manual_status='delivery_exception' then update_status:='out_for_delivery'; end if;
          when 'rto_authorize' then
            next_status:='rto_authorized';
            c.details:=c.details||jsonb_build_object('return_instructions',note);
            update_status:='delivery_failed';
            message:='Your parcel is being returned to Factory1800.';
        end case;
      elsif (c.status,action) in (('rto_authorized','rto_acknowledge'),('rto_acknowledged','rto_transit'),
        ('rto_transit','rto_handover'),('rto_handover','rto_receive')) then
        next_status:=case action when 'rto_acknowledge' then 'rto_acknowledged'
          when 'rto_receive' then 'rto_received' else action end;
        if action='rto_handover' and path is not null then perform public.core_lp3_check_evidence(path,kind,a.id); end if;
        if action='rto_receive' then
          update_status:='returned_to_warehouse';
          message:='Factory1800 received your parcel back at the warehouse.';
          update public.core_logistics_exceptions set resolved_at=now(),resolved_by=auth.uid() where id=c.exception_id;
        end if;
      end if;
    when 'reverse' then
      if c.status='assigned' and action in ('accept','decline') then
        if action='decline' and coalesce(length(note),0)<4 then raise exception 'Enter a decline reason'; end if;
        next_status:=case action when 'accept' then 'accepted' else 'declined' end;
      elsif c.status in ('accepted','available') and action='available' then
        moment:=nullif(details->>'pickup_at','')::timestamptz;
        if moment is null or moment<=clock_timestamp() then raise exception 'Enter a future pickup time'; end if;
        c.details:=c.details||jsonb_build_object('pickup_at',moment);
        next_status:='available';
      elsif c.status in ('accepted','available') and action='collect' then
        perform public.core_lp3_check_evidence(path,kind,c.id);
        next_status:='collected';
        message:='Your approved return was collected.';
      elsif (c.status,action) in (('collected','reverse_transit'),('reverse_transit','reverse_handover'),('reverse_handover','reverse_receive')) then
        next_status:=case action when 'reverse_receive' then 'received' else action end;
        if action='reverse_transit' then message:='Your return is in transit to Factory1800.'; end if;
        if action='reverse_handover' and path is not null then perform public.core_lp3_check_evidence(path,kind,c.id); end if;
        if action='reverse_receive' then message:='Factory1800 verified warehouse receipt of your return.'; end if;
      end if;
  end case;
  if next_status is null then raise exception 'This logistics action is unavailable for the current status' using errcode='PT409'; end if;
  update public.core_lp3_cases x set status=next_status,revision=x.revision+1,attempt=c.attempt,
    exception_id=c.exception_id,details=c.details,updated_at=clock_timestamp() where x.id=c.id returning to_jsonb(x) into state_after;
  if update_status is not null and not (update_status='delivery_failed' and s.manual_status='delivery_exception') then
    perform public.core_fulfilment_operation(s.order_id,operation,'shipment_status',
      jsonb_build_object('package_id',s.package_id,'status',update_status,'note',note,'public_update',message));
  elsif kind='exception' and message is not null then
    update public.core_manual_shipment_details set public_update=message,updated_at=clock_timestamp(),updated_by=auth.uid()
      where shipment_id=s.id;
  end if;
  if kind='reverse' and action='collect' then
    update public.return_requests set reverse_picked_up_at=clock_timestamp(),updated_at=clock_timestamp()
    where id=r.id and reverse_picked_up_at is null;
    if not found then raise exception 'Return collection was already recorded'; end if;
  elsif kind='reverse' and action='reverse_receive' then
    perform public.review_return(r.id,'received',note);
  end if;
  insert into public.core_lp3_events(operation,case_id,actor,action,previous_state,new_state,request,evidence_path,customer_message)
  values(operation,c.id,auth.uid(),action,state_before,state_after,request_body,path,message);
  insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
  values(auth.uid(),'logistics.lp3_'||action,case when kind='reverse' then 'return_requests' else 'shipments' end,
    coalesce(r.id,s.id)::text,jsonb_build_object('status',state_before->'status'),
    jsonb_build_object('status',next_status,'case_id',c.id,'operation',operation));
  return state_after;
end
$$;

-- Keep legacy exception actions available for staff records outside LP3.
alter function public.core_logistics_shipment(uuid,text,jsonb) rename to core_lp3_shipment_base;
revoke all on function public.core_lp3_shipment_base(uuid,text,jsonb) from public,anon,authenticated,service_role;
create function public.core_logistics_shipment(target uuid,action text default 'read',details jsonb default '{}') returns jsonb
language plpgsql security definer set search_path='' as $$
begin
  if not public.core_can_manage_orders() then
    raise exception 'Logistics authorization and MFA required' using errcode='42501';
  end if;
  if action='resolve' then
    perform 1 from public.orders o join public.shipments s on s.order_id=o.id where s.id=target for update of o;
    if exists(select from public.core_lp3_cases c join public.core_logistics_exceptions e on e.id=c.exception_id
      where e.shipment_id=target and e.id::text=details->>'id' and c.status not in ('reattempt','rto_received')) then
      raise exception 'Use the partner exception review to resolve this report';
    end if;
  end if;
  return public.core_lp3_shipment_base(target,action,details);
end
$$;
revoke all on function public.core_logistics_shipment(uuid,text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.core_logistics_shipment(uuid,text,jsonb) to authenticated;

create function public.core_lp3_partner_cases(kind text, target uuid default null, page integer default 1, status text default '')
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare partner uuid:=public.core_lp2_partner();
begin
  if partner is null then raise exception 'Active operational membership and MFA required' using errcode='42501'; end if;
  if kind not in ('proof','exception','reverse') or page not between 1 and 10000 or length(status)>30 then
    raise exception 'Invalid case filters';
  end if;
  return (with available as materialized (
    select c.*,a.shipment_id,s.tracking_number,r.reverse_tracking_reference,r.status return_status,
      o.order_number,o.shipping_address,o.phone,r.reverse_scheduled_at,
      case when c.kind='reverse' then public.core_lp3_reverse_current(c.id,partner)
        else public.core_lp3_delivery_current(c.assignment_id,partner) end is_current
    from public.core_lp3_cases c left join public.core_lp2_assignments a on a.id=c.assignment_id
    left join public.shipments s on s.id=a.shipment_id left join public.return_requests r on r.id=c.return_id
    join public.orders o on o.id=coalesce(s.order_id,r.order_id)
    where c.kind=core_lp3_partner_cases.kind and c.partner_id=partner
      and (target is null or coalesce(c.assignment_id,c.id)=target)
      and (core_lp3_partner_cases.status='' or c.status=core_lp3_partner_cases.status)
  ), visible as (select * from available order by updated_at desc,id offset (page-1)*25 limit 25)
  select jsonb_build_object('count',(select count(*) from available),'rows',coalesce((select jsonb_agg(jsonb_build_object(
    'id',v.id,'assignment_id',v.assignment_id,'kind',v.kind,'status',case
      when v.superseded_at is not null then 'reassigned' when v.return_status='cancelled' then 'cancelled' else v.status end,
    'revision',v.revision,'attempt',v.attempt,'current',v.is_current,'updated_at',v.updated_at,
    'tracking_number',coalesce(v.tracking_number,v.details->>'tracking_number'),'order_number',v.order_number,
    'scheduled_at',v.reverse_scheduled_at,'pickup_at',v.details->'pickup_at','retry_on',v.details->'retry_on',
    'return_instructions',case when v.is_current then v.details->>'return_instructions' end,
    'review_note',case when v.is_current and v.kind='proof' then v.details->>'review_note' end,
    'recipient',case when v.is_current and v.kind='reverse' and v.status in ('accepted','available') then
      jsonb_strip_nulls(jsonb_build_object('name',v.shipping_address->>'recipient_name',
        'phone',coalesce(v.shipping_address->>'phone',v.phone),'line1',v.shipping_address->>'line1',
        'line2',v.shipping_address->>'line2','city',v.shipping_address->>'city',
        'state',v.shipping_address->>'state','postal_code',v.shipping_address->>'postal_code')) end,
    'items',case when v.kind='reverse' and v.is_current then (select coalesce(jsonb_agg(jsonb_build_object(
      'product',i.product_name,'quantity',l.quantity) order by l.item_id),'[]') from public.core_return_lines l
      join public.order_items i on i.id=l.item_id where l.return_id=v.return_id) end,
    'history',(select coalesce(jsonb_agg(jsonb_build_object('action',e.action,'at',e.occurred_at,
      'evidence_path',case when v.is_current and e.actor=auth.uid() then e.evidence_path end) order by e.occurred_at desc),'[]')
      from public.core_lp3_events e where e.case_id=v.id)
  ) order by v.updated_at desc,v.id) from visible v),'[]')));
end
$$;

create function public.core_lp3_admin_cases(kind text,target uuid default null,page integer default 1,status text default '')
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if not public.core_can_manage_orders() then raise exception 'Warehouse MFA required' using errcode='42501'; end if;
  if kind not in ('proof','exception','reverse') or page not between 1 and 10000 or length(status)>30 then raise exception 'Invalid case filters'; end if;
  return (with cases as materialized (
    select c.*,s.id shipment_id,s.package_id,o.id order_id,o.order_number,p.name partner,
      coalesce(s.tracking_number,c.details->>'tracking_number') tracking_number,
      case when c.kind='reverse' then public.core_lp3_reverse_current(c.id,c.partner_id)
        else public.core_lp3_delivery_current(c.assignment_id,c.partner_id) end is_current
    from public.core_lp3_cases c left join public.core_lp2_assignments a on a.id=c.assignment_id
    left join public.shipments s on s.id=a.shipment_id left join public.return_requests r on r.id=c.return_id
    join public.orders o on o.id=coalesce(s.order_id,r.order_id) join public.delivery_partners p on p.id=c.partner_id
    where c.kind=core_lp3_admin_cases.kind and (target is null or coalesce(s.id,r.id)=target)
      and (core_lp3_admin_cases.status='' or c.status=core_lp3_admin_cases.status)
  ), visible as (select * from cases order by updated_at desc,id offset (page-1)*25 limit 25)
  select jsonb_build_object('count',(select count(*) from cases),'rows',coalesce((select jsonb_agg(to_jsonb(v)||
    jsonb_build_object('history',(select coalesce(jsonb_agg(to_jsonb(e) order by e.occurred_at desc),'[]')
    from public.core_lp3_events e where e.case_id=v.id)) order by v.updated_at desc,v.id) from visible v),'[]')));
end
$$;

alter function public.track_my_order(text) rename to core_lp3_tracking_base;
revoke all on function public.core_lp3_tracking_base(text) from public,anon,authenticated,service_role;
create function public.track_my_order(p_order_number text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare original jsonb; target uuid;
begin
  original:=public.core_lp3_tracking_base(p_order_number);
  select o.id into target from public.orders o where o.user_id=auth.uid() and o.order_number=upper(btrim(p_order_number));
  if target is null or original is null then return original; end if;
  return original||jsonb_build_object('return_tracking',coalesce((
    select jsonb_agg(jsonb_build_object('reference',r.reverse_tracking_reference,
      'status',r.status,'updates',coalesce((select jsonb_agg(jsonb_build_object('at',e.occurred_at,'message',e.customer_message)
        order by e.occurred_at) from public.core_lp3_cases c join public.core_lp3_events e on e.case_id=c.id
        where c.return_id=r.id and e.customer_message is not null),'[]')) order by r.created_at desc)
    from public.return_requests r where r.order_id=target and r.user_id=auth.uid() and r.reverse_scheduled_at is not null
  ),'[]'));
end
$$;

revoke all on function public.core_lp3_lock_partner(uuid),public.core_lp3_delivery_current(uuid,uuid),
  public.core_lp3_reverse_current(uuid,uuid),public.core_lp3_evidence_access(text),public.core_lp3_check_evidence(text,text,uuid),
  public.core_lp3_guard_shipment(),public.core_lp3_guard_return(),public.core_schedule_local_return(uuid,uuid,text,timestamptz),
  public.core_lp3_action(uuid,text,uuid,text,integer,jsonb),public.core_lp3_partner_cases(text,uuid,integer,text),
  public.core_lp3_admin_cases(text,uuid,integer,text),public.track_my_order(text)
  from public,anon,authenticated,service_role;
revoke all on function public.core_lp3_image_metadata(jsonb) from public,anon,authenticated,service_role;
grant execute on function public.core_lp3_image_metadata(jsonb) to authenticated;
grant execute on function public.core_lp3_evidence_access(text) to anon,authenticated;
grant execute on function public.core_schedule_local_return(uuid,uuid,text,timestamptz),
  public.core_lp3_action(uuid,text,uuid,text,integer,jsonb),public.core_lp3_partner_cases(text,uuid,integer,text),
  public.core_lp3_admin_cases(text,uuid,integer,text),public.track_my_order(text) to authenticated;
commit;
