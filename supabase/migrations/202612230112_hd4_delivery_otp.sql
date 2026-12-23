begin;

create table public.core_hd4_settings (
  singleton boolean primary key default true check(singleton),
  automatic_confirmation boolean not null default false,
  verification_key bytea not null default extensions.gen_random_bytes(32) check(octet_length(verification_key)=32)
);
insert into public.core_hd4_settings default values;

create table public.core_hd4_challenges (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id),
  shipment_id uuid not null references public.shipments(id),
  customer_id uuid not null references auth.users(id),
  assignment_id uuid not null references public.core_lp2_assignments(id),
  verifier bytea not null,
  issued_at timestamptz not null,
  expires_at timestamptz not null check(expires_at>issued_at),
  invalidated_at timestamptz,
  used_at timestamptz,
  used_operation uuid unique,
  failures integer not null default 0 check(failures between 0 and 5),
  proof_id uuid references public.core_lp3_cases(id),
  proof_revision integer,
  unique(shipment_id,verifier)
);
create index core_hd4_challenge_history on public.core_hd4_challenges(shipment_id,issued_at desc);
create unique index core_hd4_one_current on public.core_hd4_challenges(shipment_id)
where invalidated_at is null and used_at is null;

create table public.core_hd4_checks (
  operation uuid primary key,
  actor uuid not null references auth.users(id),
  assignment_id uuid not null references public.core_lp2_assignments(id),
  shipment_id uuid not null references public.shipments(id),
  tried_at timestamptz not null,
  submission bytea not null,
  result text check(result in ('invalid','locked','review_pending','photo_required','delivered'))
);
create index core_hd4_attempt_history on public.core_hd4_checks(shipment_id,tried_at);

alter table public.core_hd4_settings enable row level security;
alter table public.core_hd4_challenges enable row level security;
alter table public.core_hd4_checks enable row level security;
revoke all on public.core_hd4_settings,public.core_hd4_challenges,public.core_hd4_checks from public,anon,authenticated,service_role;

-- 16,000,000 is the largest multiple of 1,000,000 in the 24-bit range.
create function public.core_hd4_code() returns text
language plpgsql volatile set search_path='' as $$
declare entropy bytea; draw integer;
begin
  loop
    entropy:=extensions.gen_random_bytes(3);
    draw:=get_byte(entropy,0)*65536+get_byte(entropy,1)*256+get_byte(entropy,2);
    exit when draw<16000000;
  end loop;
  return lpad((draw%1000000)::text,6,'0');
end
$$;

create function public.core_hd4_digest(parcel uuid,code text) returns bytea
language sql stable set search_path='' as $$
  select extensions.hmac(convert_to('factory1800:delivery-otp:v1:'||parcel::text||':'||code,'UTF8'),
    verification_key,'sha256') from public.core_hd4_settings where singleton
$$;

-- Compare fixed-length HMAC outputs without exiting on the first differing byte.
create function public.core_hd4_matches(expected bytea,submitted bytea) returns boolean
language plpgsql immutable strict set search_path='' as $$
declare mismatch integer:=0;
begin
  for position in 0..31 loop
    mismatch:=mismatch | (get_byte(expected,position) # get_byte(submitted,position));
  end loop;
  return mismatch=0;
end
$$;

create function public.core_hd4_eligible(target uuid) returns boolean
language sql stable set search_path='' as $$
  select exists(
    select from public.core_lp2_assignments a
    join public.shipments s on s.id=a.shipment_id
    join public.orders o on o.id=s.order_id
    join public.core_hd1_riders rider on rider.partner_id=a.partner_id and rider.user_id<>o.user_id
    join public.delivery_partners p on p.id=a.partner_id and p.active and p.suspended_at is null
    join public.core_logistics_applications application on application.user_id=rider.user_id
      and application.partner_id=p.id and application.status='approved'
    join auth.users rider_auth on rider_auth.id=rider.user_id and rider_auth.email_confirmed_at is not null
      and lower(btrim(rider_auth.email))=application.email
    join public.core_lp2_enrolled_partners enrolled on enrolled.partner_id=p.id
    join public.core_lp2_settings pilot on pilot.singleton and pilot.enabled
    where a.id=target and s.manual_status='out_for_delivery'
      and public.core_lp3_delivery_current(a.id,a.partner_id)
      and exists(select from public.core_fulfilment_events e where e.order_id=o.id
        and e.action='shipment_status' and e.details->>'status'='handed_over' and e.details->>'package_id'=s.package_id::text)
      and not exists(select from public.core_lp3_cases c where c.assignment_id=a.id and
        ((c.kind='proof' and c.status in ('submitted','verified')) or
          (c.kind='exception' and c.status not in ('reattempt','rto_received'))))
      and not exists(select from public.core_hd4_challenges h where h.assignment_id=a.id
        and h.used_at is not null and h.proof_id is null)
  )
$$;

-- Only eligible parcel references and cooldown metadata are exposed on the order screen.
create function public.core_hd4_customer_parcels(target uuid) returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'reference',s.tracking_number,
    'next_issue_at',h.issued_at+interval '1 minute') order by s.id),'[]')
  from public.orders o join public.shipments s on s.order_id=o.id
  join public.core_lp2_assignments a on a.shipment_id=s.id and a.superseded_at is null
  left join lateral (select issued_at from public.core_hd4_challenges ch where ch.shipment_id=s.id
    order by issued_at desc limit 1) h on true
  where o.id=target and o.user_id=auth.uid() and public.core_hd4_eligible(a.id)
$$;

create function public.core_hd4_issue(target uuid,parcel uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare customer uuid:=auth.uid(); assignment uuid; otp text; fingerprint bytea; issued timestamptz;
begin
  perform 1 from public.orders where id=target and user_id=customer for update;
  if not found then raise exception 'Delivery code unavailable' using errcode='PT404'; end if;
  select a.id into assignment from public.core_lp2_assignments a join public.shipments s on s.id=a.shipment_id
  where s.id=parcel and s.order_id=target and a.superseded_at is null for update of a;
  if not public.core_hd4_eligible(assignment) then raise exception 'Delivery code unavailable' using errcode='PT404'; end if;
  issued:=clock_timestamp();
  if exists(select from public.core_hd4_challenges h where h.shipment_id=parcel and h.issued_at>issued-interval '1 minute')
    or (select count(*) from public.core_hd4_challenges h where h.shipment_id=parcel and h.issued_at>issued-interval '1 hour')>=4 then
    raise exception 'Delivery code limit reached. Wait before requesting a new code.' using errcode='PT429';
  end if;
  update public.core_hd4_challenges h set invalidated_at=issued
  where h.shipment_id=parcel and h.invalidated_at is null and h.used_at is null;
  loop
    otp:=public.core_hd4_code();
    fingerprint:=public.core_hd4_digest(parcel,otp);
    exit when not exists(select from public.core_hd4_challenges h where h.shipment_id=parcel and h.verifier=fingerprint);
  end loop;
  insert into public.core_hd4_challenges(order_id,shipment_id,customer_id,assignment_id,verifier,issued_at,expires_at)
  values(target,parcel,customer,assignment,fingerprint,issued,issued+interval '10 minutes');
  return jsonb_build_object('code',otp,'expires_at',issued+interval '10 minutes','next_issue_at',issued+interval '1 minute');
end
$$;

-- A parcel returning to delivery must get a new challenge.
create function public.core_hd4_invalidate() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if old.manual_status='out_for_delivery' and new.manual_status is distinct from old.manual_status then
    update public.core_hd4_challenges set invalidated_at=clock_timestamp()
    where shipment_id=new.id and invalidated_at is null and used_at is null;
  end if;
  return new;
end
$$;
create trigger core_hd4_invalidate after update of manual_status on public.shipments
for each row execute function public.core_hd4_invalidate();

-- A pending receipt can authorize only this exact canonical delivery operation.
-- This helper and the underlying fulfilment routines have no client grants.
create function public.core_hd4_auto_authorized(target uuid,request_id uuid,action_name text,payload jsonb) returns boolean
language sql stable security definer set search_path='' as $$
  select action_name='shipment_status' and exists(
    select from public.core_hd4_checks v join public.core_hd4_challenges h on h.used_operation=v.operation
    join public.core_lp2_assignments a on a.id=h.assignment_id and a.id=v.assignment_id
    join public.shipments s on s.id=h.shipment_id and s.id=v.shipment_id
    join public.core_lp3_cases c on c.id=h.proof_id and c.assignment_id=a.id and c.status='verified'
    join public.core_hd4_settings config on config.singleton and config.automatic_confirmation
    join public.core_logistics_preferences policy on policy.singleton and not policy.require_delivery_evidence
    where v.operation=request_id and v.actor=auth.uid() and v.result is null
      and a.partner_id=public.core_lp2_partner() and public.core_lp3_delivery_current(a.id,a.partner_id)
      and s.order_id=target and s.manual_status='out_for_delivery'
      and payload=jsonb_build_object('package_id',s.package_id,'status','delivered',
        'note','Customer delivery code verified','public_update','Your parcel delivery was confirmed.')
  )
$$;

create function public.core_hd4_verify(target uuid,request_id uuid,code text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); partner uuid:=public.core_lp4_partner_required();
  a public.core_lp2_assignments; s public.shipments; o public.orders; h public.core_hd4_challenges;
  prior public.core_hd4_checks; proof public.core_lp3_cases; before_state jsonb; fingerprint bytea;
  tried timestamptz; outcome text; automatic boolean; photo boolean;
begin
  if request_id is null or code is null or code !~ '^[0-9]{6}$' then
    raise exception 'Enter a six-digit delivery code' using errcode='22023';
  end if;
  select s0.* into s from public.core_lp2_assignments a0 join public.shipments s0 on s0.id=a0.shipment_id
    where a0.id=target and a0.partner_id=partner;
  if not found then raise exception 'Delivery assignment unavailable' using errcode='PT404'; end if;
  select * into strict o from public.orders where id=s.order_id for update;
  perform public.core_lp3_lock_partner(partner);
  select * into strict a from public.core_lp2_assignments where id=target for update;
  if a.superseded_at is not null or a.partner_id<>partner then
    raise exception 'Delivery assignment unavailable' using errcode='PT404';
  end if;
  fingerprint:=public.core_hd4_digest(s.id,code);
  select * into prior from public.core_hd4_checks where operation=request_id;
  if found then
    if (prior.actor,prior.assignment_id,prior.submission) is distinct from (actor,target,fingerprint) then
      raise exception 'Operation reference already used' using errcode='PT409';
    end if;
    return jsonb_build_object('status',prior.result);
  end if;
  tried:=clock_timestamp();
  select * into h from public.core_hd4_challenges where shipment_id=s.id and assignment_id=target and customer_id=o.user_id
    order by issued_at desc limit 1 for update;
  if h.used_at is not null then return jsonb_build_object('status','already_used'); end if;
  if not public.core_hd4_eligible(target) then return jsonb_build_object('status','unavailable'); end if;
  if h.id is null or h.invalidated_at is not null then return jsonb_build_object('status','unavailable'); end if;
  if h.expires_at<=tried then return jsonb_build_object('status','expired'); end if;
  if h.failures>=5 or (select count(*) from public.core_hd4_checks v where v.shipment_id=s.id
    and v.tried_at>tried-interval '1 hour' and v.result in ('invalid','locked'))>=10 then
    return jsonb_build_object('status','locked');
  end if;

  insert into public.core_hd4_checks(operation,actor,assignment_id,shipment_id,tried_at,submission)
    values(request_id,actor,target,s.id,tried,fingerprint);
  if not public.core_hd4_matches(h.verifier,fingerprint) then
    update public.core_hd4_challenges set failures=failures+1 where id=h.id;
    outcome:=case when h.failures=4 then 'locked' else 'invalid' end;
  else
    select automatic_confirmation into strict automatic from public.core_hd4_settings where singleton for share;
    select require_delivery_evidence into strict photo from public.core_logistics_preferences where singleton for share;
    if photo then
      outcome:='photo_required';
    else
      select * into proof from public.core_lp3_cases where kind='proof' and assignment_id=target for update;
      if not found then
        insert into public.core_lp3_cases(kind,assignment_id,partner_id,status)
        values('proof',target,partner,'new') returning * into proof;
      end if;
      before_state:=to_jsonb(proof);
      update public.core_lp3_cases set status=case when automatic then 'verified' else 'submitted' end,
        revision=revision+1,details=jsonb_build_object('delivered_at',tried,'evidence_type','delivery_otp'),
        updated_at=tried where id=proof.id returning * into proof;
      insert into public.core_lp3_events(operation,case_id,actor,action,previous_state,new_state,request,customer_message)
      values(request_id,proof.id,actor,'verify_otp',before_state,to_jsonb(proof),'{}',
        case when automatic then null else 'Delivery code verified. Factory1800 is reviewing the parcel confirmation.' end);
      outcome:=case when automatic then 'delivered' else 'review_pending' end;
    end if;
    update public.core_hd4_challenges set used_at=tried,used_operation=request_id,proof_id=proof.id,proof_revision=proof.revision
    where id=h.id;
    if automatic and not photo then
      perform public.core_lp2_admin_fulfilment(o.id,request_id,'shipment_status',jsonb_build_object(
        'package_id',s.package_id,'status','delivered','note','Customer delivery code verified',
        'public_update','Your parcel delivery was confirmed.'));
    end if;
    insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(actor,'logistics.hd4_verified','shipments',s.id::text,jsonb_build_object('operation',request_id,'status',outcome));
  end if;
  update public.core_hd4_checks set result=outcome where operation=request_id;
  return jsonb_build_object('status',outcome);
end
$$;

create function public.core_hd4_assert_review(proof uuid,revision integer,assignment uuid) returns void
language plpgsql set search_path='' as $$
declare photo boolean;
begin
  select require_delivery_evidence into strict photo from public.core_logistics_preferences where singleton for share;
  if photo then raise exception 'Request corrections and collect the required photo or signature evidence'; end if;
  if not exists(select from public.core_hd4_challenges h join public.shipments s on s.id=h.shipment_id
    where h.proof_id=proof and h.proof_revision=revision and h.assignment_id=assignment
      and h.used_at is not null and s.manual_status='out_for_delivery') then raise exception 'Verified delivery code evidence is unavailable'; end if;
end
$$;

-- Extend existing staff proof review and the private canonical authorization gates only.
do $$
declare definition text; needle text; routine regprocedure;
begin
  routine:='public.core_lp3_action(uuid,text,uuid,text,integer,jsonb)'::regprocedure;
  definition:=pg_get_functiondef(routine);
  needle:='          select e.evidence_path into path from public.core_lp3_events';
  if strpos(definition,needle)=0 or (length(definition)-length(replace(definition,needle,'')))<>length(needle)
    or strpos(definition,'          path:=null;')=0 then raise exception 'Review LP3 proof approval before applying HD4'; end if;
  definition:=replace(definition,needle,
    '          if c.details->>''evidence_type''=''delivery_otp'' then
            perform public.core_hd4_assert_review(c.id,c.revision,a.id);
          else
'||needle);
  execute replace(definition,'          path:=null;','          end if;
          path:=null;');

  routine:='public.core_fulfilment_base_operation(uuid,uuid,text,jsonb)'::regprocedure;
  definition:=pg_get_functiondef(routine);
  needle:='and not public.core_lp2_transit_authorized(target,operation,action_name,payload)';
  if (length(definition)-length(replace(definition,needle,'')))<>length(needle) then
    raise exception 'Review canonical shipment authorization before applying HD4';
  end if;
  execute replace(definition,needle,needle||' and not public.core_hd4_auto_authorized(target,operation,action_name,payload)');

  routine:='public.core_lp2_admin_fulfilment(uuid,uuid,text,jsonb)'::regprocedure;
  definition:=pg_get_functiondef(routine);
  needle:='if not public.core_can_manage_orders() then';
  if (length(definition)-length(replace(definition,needle,'')))<>length(needle) then
    raise exception 'Review manual shipment authorization before applying HD4';
  end if;
  execute replace(definition,needle,'if not public.core_can_manage_orders()
    and not public.core_hd4_auto_authorized(target,operation,action_name,payload) then');
end
$$;

revoke all on function public.core_hd4_code(),public.core_hd4_digest(uuid,text),public.core_hd4_matches(bytea,bytea),public.core_hd4_eligible(uuid),
  public.core_hd4_invalidate(),public.core_hd4_auto_authorized(uuid,uuid,text,jsonb),public.core_hd4_assert_review(uuid,integer,uuid),
  public.core_hd4_customer_parcels(uuid),public.core_hd4_issue(uuid,uuid),public.core_hd4_verify(uuid,uuid,text)
  from public,anon,authenticated,service_role;
grant execute on function public.core_hd4_customer_parcels(uuid),public.core_hd4_issue(uuid,uuid),
  public.core_hd4_verify(uuid,uuid,text) to authenticated;

commit;
