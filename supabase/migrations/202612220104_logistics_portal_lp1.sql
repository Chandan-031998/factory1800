begin;

create table public.core_logistics_applications (
  user_id uuid primary key references auth.users(id),
  email text not null,
  partner_id uuid references public.delivery_partners(id),
  status text not null default 'pending_verification' check(status in ('pending_verification','under_review','approved','rejected','suspended')),
  profile jsonb not null check(jsonb_typeof(profile)='object' and octet_length(profile::text)<=12000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check(status not in ('approved','suspended') or partner_id is not null)
);
create index core_logistics_applications_review on public.core_logistics_applications(status,created_at desc);
create index core_logistics_applications_partner on public.core_logistics_applications(partner_id) where partner_id is not null;

create table public.core_logistics_portal_invites (
  id uuid primary key default gen_random_uuid(),
  email text not null,
  partner_id uuid not null references public.delivery_partners(id),
  created_by uuid not null references auth.users(id),
  expires_at timestamptz not null default now()+interval '7 days',
  accepted_by uuid references auth.users(id),
  accepted_at timestamptz,
  revoked_at timestamptz
);
create unique index core_logistics_one_open_invite on public.core_logistics_portal_invites(partner_id,email)
where accepted_at is null and revoked_at is null;

create table public.core_logistics_application_documents (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id),
  kind text not null check(kind in ('registration','gst','agreement','bank','vehicle')),
  object_path text not null unique,
  created_at timestamptz not null default now()
);
create index core_logistics_application_documents_owner on public.core_logistics_application_documents(user_id);
alter table public.core_logistics_applications enable row level security;
alter table public.core_logistics_portal_invites enable row level security;
alter table public.core_logistics_application_documents enable row level security;
revoke all on public.core_logistics_applications,public.core_logistics_portal_invites,public.core_logistics_application_documents
  from public,anon,authenticated,service_role;

-- A partner login uses a verified Auth identity. Staff privileges and partner membership remain independent.
create function public.core_logistics_portal_identity() returns text
language sql stable security definer set search_path='' as $$
  select lower(btrim(u.email)) from auth.users u
  where u.id=auth.uid() and u.email is not null and u.email_confirmed_at is not null
    and not exists(select from public.user_roles ur join public.roles r on r.id=ur.role_id
      where ur.user_id=u.id and r.code<>'customer')
$$;
revoke all on function public.core_logistics_portal_identity() from public,anon,authenticated,service_role;

create function public.core_logistics_applicant_upload() returns boolean
language sql stable security definer set search_path='' as $$
  select exists(select from public.core_logistics_applications a
    where a.user_id=auth.uid() and a.email=public.core_logistics_portal_identity() and a.status='pending_verification')
$$;
create function public.core_logistics_applicant_document_read(path text) returns boolean
language sql stable security definer set search_path='' as $$
  select public.core_logistics_can_manage_partners() or exists(
    select from public.core_logistics_application_documents d join public.core_logistics_applications a on a.user_id=d.user_id
    where d.object_path=path and d.user_id=auth.uid() and a.email=public.core_logistics_portal_identity()
      and a.status<>'suspended' and (a.partner_id is null or (
        auth.jwt()->>'aal'='aal2' and exists(select from public.delivery_partners p where p.id=a.partner_id and p.suspended_at is null)
      ))
  )
$$;
revoke all on function public.core_logistics_applicant_upload(),public.core_logistics_applicant_document_read(text)
  from public,anon,authenticated,service_role;
grant execute on function public.core_logistics_applicant_upload(),public.core_logistics_applicant_document_read(text) to anon,authenticated;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values
  ('logistics-applications','logistics-applications',false,10485760,array['application/pdf','image/jpeg','image/png','image/webp']);
create policy logistics_applicant_upload on storage.objects for insert to authenticated with check(
  bucket_id='logistics-applications' and public.core_logistics_applicant_upload() and (storage.foldername(name))[1]=auth.uid()::text);
create policy logistics_applicant_read on storage.objects for select to authenticated using(
  bucket_id='logistics-applications' and public.core_logistics_applicant_document_read(name));
create policy logistics_applicant_upload_scope on storage.objects as restrictive for insert to anon,authenticated with check(
  bucket_id<>'logistics-applications' or (public.core_logistics_applicant_upload() and (storage.foldername(name))[1]=auth.uid()::text));
create policy logistics_applicant_read_scope on storage.objects as restrictive for select to anon,authenticated using(
  bucket_id<>'logistics-applications' or public.core_logistics_applicant_document_read(name));
create policy logistics_applicant_update_scope on storage.objects as restrictive for update to anon,authenticated
  using(bucket_id<>'logistics-applications') with check(bucket_id<>'logistics-applications');
create policy logistics_applicant_delete_scope on storage.objects as restrictive for delete to anon,authenticated using(
  bucket_id<>'logistics-applications');

create function public.core_logistics_portal_profile(change jsonb default null) returns jsonb
language plpgsql security definer set search_path='' as $$
declare identity text:=public.core_logistics_portal_identity(); account public.core_logistics_applications;
  partner public.delivery_partners; label text; field text; detail jsonb; normalized_pins text[];
begin
  if identity is null then raise exception 'Verified partner identity required' using errcode='42501'; end if;
  if change is not null then
    if jsonb_typeof(change) is distinct from 'object' or octet_length(change::text)>12000 then raise exception 'Invalid partner application'; end if;
    foreach label in array array['name','contact_person','office_address','city','state'] loop
      if jsonb_typeof(change->label) is distinct from 'string'
        or length(btrim(change->>label)) not between (case when label='office_address' then 4 else 2 end)
          and (case label when 'office_address' then 450 when 'city' then 100 when 'state' then 100 else 120 end)
        then raise exception 'Invalid application field: %',label; end if;
    end loop;
    if not coalesce((change->>'phone') ~ '^[+0-9 ()-]{7,24}$',false)
      or not coalesce(change->>'kind' in ('individual','agency','courier','intercity','own'),false)
      or jsonb_typeof(change->'pins') is distinct from 'array'
      then raise exception 'Enter a valid partner type, phone and serviceable PINs'; end if;
    select array_agg(distinct btrim(pin) order by btrim(pin)) into normalized_pins from jsonb_array_elements_text(change->'pins') pin;
    if normalized_pins is null or cardinality(normalized_pins)>250 or exists(select from unnest(normalized_pins) pin
      where pin is null or pin !~ '^[1-9][0-9]{5}$') then raise exception 'Enter up to 250 valid PIN codes'; end if;
    detail:=jsonb_build_object('pins',normalized_pins);
    foreach field in array array['name','contact_person','phone','office_address','city','state','kind','capabilities','vehicle','capacity','gst','beneficiary','bank_account','ifsc'] loop
      if change ? field then
        if jsonb_typeof(change->field) is distinct from 'string' or length(change->>field)>450 then
          raise exception 'Invalid application field: %',field; end if;
        detail:=detail||jsonb_build_object(field,btrim(change->>field));
      end if;
    end loop;
    insert into public.core_logistics_applications(user_id,email,profile)
    values(auth.uid(),identity,detail)
    on conflict(user_id) do update set profile=excluded.profile,updated_at=now()
    where core_logistics_applications.status='pending_verification' and core_logistics_applications.email=identity;
    if not found then raise exception 'Application is locked for review' using errcode='PT409'; end if;
  end if;
  select * into account from public.core_logistics_applications where user_id=auth.uid() and email=identity;
  select * into partner from public.delivery_partners where id=account.partner_id;
  return jsonb_build_object('email',identity,'status',case when partner.suspended_at is not null then 'suspended'
    else coalesce(account.status,'unregistered') end,
    'profile',case when account.status='pending_verification' or (account.status='approved'
      and partner.suspended_at is null and auth.jwt()->>'aal'='aal2') then account.profile end,
    'mfa_required',account.status='approved' and partner.suspended_at is null and coalesce(auth.jwt()->>'aal','')<>'aal2',
    'partner',case when account.status='approved' and partner.suspended_at is null and auth.jwt()->>'aal'='aal2'
      then jsonb_build_object('id',partner.id,'name',partner.name,'city',partner.city,'state',partner.state,'active',partner.active) end);
end
$$;

create function public.core_logistics_portal_document(kind text default null,object_path text default null) returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid();
begin
  if public.core_logistics_portal_identity() is null then raise exception 'Verified partner identity required' using errcode='42501'; end if;
  if object_path is not null then
    perform 1 from public.core_logistics_applications a where a.user_id=actor and a.status='pending_verification'
      and a.email=public.core_logistics_portal_identity() for update;
    if not found then raise exception 'Application is locked for review' using errcode='PT409'; end if;
    if not exists(select from storage.objects s where s.bucket_id='logistics-applications' and s.name=object_path
      and (storage.foldername(s.name))[1]=actor::text) then raise exception 'Upload an application document first'; end if;
    if (select count(*) from public.core_logistics_application_documents d where d.user_id=actor)>=20 then
      raise exception 'Application document limit reached'; end if;
    insert into public.core_logistics_application_documents(user_id,kind,object_path) values(actor,kind,object_path)
      on conflict on constraint core_logistics_application_documents_object_path_key do nothing;
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'kind',d.kind,'object_path',d.object_path,'created_at',d.created_at)
    order by d.created_at) from public.core_logistics_application_documents d where d.user_id=actor
    and public.core_logistics_applicant_document_read(d.object_path)),'[]');
end
$$;

create function public.core_logistics_portal_accept_invite(invitation uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare identity text:=public.core_logistics_portal_identity(); invitation_row public.core_logistics_portal_invites; registry uuid;
begin
  if identity is null then raise exception 'Verified partner identity required' using errcode='42501'; end if;
  select partner_id into registry from public.core_logistics_portal_invites where id=invitation and email=identity;
  perform 1 from public.delivery_partners where id=registry and suspended_at is null for share;
  if not found then raise exception 'Invitation unavailable' using errcode='PT404'; end if;
  select * into invitation_row from public.core_logistics_portal_invites where id=invitation and email=identity
    and expires_at>now() and revoked_at is null and accepted_at is null for update;
  if not found then raise exception 'Invitation unavailable' using errcode='PT404'; end if;
  insert into public.core_logistics_applications(user_id,email,partner_id,status,profile)
  values(auth.uid(),identity,invitation_row.partner_id,'approved','{}')
  on conflict(user_id) do update set status='approved',partner_id=excluded.partner_id,updated_at=now()
  where core_logistics_applications.status in ('pending_verification','under_review')
    and core_logistics_applications.partner_id is null and core_logistics_applications.email=identity;
  if not found then raise exception 'Invitation unavailable for this account' using errcode='PT409'; end if;
  update public.core_logistics_portal_invites set accepted_at=now(),accepted_by=auth.uid() where id=invitation;
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
  values(auth.uid(),'logistics.portal_accept_invite','delivery_partners',invitation_row.partner_id::text,
    jsonb_build_object('invitation',invitation));
  return public.core_logistics_portal_profile();
end
$$;

-- LP1 returns only aggregate data. No shipment contact/address data or operational writes are exposed.
create function public.core_logistics_portal_dashboard() returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare target uuid;
begin
  select p.id into target from public.core_logistics_applications a join public.delivery_partners p on p.id=a.partner_id
  where a.user_id=auth.uid() and a.email=public.core_logistics_portal_identity() and a.status='approved'
    and auth.jwt()->>'aal'='aal2' and p.active and p.suspended_at is null;
  if target is null then raise exception 'Active partner membership and MFA required' using errcode='42501'; end if;
  return (select jsonb_build_object('assigned',count(*),
    'awaiting_pickup',count(*) filter(where s.shipped_at is null),
    'active',count(*) filter(where s.shipped_at is not null and m.milestone not in ('delivered','returned_to_warehouse')),
    'completed',count(*) filter(where m.milestone='delivered'))
    from public.core_manual_shipment_details m join public.shipments s on s.id=m.shipment_id
    where m.partner_id=target and s.manual_status is distinct from 'cancelled');
end
$$;

create function public.core_logistics_portal_review(action text default 'list',target uuid default null,details jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare account public.core_logistics_applications; invite public.core_logistics_portal_invites; requested_email text;
  next_status text; registry uuid; previous_status text; page_number integer;
begin
  if not public.core_logistics_can_manage_partners() then raise exception 'Settings authorization and MFA required' using errcode='42501'; end if;
  if jsonb_typeof(details) is distinct from 'object' or octet_length(details::text)>4000 then raise exception 'Invalid review details'; end if;
  if action='list' then
    page_number:=coalesce((details->>'page')::integer,1);
    if page_number not between 1 and 100000 then raise exception 'Invalid review page'; end if;
    return (with visible as (select a.user_id,a.email,a.partner_id,a.status,a.profile->>'name' name,a.updated_at
      from public.core_logistics_applications a order by a.created_at desc,a.user_id limit 50 offset (page_number-1)*50)
      select jsonb_build_object('count',(select count(*) from public.core_logistics_applications),
        'rows',coalesce((select jsonb_agg(to_jsonb(visible)) from visible),'[]')));
  end if;
  if action='invite' then
    requested_email:=lower(btrim(details->>'email'));
    if not coalesce(length(requested_email)<=254 and requested_email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$',false)
      then raise exception 'Enter a valid invitation email'; end if;
    perform 1 from public.delivery_partners where id=target and suspended_at is null for update;
    if not found then raise exception 'Choose an existing partner without a suspension'; end if;
    if exists(select from public.core_logistics_applications where email=requested_email and partner_id is not null) then
      raise exception 'That verified email already has a partner membership' using errcode='PT409'; end if;
    update public.core_logistics_portal_invites set revoked_at=now()
      where partner_id=target and email=requested_email and accepted_at is null and revoked_at is null;
    insert into public.core_logistics_portal_invites(email,partner_id,created_by)
    values(requested_email,target,auth.uid()) returning * into invite;
    insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'logistics.portal_invite','delivery_partners',target::text,jsonb_build_object('invitation',invite.id));
    return jsonb_build_object('id',invite.id,'expires_at',invite.expires_at);
  end if;
  select * into strict account from public.core_logistics_applications where user_id=target for update;
  if action='detail' then
    return to_jsonb(account)||jsonb_build_object('documents',coalesce((select jsonb_agg(to_jsonb(d) order by d.created_at)
      from public.core_logistics_application_documents d where d.user_id=target),'[]'));
  end if;
  if action<>'status' or details->>'version' is null or account.updated_at is distinct from (details->>'version')::timestamptz then
    raise exception 'Application changed. Reload before reviewing.' using errcode='PT409'; end if;
  previous_status:=account.status;
  next_status:=details->>'status';
  if not coalesce((previous_status='pending_verification' and next_status in ('under_review','rejected'))
    or (previous_status='under_review' and next_status in ('approved','rejected'))
    or (previous_status='rejected' and next_status='under_review')
    or (previous_status='approved' and next_status='suspended')
    or (previous_status='suspended' and next_status='approved'),false)
    then raise exception 'Invalid application transition'; end if;
  registry:=account.partner_id;
  if next_status='approved' then
    if not exists(select from auth.users u where u.id=target and u.email_confirmed_at is not null and lower(btrim(u.email))=account.email)
      then raise exception 'Current application email must be verified'; end if;
    if registry is null then
      if not exists(select from public.core_logistics_application_documents where user_id=target)
        then raise exception 'Review at least one verification document before approval'; end if;
      if exists(select from public.delivery_partners p where lower(btrim(p.email))=account.email)
        then raise exception 'This email matches an existing partner. Use an invitation to link the existing record.'; end if;
      insert into public.delivery_partners(name,contact_person,phone,email,office_address,city,state,pins,delivery_type,partner_kind,
        charge_paise,days_min,days_max,active)
      values(account.profile->>'name',account.profile->>'contact_person',account.profile->>'phone',account.email,
        account.profile->>'office_address',account.profile->>'city',account.profile->>'state',
        array(select jsonb_array_elements_text(account.profile->'pins')),
        case account.profile->>'kind' when 'own' then 'store_delivery' when 'individual' then 'local_fleet' else 'local_courier' end,
        account.profile->>'kind',0,1,3,false)
      returning id into registry;
      insert into public.core_logistics_partner_profiles(partner_id,details)
      values(registry,account.profile-ARRAY['name','contact_person','phone','office_address','city','state','pins','kind']);
    end if;
  end if;
  update public.core_logistics_applications set status=next_status,partner_id=registry,updated_at=clock_timestamp() where user_id=target;
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
  values(auth.uid(),'logistics.portal_review','core_logistics_applications',target::text,jsonb_build_object('status',next_status,'previous',previous_status));
  return jsonb_build_object('status',next_status,'partner_id',registry);
end
$$;

revoke all on function public.core_logistics_portal_profile(jsonb),public.core_logistics_portal_document(text,text),
  public.core_logistics_portal_accept_invite(uuid),public.core_logistics_portal_dashboard(),
  public.core_logistics_portal_review(text,uuid,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.core_logistics_portal_profile(jsonb),public.core_logistics_portal_document(text,text),
  public.core_logistics_portal_accept_invite(uuid),public.core_logistics_portal_dashboard(),
  public.core_logistics_portal_review(text,uuid,jsonb) to authenticated;
commit;
