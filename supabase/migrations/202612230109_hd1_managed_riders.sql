begin;

alter table public.delivery_partners drop constraint delivery_partners_partner_kind_check;
alter table public.delivery_partners add constraint delivery_partners_partner_kind_check
  check (partner_kind in ('individual','agency','courier','intercity','own','managed_individual_rider'));

create function public.core_hd1_keep_rider_kind() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if old.partner_kind is distinct from new.partner_kind and
    (old.partner_kind='managed_individual_rider' or new.partner_kind='managed_individual_rider') then
    raise exception 'Managed rider type is set during rider approval';
  end if;
  return new;
end
$$;
create trigger core_hd1_keep_rider_kind before update of partner_kind on public.delivery_partners
for each row execute function public.core_hd1_keep_rider_kind();
revoke all on function public.core_hd1_keep_rider_kind() from public, anon, authenticated, service_role;

create table public.core_hd1_cities (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(btrim(name)) between 2 and 100),
  state text not null check (length(btrim(state)) between 2 and 100)
);
create unique index core_hd1_city_name on public.core_hd1_cities(lower(name), lower(state));

create table public.core_hd1_zones (
  id uuid primary key default gen_random_uuid(),
  city_id uuid not null references public.core_hd1_cities(id),
  name text not null check (length(btrim(name)) between 2 and 100),
  pins text[] not null check (cardinality(pins) between 1 and 250),
  unique (id, city_id)
);
create unique index core_hd1_zone_name on public.core_hd1_zones(city_id, lower(name));

create table public.core_hd1_hubs (
  id uuid primary key default gen_random_uuid(),
  zone_id uuid not null references public.core_hd1_zones(id),
  name text not null check (length(btrim(name)) between 2 and 120),
  address text not null check (length(btrim(address)) between 4 and 450),
  opens_at time not null,
  closes_at time not null check (closes_at > opens_at),
  unique (id, zone_id)
);
create unique index core_hd1_hub_name on public.core_hd1_hubs(zone_id, lower(name));

create table public.core_hd1_riders (
  partner_id uuid primary key references public.delivery_partners(id),
  user_id uuid not null unique references public.core_logistics_applications(user_id),
  rider_id bigint generated always as identity unique,
  operating_type text not null default 'managed_individual_rider' check (operating_type = 'managed_individual_rider'),
  vehicle_type text not null check (vehicle_type in ('bicycle','two_wheeler','three_wheeler','car','van')),
  vehicle_registration text not null default '',
  joined_on date not null default ((now() at time zone 'Asia/Kolkata')::date),
  available boolean not null default false,
  zone_id uuid references public.core_hd1_zones(id),
  hub_id uuid,
  updated_at timestamptz not null default clock_timestamp(),
  foreign key (hub_id, zone_id) references public.core_hd1_hubs(id, zone_id),
  check (hub_id is null or zone_id is not null),
  check (vehicle_type = 'bicycle' or vehicle_registration ~ '^[A-Z0-9-]{5,20}$')
);
create index core_hd1_riders_zone on public.core_hd1_riders(zone_id);
create table public.core_hd1_rider_payouts (
  partner_id uuid primary key references public.core_hd1_riders(partner_id),
  beneficiary text not null,
  bank_account text not null,
  ifsc text not null
);
alter table public.core_hd1_cities enable row level security;
alter table public.core_hd1_zones enable row level security;
alter table public.core_hd1_hubs enable row level security;
alter table public.core_hd1_riders enable row level security;
alter table public.core_hd1_rider_payouts enable row level security;
revoke all on public.core_hd1_cities, public.core_hd1_zones, public.core_hd1_hubs, public.core_hd1_riders, public.core_hd1_rider_payouts
  from public, anon, authenticated, service_role;
revoke all on sequence public.core_hd1_riders_rider_id_seq from public, anon, authenticated, service_role;

alter table public.core_logistics_application_documents drop constraint core_logistics_application_documents_kind_check;
alter table public.core_logistics_application_documents add constraint core_logistics_application_documents_kind_check
  check (kind in ('registration','gst','agreement','bank','vehicle','driving_licence','profile_photo'));

create function public.core_hd1_validate_photo() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.kind='profile_photo' and not exists(
    select from storage.objects o where o.bucket_id='logistics-applications' and o.name=new.object_path
      and o.metadata->>'mimetype' in ('image/jpeg','image/png','image/webp')
  ) then raise exception 'Choose a JPEG, PNG or WebP profile photo'; end if;
  return new;
end
$$;
create trigger core_hd1_validate_photo before insert on public.core_logistics_application_documents
for each row execute function public.core_hd1_validate_photo();
revoke all on function public.core_hd1_validate_photo() from public, anon, authenticated, service_role;

-- A recruitment invitation is email-bound like an LP1 invitation but never grants membership.
alter table public.core_logistics_portal_invites alter column partner_id drop not null;
create unique index core_hd1_open_rider_invite on public.core_logistics_portal_invites(email)
where partner_id is null and accepted_at is null and revoked_at is null;

alter function public.core_logistics_portal_profile(jsonb) rename to core_hd1_base_profile;
revoke all on function public.core_hd1_base_profile(jsonb) from public, anon, authenticated, service_role;

create function public.core_logistics_portal_profile(change jsonb default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  result jsonb;
  kind text := change->>'kind';
  vehicle_type text := change->>'vehicle_type';
  registration text := upper(btrim(coalesce(change->>'vehicle_registration','')));
  invited boolean;
  rider jsonb;
begin
  if change is not null then
    if jsonb_typeof(change) is distinct from 'object' or octet_length(change::text)>12000 then
      raise exception 'Invalid partner application';
    end if;
    perform pg_advisory_xact_lock(hashtextextended('hd1-app:'||auth.uid()::text,0));
    if exists(select from public.core_logistics_applications a
      where a.user_id=auth.uid() and
        (a.profile->>'kind'='managed_individual_rider') is distinct from (kind='managed_individual_rider')
        and exists(select from public.core_logistics_application_documents d where d.user_id=a.user_id)) then
      raise exception 'Application type cannot change after verification documents are uploaded' using errcode='PT409';
    end if;
  end if;
  select exists(select from public.core_logistics_portal_invites i
    where i.partner_id is null and i.accepted_by = auth.uid() and i.email = public.core_logistics_portal_identity()) into invited;
  if change is not null and invited and kind is distinct from 'managed_individual_rider' then
    raise exception 'This invitation is for a Factory1800 rider application';
  end if;
  if kind = 'managed_individual_rider' then
    if not coalesce(vehicle_type in ('bicycle','two_wheeler','three_wheeler','car','van'), false)
      or (vehicle_type <> 'bicycle' and registration !~ '^[A-Z0-9-]{5,20}$') then
      raise exception 'Enter a supported vehicle type and registration number';
    end if;
    if vehicle_type = 'bicycle' then registration := ''; end if;
    perform public.core_hd1_base_profile((change - array['gst','capabilities','vehicle','capacity','bank_account','ifsc','beneficiary']) ||
      jsonb_build_object('kind','individual','contact_person',change->>'name'));
    update public.core_logistics_applications set profile = profile ||
      jsonb_build_object('kind',kind,'vehicle_type',vehicle_type,'vehicle_registration',registration)
    where user_id = auth.uid();
    result := public.core_hd1_base_profile();
  else
    result := public.core_hd1_base_profile(change);
  end if;
  if result->'partner' <> 'null'::jsonb then
    select jsonb_build_object('rider_id', 'F18-R-' || r.rider_id, 'vehicle_type', r.vehicle_type,
        'vehicle_registration', r.vehicle_registration, 'available', r.available,
        'city', c.name, 'zone', z.name, 'hub', h.name, 'opens_at', h.opens_at, 'closes_at', h.closes_at,
        'photo_path', (select d.object_path from public.core_logistics_application_documents d
          where d.user_id=r.user_id and d.kind='profile_photo' order by d.created_at desc, d.id limit 1))
      into rider
    from public.core_hd1_riders r
    left join public.core_hd1_zones z on z.id=r.zone_id
    left join public.core_hd1_cities c on c.id=z.city_id
    left join public.core_hd1_hubs h on h.id=r.hub_id
    where r.user_id=auth.uid() and r.partner_id::text=result#>>'{partner,id}';
  end if;
  return result || jsonb_build_object('rider',rider,'rider_invited',invited);
end
$$;

alter function public.core_logistics_portal_accept_invite(uuid) rename to core_hd1_base_accept_invite;
revoke all on function public.core_hd1_base_accept_invite(uuid) from public, anon, authenticated, service_role;

create function public.core_logistics_portal_accept_invite(invitation uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare account_email text := public.core_logistics_portal_identity();
begin
  if account_email is null then raise exception 'Verified partner identity required' using errcode='42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended('hd1-app:'||auth.uid()::text,0));
  if not exists(select from public.core_logistics_portal_invites i where i.id=invitation and i.partner_id is null) then
    if exists(select from public.core_logistics_applications a where a.user_id=auth.uid()
      and a.profile->>'kind'='managed_individual_rider') or exists (
      select from public.core_logistics_portal_invites i join public.core_hd1_riders r on r.partner_id=i.partner_id
      where i.id=invitation
    ) then raise exception 'Managed riders must complete rider review' using errcode='PT409'; end if;
    return public.core_hd1_base_accept_invite(invitation);
  end if;
  if exists(select from public.core_logistics_applications a where a.user_id=auth.uid()
    and (a.partner_id is not null or a.status <> 'pending_verification')) then
    raise exception 'Invitation unavailable for this account' using errcode='PT409';
  end if;
  update public.core_logistics_portal_invites
  set accepted_by=auth.uid(), accepted_at=now()
  where id=invitation and email=account_email and partner_id is null and accepted_at is null
    and revoked_at is null and expires_at>now();
  if not found then raise exception 'Invitation unavailable' using errcode='PT404'; end if;
  insert into public.audit_logs(actor_id,action,table_name,record_id)
  values(auth.uid(),'logistics.rider_invite_accepted','core_logistics_portal_invites',invitation::text);
  return public.core_logistics_portal_profile();
end
$$;

create function public.core_hd1_register_approved_rider() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.status <> 'approved' or new.profile->>'kind' is distinct from 'managed_individual_rider'
    or old.partner_id is not null then return new; end if;

  if new.profile->>'vehicle_type' = 'bicycle' then
    if not exists(select from public.core_logistics_application_documents where user_id=new.user_id
      and kind in ('registration','agreement')) then raise exception 'Review the rider identity document before approval'; end if;
  elsif not exists(select from public.core_logistics_application_documents where user_id=new.user_id and kind='driving_licence')
    or not exists(select from public.core_logistics_application_documents where user_id=new.user_id and kind='vehicle') then
    raise exception 'Review the driving licence and vehicle document before approval';
  end if;

  insert into public.core_hd1_riders(partner_id,user_id,vehicle_type,vehicle_registration)
  values(new.partner_id,new.user_id,new.profile->>'vehicle_type',new.profile->>'vehicle_registration');
  update public.delivery_partners set delivery_type='local_fleet' where id=new.partner_id;
  return new;
end
$$;
create trigger core_hd1_register_rider after update of status on public.core_logistics_applications
for each row execute function public.core_hd1_register_approved_rider();

-- Canonical dispatch still verifies the paid parcel, existing coverage and warehouse permissions.
-- Managed riders additionally require an approved membership and a matching city/zone.
create function public.core_hd1_validate_assignment(partner uuid, destination jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  rider public.core_hd1_riders;
  zone public.core_hd1_zones;
  city public.core_hd1_cities;
begin
  select * into rider from public.core_hd1_riders where partner_id=partner for share;
  if not found then
    if exists(select from public.delivery_partners p where p.id=partner and p.partner_kind='managed_individual_rider') then
      raise exception 'Managed rider setup is incomplete' using errcode='PT409';
    end if;
    return;
  end if;
  select * into zone from public.core_hd1_zones where id=rider.zone_id for share;
  select * into city from public.core_hd1_cities where id=zone.city_id;
  if not coalesce(rider.available and city.id is not null
    and lower(city.name)=lower(btrim(destination->>'city'))
    and lower(city.state)=lower(btrim(destination->>'state'))
    and destination->>'postal_code'=any(zone.pins)
    and exists(select from public.delivery_partners p where p.id=partner and p.active and p.suspended_at is null)
    and exists(select from public.core_logistics_applications a where a.user_id=rider.user_id and a.partner_id=partner
      and a.status='approved'),false) then
    raise exception 'Choose an available rider assigned to this delivery city and PIN zone' using errcode='PT409';
  end if;
end
$$;

-- Admission check runs before the canonical operation so its locks precede the existing registry reads.
alter function public.core_fulfilment_operation(uuid,uuid,text,jsonb) rename to core_hd1_base_fulfilment;
revoke all on function public.core_hd1_base_fulfilment(uuid,uuid,text,jsonb) from public, anon, authenticated, service_role;

create function public.core_fulfilment_operation(target uuid,operation uuid,action_name text,payload jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare destination jsonb;
begin
  if not public.core_can_manage_orders() then raise exception 'Warehouse MFA required' using errcode='42501'; end if;
  if action_name='assign_delivery_partner' then
    select shipping_address into destination from public.orders where id=target for update;
    if not exists(select from public.core_fulfilment_events where operation_id=operation) then
      perform public.core_hd1_validate_assignment((payload->>'partner_id')::uuid, destination);
    end if;
  end if;
  return public.core_hd1_base_fulfilment(target,operation,action_name,payload);
end
$$;

alter function public.core_schedule_local_return(uuid,uuid,text,timestamptz) rename to core_hd1_base_reverse;
revoke all on function public.core_hd1_base_reverse(uuid,uuid,text,timestamptz) from public, anon, authenticated, service_role;

create function public.core_schedule_local_return(target uuid,partner uuid,reference text default null,pickup_at timestamptz default null)
returns void language plpgsql security definer set search_path = '' as $$
declare destination jsonb;
begin
  perform public.require_vendor_admin();
  select o.shipping_address into destination from public.return_requests r join public.orders o on o.id=r.order_id
  where r.id=target for update of o;
  perform public.core_hd1_validate_assignment(partner,destination);
  perform public.core_hd1_base_reverse(target,partner,reference,pickup_at);
end
$$;

revoke all on function public.core_hd1_register_approved_rider(), public.core_hd1_validate_assignment(uuid,jsonb),
  public.core_logistics_portal_profile(jsonb), public.core_logistics_portal_accept_invite(uuid),
  public.core_fulfilment_operation(uuid,uuid,text,jsonb), public.core_schedule_local_return(uuid,uuid,text,timestamptz)
  from public, anon, authenticated, service_role;
grant execute on function public.core_logistics_portal_profile(jsonb), public.core_logistics_portal_accept_invite(uuid),
  public.core_fulfilment_operation(uuid,uuid,text,jsonb), public.core_schedule_local_return(uuid,uuid,text,timestamptz)
  to authenticated;

create function public.core_hd1_admin(action text default 'read', details jsonb default '{}') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  target uuid := nullif(details->>'id','')::uuid;
  parent uuid := nullif(details->>'parent','')::uuid;
  hub uuid := nullif(details->>'hub_id','')::uuid;
  label text := btrim(details->>'name');
  location text := btrim(details->>'address');
  zone_pins text[];
  city public.core_hd1_cities;
  zone public.core_hd1_zones;
  rider public.core_hd1_riders;
  partner public.delivery_partners;
  state_value text;
  invite_email text;
  invite_id uuid;
  rider_status text := details->>'status';
  chosen_vehicle text := details->>'vehicle_type';
  chosen_registration text := upper(btrim(coalesce(details->>'vehicle_registration','')));
  bank_account text := nullif(btrim(details->>'bank_account'),'');
  ifsc text := upper(nullif(btrim(details->>'ifsc'),''));
  beneficiary text := nullif(btrim(details->>'beneficiary'),'');
  availability boolean := coalesce((details->>'available')::boolean,false);
  rider_page integer := coalesce((details->>'page')::integer,1);
  search_term text := left(btrim(coalesce(details->>'search','')),120);
begin
  perform public.require_vendor_admin();
  if jsonb_typeof(details) is distinct from 'object' or octet_length(details::text)>10000
    or rider_page not between 1 and 10000 then raise exception 'Invalid rider request'; end if;

  if action='read' then
    return (with matched as (
      select r.partner_id as id, 'F18-R-'||r.rider_id as rider_code, r.vehicle_type,r.vehicle_registration,r.joined_on,
        r.zone_id,r.hub_id,r.available,r.updated_at,p.updated_at as partner_version,p.name,p.phone,p.email,p.office_address,
        p.city,p.state,a.status as verification_status,
        case when p.suspended_at is not null or a.status='suspended' then 'suspended'
             when p.active then 'active' else 'inactive' end as status,
        right(pp.bank_account,4) as bank_last4
      from public.core_hd1_riders r join public.delivery_partners p on p.id=r.partner_id
      join public.core_logistics_applications a on a.user_id=r.user_id
      left join public.core_hd1_rider_payouts pp on pp.partner_id=r.partner_id
      where (target is null or r.partner_id=target) and
        (search_term='' or strpos(lower(p.name),lower(search_term))>0
          or strpos(lower('F18-R-'||r.rider_id),lower(search_term))>0)
    ), visible as (select * from matched order by name,id limit 25 offset (rider_page-1)*25)
    select jsonb_build_object('riders',coalesce((select jsonb_agg(to_jsonb(visible) order by name,id) from visible),'[]'),
      'count',(select count(*) from matched),
      'cities',coalesce((select jsonb_agg(to_jsonb(c) order by name,state) from public.core_hd1_cities c),'[]'),
      'zones',coalesce((select jsonb_agg(to_jsonb(z) order by name,id) from public.core_hd1_zones z),'[]'),
      'hubs',coalesce((select jsonb_agg(to_jsonb(h) order by name,id) from public.core_hd1_hubs h),'[]')));
  end if;

  if action='applications' then
    return (with matched as (select a.user_id,a.email,a.status,a.updated_at,a.profile->>'name' as name
      from public.core_logistics_applications a where a.profile->>'kind'='managed_individual_rider'),
      visible as (select * from matched order by updated_at desc,user_id limit 50 offset (rider_page-1)*50)
      select jsonb_build_object('count',(select count(*) from matched),
        'rows',coalesce((select jsonb_agg(to_jsonb(visible) order by updated_at desc,user_id) from visible),'[]')));
  end if;

  if action='invite' then
    invite_email:=lower(btrim(details->>'email'));
    if not coalesce(length(invite_email)<=254 and invite_email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$',false) then
      raise exception 'Enter a valid rider email';
    end if;
    if exists(select from public.core_logistics_applications a where a.email=invite_email and a.partner_id is not null) then
      raise exception 'This email already has a logistics membership';
    end if;
    perform pg_advisory_xact_lock(hashtextextended('hd1-rider-invite:'||invite_email,0));
    update public.core_logistics_portal_invites set revoked_at=now() where email=invite_email and partner_id is null
      and accepted_at is null and revoked_at is null;
    insert into public.core_logistics_portal_invites(email,created_by) values(invite_email,auth.uid()) returning id into invite_id;
    insert into public.audit_logs(actor_id,action,table_name,record_id)
    values(auth.uid(),'logistics.rider_invite','core_logistics_portal_invites',invite_id::text);
    return jsonb_build_object('id',invite_id);
  end if;

  if action='city' then
    state_value:=btrim(details->>'state');
    insert into public.core_hd1_cities(name,state) values(label,state_value) returning id into target;
  elsif action='zone' then
    -- Serialise PIN validation across zones in the same city.
    if target is not null then
      select city_id into strict parent from public.core_hd1_zones where id=target;
    end if;
    perform 1 from public.core_hd1_cities where id=parent for update;
    if not found then raise exception 'Choose a configured city'; end if;
    select array_agg(distinct btrim(pin) order by btrim(pin)) into zone_pins from jsonb_array_elements_text(details->'pins') pin;
    if zone_pins is null or cardinality(zone_pins)>250 or exists(select from unnest(zone_pins) pin where pin is null or pin !~ '^[1-9][0-9]{5}$')
      then raise exception 'Enter up to 250 valid PIN codes'; end if;
    if exists(select from public.core_hd1_zones z where z.city_id=parent and z.id is distinct from target and z.pins && zone_pins)
      then raise exception 'One or more PINs already belong to a zone in this city'; end if;
    if target is null then
      insert into public.core_hd1_zones(city_id,name,pins) values(parent,label,zone_pins) returning id into target;
    else
      update public.core_hd1_zones set name=label,pins=zone_pins where id=target;
      update public.delivery_partners p set pins=zone_pins,updated_at=clock_timestamp()
      where exists(select from public.core_hd1_riders r where r.partner_id=p.id and r.zone_id=target);
    end if;
  elsif action='hub' then
    if target is null then
      insert into public.core_hd1_hubs(zone_id,name,address,opens_at,closes_at)
      values(parent,label,location,(details->>'opens_at')::time,(details->>'closes_at')::time) returning id into target;
    else
      update public.core_hd1_hubs set name=label,address=location,
        opens_at=(details->>'opens_at')::time,closes_at=(details->>'closes_at')::time where id=target;
      if not found then raise exception 'Pickup hub unavailable'; end if;
    end if;
  elsif action='rider' then
    select * into strict rider from public.core_hd1_riders where partner_id=target for update;
    if parent is not null then
      select * into strict zone from public.core_hd1_zones where id=parent for share;
      select * into strict city from public.core_hd1_cities where id=zone.city_id;
    end if;
    select * into strict partner from public.delivery_partners where id=target for update;
    if rider.updated_at is distinct from (details->>'version')::timestamptz
      or partner.updated_at is distinct from (details->>'partner_version')::timestamptz then
      raise exception 'Rider changed. Reload before saving.' using errcode='PT409'; end if;
    if not coalesce(rider_status in ('active','inactive','suspended'),false)
      or not coalesce(chosen_vehicle in ('bicycle','two_wheeler','three_wheeler','car','van'),false)
      or (chosen_vehicle<>'bicycle' and chosen_registration !~ '^[A-Z0-9-]{5,20}$')
      or not coalesce(length(label) between 2 and 120 and length(location) between 4 and 450
        and (details->>'phone') ~ '^[+0-9 ()-]{7,24}$',false) then
      raise exception 'Enter valid rider details';
    end if;
    if chosen_vehicle='bicycle' then chosen_registration:=''; end if;
    if rider_status='active' and (parent is null or not exists(select from public.core_logistics_applications a
      join auth.users u on u.id=a.user_id and u.email_confirmed_at is not null and lower(btrim(u.email))=a.email
      where a.user_id=rider.user_id and a.status='approved')) then
      raise exception 'An approved rider with a verified email and an assigned zone is required';
    end if;
    if hub is not null and not exists(select from public.core_hd1_hubs h where h.id=hub and h.zone_id=parent) then
      raise exception 'The pickup hub must belong to the assigned zone';
    end if;
    if (bank_account is not null or ifsc is not null or beneficiary is not null) and
      not coalesce(bank_account ~ '^[0-9]{6,24}$' and ifsc ~ '^[A-Z]{4}0[A-Z0-9]{6}$'
        and length(beneficiary) between 2 and 120,false) then raise exception 'Enter all three valid payout fields'; end if;
    update public.core_hd1_riders set zone_id=parent,hub_id=hub,available=availability and rider_status='active',
      vehicle_type=chosen_vehicle,vehicle_registration=chosen_registration,
      updated_at=clock_timestamp() where partner_id=target;
    update public.delivery_partners p set name=label,contact_person=label,phone=btrim(details->>'phone'),office_address=location,
      city=coalesce(city.name,p.city),state=coalesce(city.state,p.state),pins=coalesce(zone.pins,p.pins),
      active=rider_status='active',suspended_at=case when rider_status='suspended' then coalesce(p.suspended_at,now()) end,
      updated_at=clock_timestamp() where p.id=target;
    if details->>'clear_bank'='true' then
      delete from public.core_hd1_rider_payouts where partner_id=target;
    elsif bank_account is not null then
      insert into public.core_hd1_rider_payouts(partner_id,bank_account,ifsc,beneficiary)
      values(target,bank_account,ifsc,beneficiary)
      on conflict(partner_id) do update set bank_account=excluded.bank_account,ifsc=excluded.ifsc,beneficiary=excluded.beneficiary;
    end if;
  else
    raise exception 'Unknown rider management action';
  end if;

  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
  values(auth.uid(),'logistics.hd1.'||action,'core_hd1_'||case action when 'city' then 'cities' when 'zone' then 'zones'
    when 'hub' then 'hubs' else 'riders' end,target::text,
    case when action='rider' then jsonb_build_object('status',rider_status,'zone_id',parent,'hub_id',hub,
      'available',availability and rider_status='active','payout_details_changed',bank_account is not null or details->>'clear_bank'='true') end);
  return jsonb_build_object('id',target);
end
$$;
revoke all on function public.core_hd1_admin(text,jsonb) from public, anon, authenticated, service_role;
grant execute on function public.core_hd1_admin(text,jsonb) to authenticated;

commit;
