begin;

create table public.customisation_vendor_capabilities (
  vendor_id uuid primary key references public.vendors(id) on delete restrict,
  business_profile text not null check (length(btrim(business_profile)) between 1 and 2500),
  capabilities text[] not null default '{}', materials text[] not null default '{}', services text[] not null default '{}',
  minimum_quantity integer not null check (minimum_quantity between 1 and 100000),
  production_days integer not null check (production_days between 1 and 730),
  monthly_capacity integer not null check (monthly_capacity between minimum_quantity and 1000000),
  available boolean not null default false,
  supports_fulfilment boolean not null default false,
  approval_status text not null default 'pending' check (approval_status in ('pending','approved','rejected')),
  review_note text,
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  updated_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table public.customisation_vendor_capability_categories (
  vendor_id uuid not null references public.customisation_vendor_capabilities(vendor_id) on delete cascade,
  category_id uuid not null references public.customisation_categories(id) on delete restrict,
  primary key(vendor_id,category_id)
);
create index studio_vendor_category_lookup on public.customisation_vendor_capability_categories(category_id,vendor_id);

create function public.studio_default_production_stages()
returns text[] language sql immutable set search_path = ''
as $$ select array['order_confirmed','material_procurement','design_preparation','manufacturing','stitching','embroidery',
  'finishing','quality_inspection','packaging','ready_for_dispatch','shipped','delivered','completed'] $$;

create table public.customisation_production_templates (
  category_id uuid primary key references public.customisation_categories(id) on delete restrict,
  stages text[] not null,
  inspection_required boolean not null default true,
  updated_by uuid not null references auth.users(id),
  updated_at timestamptz not null default now()
);

create table public.customisation_vendor_assignments (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.customisation_requests(id) on delete restrict,
  vendor_id uuid not null references public.vendors(id) on delete restrict,
  status text not null default 'invited' check(status in ('invited','accepted','declined','quoted','selected','not_selected','withdrawn')),
  quote_deadline date not null,
  instructions text not null check (length(btrim(instructions)) between 1 and 5000),
  share_measurements boolean not null default false,
  shared_references uuid[] not null default '{}',
  information_request text check (length(information_request)<=2000),
  vendor_response text check (length(vendor_response)<=2000),
  vendor_fulfilment boolean not null default false,
  latest_quote_id uuid,
  assigned_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(id,request_id),
  unique(id,vendor_id)
);
create unique index studio_vendor_assignment_one_open on public.customisation_vendor_assignments(request_id,vendor_id)
  where status in ('invited','accepted','quoted','selected');
create unique index studio_vendor_assignment_one_selected on public.customisation_vendor_assignments(request_id) where status='selected';
create index studio_vendor_assignment_list on public.customisation_vendor_assignments(vendor_id,updated_at desc);

create table public.customisation_vendor_quotations (
  id uuid primary key default gen_random_uuid(),
  assignment_id uuid not null references public.customisation_vendor_assignments(id) on delete restrict,
  version integer not null check (version>0),
  total_paise bigint not null check(total_paise between 1 and 10000000000),
  production_days integer not null check(production_days between 1 and 730),
  minimum_quantity integer not null check(minimum_quantity between 1 and 100000),
  valid_until date not null,
  estimated_completion_on date not null,
  terms text not null check(length(btrim(terms)) between 1 and 4000),
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  unique (assignment_id,version),
  unique (id,assignment_id)
);
alter table public.customisation_vendor_assignments add constraint studio_assignment_quote_fk
  foreign key (latest_quote_id,id) references public.customisation_vendor_quotations(id,assignment_id);

create table public.customisation_vendor_quotation_items (
  id uuid primary key default gen_random_uuid(),
  quotation_id uuid not null references public.customisation_vendor_quotations(id) on delete restrict,
  component text not null check (component in ('manufacturing','material','customisation')),
  amount_paise bigint not null check(amount_paise between 0 and 10000000000),
  unique(quotation_id,component)
);

alter table public.customisation_requests add column production_mode text not null default 'internal' check(production_mode in ('internal','vendor'));
alter table public.customisation_production_orders
  add column vendor_assignment_id uuid,
  add column stage text not null default 'order_confirmed' check(stage=any(public.studio_default_production_stages())),
  add column stages text[] not null default public.studio_default_production_stages(),
  add column inspection_required boolean not null default true,
  add column released_at timestamptz,
  add column planned_delivery_date date,
  add column fulfilment_mode text not null default 'factory' check(fulfilment_mode in ('factory','vendor')),
  add constraint studio_production_assignment_fk foreign key(vendor_assignment_id,request_id)
    references public.customisation_vendor_assignments(id,request_id);
alter table public.customisation_production_orders add constraint studio_production_stage_on_plan check(stage=any(stages));
create index studio_production_assignment_lookup on public.customisation_production_orders(vendor_assignment_id);
update public.customisation_production_orders
set stage=case status when 'completed' then 'completed' when 'in_production' then 'manufacturing' else 'order_confirmed' end,
  released_at=coalesce(started_at,completed_at)
where status in ('completed','in_production');

create table public.customisation_production_updates (
  id uuid primary key default gen_random_uuid(),
  production_id uuid not null references public.customisation_production_orders(id) on delete restrict,
  kind text not null check(kind in ('stage','progress','shortage','extension','issue','extra_charge','shipment')),
  stage text not null,
  body text not null check(length(btrim(body)) between 1 and 4000),
  review_status text not null default 'recorded' check(review_status in ('recorded','pending','approved','rejected')),
  requested_date date,
  amount_paise bigint check (amount_paise between 1 and 10000000000),
  created_by uuid not null references auth.users(id),
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  review_note text,
  created_at timestamptz not null default now()
);
create index studio_production_updates_order on public.customisation_production_updates(production_id,created_at);

create table public.customisation_quality_inspections (
  id uuid primary key default gen_random_uuid(),
  production_id uuid not null references public.customisation_production_orders(id) on delete restrict,
  status text not null default 'pending' check(status in ('pending','passed','failed','rework_required')),
  checks jsonb not null check(jsonb_typeof(checks)='object'),
  defects text not null check(length(defects)<=3000),
  notes text not null check(length(notes)<=3000),
  created_by uuid not null references auth.users(id),
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  review_note text,
  created_at timestamptz not null default now()
);
create index studio_quality_order on public.customisation_quality_inspections(production_id,created_at desc);
create unique index studio_quality_one_pending on public.customisation_quality_inspections(production_id) where status='pending';

create table public.customisation_shipments (
  production_id uuid primary key references public.customisation_production_orders(id) on delete restrict,
  courier text check(length(courier)<=120),
  tracking_number text check(length(tracking_number)<=160),
  tracking_url text check(tracking_url ~ '^https://[^[:space:]]+$' and length(tracking_url)<=1000),
  dispatched_on date,
  estimated_delivery date,
  delivered_on date,
  dispatch_address jsonb,
  updated_by uuid not null references auth.users(id),
  updated_at timestamptz not null default now(),
  check (estimated_delivery>=dispatched_on),
  check (delivered_on>=dispatched_on)
);

create table public.customisation_vendor_settlements (
  id uuid primary key default gen_random_uuid(),
  production_id uuid not null unique references public.customisation_production_orders(id) on delete restrict,
  vendor_id uuid not null references public.vendors(id) on delete restrict,
  agreed_paise bigint not null check(agreed_paise between 1 and 10000000000),
  additional_paise bigint not null default 0 check(additional_paise between 0 and 10000000000),
  advance_paise bigint not null default 0,
  paid_paise bigint not null default 0,
  payable_paise bigint generated always as (agreed_paise+additional_paise) stored,
  outstanding_paise bigint generated always as (agreed_paise+additional_paise-paid_paise) stored,
  status text generated always as (case when paid_paise=0 then 'unpaid' when paid_paise=agreed_paise+additional_paise then 'paid' else 'part_paid' end) stored,
  created_at timestamptz not null default now(),
  check (advance_paise between 0 and paid_paise),
  check (paid_paise between 0 and agreed_paise+additional_paise)
);
create index studio_vendor_settlements_lookup on public.customisation_vendor_settlements(vendor_id,created_at desc);
create table public.customisation_vendor_settlement_payments (
  id uuid primary key default gen_random_uuid(),
  settlement_id uuid not null references public.customisation_vendor_settlements(id) on delete restrict,
  vendor_id uuid not null references public.vendors(id) on delete restrict,
  amount_paise bigint not null check(amount_paise>0),
  kind text not null check(kind in ('advance','balance')),
  reference text not null check(length(btrim(reference)) between 1 and 160),
  recorded_by uuid not null references auth.users(id),
  recorded_at timestamptz not null default now()
);
create unique index studio_vendor_payment_unique_reference on public.customisation_vendor_settlement_payments(vendor_id,lower(btrim(reference)));
create index studio_vendor_payment_ledger on public.customisation_vendor_settlement_payments(settlement_id,recorded_at);

create table public.customisation_manufacturing_files (
  id uuid primary key default gen_random_uuid(),
  vendor_id uuid references public.vendors(id) on delete restrict,
  update_id uuid references public.customisation_production_updates(id) on delete restrict,
  inspection_id uuid references public.customisation_quality_inspections(id) on delete restrict,
  uploader_id uuid not null references auth.users(id),
  object_path text not null unique,
  filename text not null check (length(filename) between 1 and 255 and filename !~ '[/\\[:cntrl:]]'),
  mime_type text not null check (mime_type in ('image/jpeg','image/png','image/webp')),
  byte_size integer not null check(byte_size between 1 and 10485760),
  created_at timestamptz not null default now(),
  check(num_nonnulls(vendor_id,update_id,inspection_id)=1),
  check((mime_type='image/jpeg' and filename ~* '[.]jpe?g$') or (mime_type='image/png' and filename ~* '[.]png$')
    or (mime_type='image/webp' and filename ~* '[.]webp$'))
);
create index studio_manufacturing_portfolio_files on public.customisation_manufacturing_files(vendor_id);
create index studio_manufacturing_update_files on public.customisation_manufacturing_files(update_id);
create index studio_manufacturing_quality_files on public.customisation_manufacturing_files(inspection_id);

do $$
declare t text;
begin
  foreach t in array array['customisation_vendor_capabilities','customisation_vendor_capability_categories',
    'customisation_production_templates','customisation_vendor_assignments','customisation_vendor_quotations',
    'customisation_vendor_quotation_items','customisation_production_updates','customisation_quality_inspections',
    'customisation_shipments','customisation_vendor_settlements','customisation_vendor_settlement_payments','customisation_manufacturing_files']
  loop
    execute format('alter table public.%I enable row level security',t);
    execute format('revoke all on public.%I from public,anon,authenticated',t);
    execute format('grant select on public.%I to authenticated',t);
    execute format('create policy studio_manufacturing_admin on public.%I for select to authenticated using ((select public.customisation_admin()))',t);
  end loop;
end
$$;

create function public.studio_vendor_member(target uuid)
returns boolean language sql stable security definer set search_path = ''
as $$
  select exists(select from public.vendor_users u join public.vendors v on v.id=u.vendor_id
    where u.user_id=auth.uid() and u.vendor_id=target and v.status='approved')
$$;
create function public.studio_vendor_eligible(vendor uuid, category uuid, quantity integer)
returns boolean language sql stable security definer set search_path = ''
as $$
  select exists(select from public.vendors v join public.customisation_vendor_capabilities c on c.vendor_id=v.id
    join public.customisation_vendor_capability_categories vc on vc.vendor_id=c.vendor_id
    where v.id=vendor and v.status='approved' and c.approval_status='approved' and c.available and vc.category_id=category
      and quantity between c.minimum_quantity and c.monthly_capacity)
$$;


create function public.studio_manufacturing_release()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare r public.customisation_requests; assignment public.customisation_vendor_assignments; template public.customisation_production_templates;
begin
  if tg_op='INSERT' then
    select * into r from public.customisation_requests where id=new.request_id;
    select * into template from public.customisation_production_templates where category_id=r.category_id;
    if found then new.stages:=template.stages; new.inspection_required:=template.inspection_required; end if;
    new.planned_delivery_date:=coalesce((select estimated_delivery from public.customisation_quotations where id=new.quotation_id),r.delivery_date);
  elsif new.status='in_production' and old.status='confirmed' then
    select * into r from public.customisation_requests where id=new.request_id;
    if not exists(select from public.customisation_quotations q
      where q.request_id=r.id and q.id=new.quotation_id and q.status='accepted' and new.verified_payment_paise>=q.advance_paise)
      or not exists(select from public.customisation_designs d join public.customisation_design_approvals a on a.design_id=d.id
        where d.request_id=r.id and d.id=new.design_id and d.status='approved' and a.decision='approved'
          and not exists(select from public.customisation_designs later where later.request_id=r.id and later.version>d.version and later.status<>'discarded'))
    then raise exception 'Release requires payment, the accepted quotation and the latest approved design' using errcode='22023'; end if;
    if r.production_mode='vendor' then
      select * into assignment from public.customisation_vendor_assignments where request_id=r.id and status='selected';
      if not found or not exists(select from public.vendors where id=assignment.vendor_id and status='approved') or not exists(
        select from public.customisation_vendor_capabilities where vendor_id=assignment.vendor_id and approval_status='approved'
      ) then raise exception 'Select an approved manufacturer before release' using errcode='22023'; end if;
      new.vendor_assignment_id:=assignment.id;
      new.fulfilment_mode:=case when assignment.vendor_fulfilment then 'vendor' else 'factory' end;
      insert into public.customisation_vendor_settlements(production_id,vendor_id,agreed_paise)
      select new.id,assignment.vendor_id,q.total_paise from public.customisation_vendor_quotations q where q.id=assignment.latest_quote_id;
      if not found then raise exception 'The selected manufacturer needs an agreed quotation' using errcode='22023'; end if;
    end if;
    new.released_at:=now();
    insert into public.customisation_production_updates(production_id,kind,stage,body,created_by)
    values(new.id,'stage',new.stage,'Order released for production',auth.uid());
  elsif new.status='completed' and old.status<>'completed' then
    if old.stage<>'delivered' or not exists(select from public.customisation_shipments s
      where s.production_id=new.id and s.delivered_on is not null) then
      raise exception 'Confirm delivery before completing the production order' using errcode='22023';
    end if;
    new.stage:='completed';
    insert into public.customisation_production_updates(production_id,kind,stage,body,created_by)
    values(new.id,'stage','completed','Production order completed',auth.uid());
  end if;
  return new;
end
$$;
create trigger studio_manufacturing_release before insert or update of status on public.customisation_production_orders
for each row execute function public.studio_manufacturing_release();

create function public.studio_vendor_can_read_reference(bucket text, path text)
returns boolean language sql stable security definer set search_path = ''
as $$
  select case bucket
  when 'customisation-references' then exists (
    select from public.customisation_attachments f join public.customisation_vendor_assignments a on a.request_id=f.request_id
    join public.customisation_requests r on r.id=a.request_id
    where f.object_path=path and not f.cleanup_pending and f.id=any(a.shared_references)
      and r.status not in ('cancelled','closed','rejected')
      and a.status in ('invited','accepted','quoted','selected') and public.studio_vendor_member(a.vendor_id)
  )
  when 'customisation-workflow' then exists (
    select from public.customisation_workflow_files f join public.customisation_production_orders p on p.design_id=f.design_id
    join public.customisation_vendor_assignments a on a.id=p.vendor_assignment_id
    where f.object_path=path and f.mime_type like 'image/%' and a.status='selected'
      and p.released_at is not null and p.status<>'cancelled' and public.studio_vendor_member(a.vendor_id)
  )
  else false end
$$;
revoke all on function public.studio_vendor_can_read_reference(text,text) from public;
grant execute on function public.studio_vendor_can_read_reference(text,text) to anon,authenticated;
create policy studio_vendor_authorised_reference on storage.objects for select to authenticated
using(bucket_id in ('customisation-references','customisation-workflow') and public.studio_vendor_can_read_reference(bucket_id,name));
alter policy studio_storage_read_scope on storage.objects
  using(bucket_id<>'customisation-references' or
    ((select auth.uid()) is not null and (public.customisation_storage_allowed(name,false) or
      (select public.customisation_admin()) or public.studio_vendor_can_read_reference(bucket_id,name))));
alter policy studio_workflow_file_read_scope on storage.objects
  using(bucket_id<>'customisation-workflow' or public.studio_workflow_file_access(name,false)
    or public.studio_vendor_can_read_reference(bucket_id,name));

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('customisation-manufacturing','customisation-manufacturing',false,10485760,array['image/jpeg','image/png','image/webp']);

create function public.studio_manufacturing_file_access(path text, writing boolean)
returns boolean language plpgsql security definer set search_path = ''
as $$
declare f public.customisation_manufacturing_files; p public.customisation_production_orders; u public.customisation_production_updates;
  i public.customisation_quality_inspections; vendor uuid; admin boolean:=public.customisation_admin();
begin
  if auth.uid() is null then return false; end if;
  select * into f from public.customisation_manufacturing_files where object_path=path;
  if not found then return false; end if;
  if f.vendor_id is not null then
    return (admin or public.studio_vendor_member(f.vendor_id)) and (not writing or f.uploader_id=auth.uid());
  end if;
  if f.update_id is not null then
    select * into u from public.customisation_production_updates where id=f.update_id;
  else
    select * into i from public.customisation_quality_inspections where id=f.inspection_id;
  end if;
  if writing then
    select * into p from public.customisation_production_orders where id=coalesce(u.production_id,i.production_id) for share;
    if p.status<>'in_production' or f.uploader_id is distinct from auth.uid() or not exists(
      select from public.customisation_manufacturing_files x where x.id=f.id
    ) or (f.inspection_id is not null and not exists(
        select from public.customisation_quality_inspections x where x.id=f.inspection_id and x.status='pending'
    )) then return false; end if;
  else
    select * into p from public.customisation_production_orders where id=coalesce(u.production_id,i.production_id);
  end if;
  select vendor_id into vendor from public.customisation_vendor_assignments where id=p.vendor_assignment_id and status='selected';
  return admin or (p.released_at is not null and p.status<>'cancelled' and public.studio_vendor_member(vendor));
end
$$;
revoke all on function public.studio_manufacturing_file_access(text,boolean) from public;
grant execute on function public.studio_manufacturing_file_access(text,boolean) to anon,authenticated;
create policy studio_manufacturing_file_read on storage.objects for select to authenticated
  using(bucket_id='customisation-manufacturing' and public.studio_manufacturing_file_access(name,false));
create policy studio_manufacturing_file_insert on storage.objects for insert to authenticated
  with check(bucket_id='customisation-manufacturing' and public.studio_manufacturing_file_access(name,true));
create policy studio_manufacturing_file_delete on storage.objects for delete to authenticated
  using(bucket_id='customisation-manufacturing' and public.studio_manufacturing_file_access(name,true));
create policy studio_manufacturing_file_read_scope on storage.objects as restrictive for select to anon,authenticated
  using(bucket_id<>'customisation-manufacturing' or public.studio_manufacturing_file_access(name,false));
create policy studio_manufacturing_file_insert_scope on storage.objects as restrictive for insert to anon,authenticated
  with check(bucket_id<>'customisation-manufacturing' or public.studio_manufacturing_file_access(name,true));
create policy studio_manufacturing_file_delete_scope on storage.objects as restrictive for delete to anon,authenticated
  using(bucket_id<>'customisation-manufacturing' or public.studio_manufacturing_file_access(name,true));
create policy studio_manufacturing_file_update_scope on storage.objects as restrictive for update to anon,authenticated
  using(bucket_id<>'customisation-manufacturing') with check(bucket_id<>'customisation-manufacturing');

create function public.studio_capability_save(target uuid, payload jsonb)
returns void language plpgsql security definer set search_path = ''
as $$
declare categories uuid[]; capabilities text[]; materials text[]; services text[];
begin
  if not public.studio_vendor_member(target) or not exists(
    select from public.vendor_users u where u.vendor_id=target and u.user_id=auth.uid() and u.role='owner'
  ) then raise exception 'Only an approved vendor owner can manage capabilities' using errcode='42501'; end if;
  perform from public.vendors where id=target and status='approved' for update;
  if not found then raise exception 'Vendor unavailable' using errcode='42501'; end if;
  categories:=array(select distinct x::uuid from jsonb_array_elements_text(payload->'categories') x);
  capabilities:=array(select distinct btrim(x) from jsonb_array_elements_text(payload->'capabilities') x where btrim(x)<>'');
  materials:=array(select distinct btrim(x) from jsonb_array_elements_text(payload->'materials') x where btrim(x)<>'');
  services:=array(select distinct btrim(x) from jsonb_array_elements_text(payload->'services') x where btrim(x)<>'');
  if cardinality(categories) not between 1 and 100 or cardinality(capabilities) not between 1 and 30
    or cardinality(materials)>30 or cardinality(services)>30
    or exists(select from unnest(capabilities||materials||services) x where length(x)>120)
    or exists(select from unnest(categories) x where not exists(select from public.customisation_categories c where c.id=x and c.is_active))
    then raise exception 'Choose active categories and describe your manufacturing capabilities' using errcode='22023'; end if;
  insert into public.customisation_vendor_capabilities(vendor_id,business_profile,capabilities,materials,services,minimum_quantity,
    production_days,monthly_capacity,available,supports_fulfilment,updated_by)
  values(target,btrim(payload->>'profile'),capabilities,materials,services,(payload->>'minimum_quantity')::integer,
    (payload->>'production_days')::integer,(payload->>'monthly_capacity')::integer,
    coalesce((payload->>'available')::boolean,false),coalesce((payload->>'supports_fulfilment')::boolean,false),auth.uid())
  on conflict(vendor_id) do update set business_profile=excluded.business_profile,capabilities=excluded.capabilities,
    materials=excluded.materials,services=excluded.services,minimum_quantity=excluded.minimum_quantity,production_days=excluded.production_days,
    monthly_capacity=excluded.monthly_capacity,available=excluded.available,supports_fulfilment=excluded.supports_fulfilment,
    approval_status='pending',review_note=null,reviewed_by=null,reviewed_at=null,updated_by=excluded.updated_by,updated_at=now();
  delete from public.customisation_vendor_capability_categories where vendor_id=target;
  insert into public.customisation_vendor_capability_categories(vendor_id,category_id) select target,x from unnest(categories) x;
end
$$;

create function public.studio_capability_review(target uuid, approved boolean, note text)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  if not public.customisation_admin() or public.studio_vendor_member(target) then raise exception 'Independent administrator review is required' using errcode='42501'; end if;
  if approved is null or length(note)>2000 or (not approved and nullif(btrim(note),'') is null) then
    raise exception 'Provide a reason when rejecting capabilities' using errcode='22023';
  end if;
  update public.customisation_vendor_capabilities c set approval_status=case when approved then 'approved' else 'rejected' end,
    reviewed_by=auth.uid(),reviewed_at=now(),review_note=nullif(btrim(note),'')
  where vendor_id=target and approval_status='pending' and exists(select from public.vendors v where v.id=c.vendor_id and v.status='approved');
  if not found then raise exception 'There is no pending capability profile for this approved vendor' using errcode='22023'; end if;
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'studio.capability_review','customisation_vendor_capabilities',target::text,jsonb_build_object('approved',approved,'note',note));
end
$$;

create function public.studio_production_template_save(target uuid, plan text[], inspect boolean)
returns void language plpgsql security definer set search_path = ''
as $$
declare ordered text[];
begin
  if not public.customisation_admin() then raise exception 'Administrator verification is required' using errcode='42501'; end if;
  ordered:=array(select x from unnest(public.studio_default_production_stages()) x where x=any(plan));
  if plan is distinct from ordered or inspect is null or not plan @> array['order_confirmed','manufacturing','ready_for_dispatch','shipped','delivered','completed']
    or (inspect and not 'quality_inspection'=any(plan)) then raise exception 'Use the supported stage order and include the required gates' using errcode='22023'; end if;
  insert into public.customisation_production_templates(category_id,stages,inspection_required,updated_by)
    values(target,plan,inspect,auth.uid()) on conflict(category_id) do update
      set stages=excluded.stages,inspection_required=excluded.inspection_required,updated_by=excluded.updated_by,updated_at=now();
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'studio.production_template','customisation_production_templates',target::text,jsonb_build_object('stages',plan,'inspection_required',inspect));
end
$$;

create function public.studio_assignment_action(target uuid, operation text, payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  r public.customisation_requests; a public.customisation_vendor_assignments; q public.customisation_vendor_quotations;
  admin boolean:=public.customisation_admin(); actor uuid:=auth.uid(); selected uuid; vendor uuid; refs uuid[];
  deadline date; today date:=timezone('Asia/Kolkata',now())::date; remark text:=nullif(btrim(payload->>'note'),'');
  manufacturing bigint; material bigint; custom bigint; duration int; minimum int; version_no int; result_id uuid;
begin
  if actor is null or jsonb_typeof(payload) is distinct from 'object' or octet_length(payload::text)>65536 then
    raise exception 'Sign in to manage the assignment' using errcode='42501';
  end if;
  selected:=nullif(payload->>'assignment_id','')::uuid;
  select * into r from public.customisation_requests where id=target and (admin or exists(
    select from public.customisation_vendor_assignments x where x.id=selected and x.request_id=target and public.studio_vendor_member(x.vendor_id)
  )) for update;
  if not found or r.submitted_at is null then raise exception 'Assignment unavailable' using errcode='42501'; end if;
  if r.status in ('cancelled','rejected','closed','completed','in_production') then
    raise exception 'Manufacturing assignments are closed for this request' using errcode='22023';
  end if;
  if selected is not null then
    select * into a from public.customisation_vendor_assignments x where x.id=selected and x.request_id=target
      and (admin or public.studio_vendor_member(x.vendor_id));
    if not found then raise exception 'Assignment unavailable' using errcode='42501'; end if;
    result_id:=a.id;
  end if;
  if operation in ('assign','assign_many','withdraw','select_vendor','choose_internal','clarify','fulfilment') and not admin then
    raise exception 'Administrator verification is required' using errcode='42501';
  end if;
  if admin and a.vendor_id is not null and public.studio_vendor_member(a.vendor_id) then
    raise exception 'Use an independent administrator for this assignment' using errcode='42501';
  end if;

  case operation
    when 'assign_many' then
      if jsonb_typeof(payload->'vendor_ids') is distinct from 'array' or jsonb_array_length(payload->'vendor_ids') not between 1 and 25
        or (select count(distinct x) from jsonb_array_elements_text(payload->'vendor_ids') x)<>jsonb_array_length(payload->'vendor_ids') then
        raise exception 'Choose between 1 and 25 distinct vendors' using errcode='22023';
      end if;
      for vendor in select x::uuid from jsonb_array_elements_text(payload->'vendor_ids') x order by 1
      loop
        perform public.studio_assignment_action(target,'assign',(payload-'vendor_ids')||jsonb_build_object('vendor_id',vendor));
      end loop;
      return '{}';
    when 'assign' then
      vendor:=(payload->>'vendor_id')::uuid;
      deadline:=(payload->>'deadline')::date;
      perform from public.vendors where id=vendor for share;
      if vendor is null or public.studio_vendor_member(vendor) or not public.studio_vendor_eligible(vendor,r.category_id,r.quantity)
        or deadline is null or deadline<today or deadline>today+180 or remark is null or length(remark)>5000
        or exists(select from public.customisation_vendor_assignments where request_id=target and status='selected') then
        raise exception 'Choose a qualified vendor, instructions and a valid quotation deadline' using errcode='22023';
      end if;
      refs:=array(select distinct x::uuid from jsonb_array_elements_text(payload->'references') x);
      if cardinality(refs)>10 or exists(select from unnest(refs) x where not exists(
        select from public.customisation_attachments f where f.id=x and f.request_id=target and not f.cleanup_pending
      )) then raise exception 'Choose reference files from this request' using errcode='22023'; end if;
      insert into public.customisation_vendor_assignments(request_id,vendor_id,quote_deadline,instructions,share_measurements,shared_references,assigned_by)
        values(target,vendor,deadline,remark,coalesce((payload->>'share_measurements')::boolean,false),refs,actor)
        returning id into result_id;
      update public.customisation_requests set production_mode='vendor' where id=target;
    when 'withdraw' then
      if a.status not in ('invited','accepted','quoted','selected') or a.id is null or remark is null or length(remark)>2000 then
        raise exception 'Choose an active assignment and a withdrawal reason' using errcode='22023';
      end if;
      update public.customisation_vendor_assignments set status='withdrawn',vendor_response=remark,updated_at=now() where id=a.id;
    when 'choose_internal' then
      update public.customisation_vendor_assignments set status='withdrawn',updated_at=now()
        where request_id=target and status in ('invited','accepted','quoted','selected');
      update public.customisation_requests set production_mode='internal' where id=target;
    when 'clarify' then
      if a.id is null or a.status not in ('invited','accepted','quoted','selected') or remark is null or length(remark)>5000 then
        raise exception 'Add instructions to an active assignment' using errcode='22023';
      end if;
      update public.customisation_vendor_assignments set instructions=remark,information_request=null,updated_at=now() where id=a.id;
    when 'select_vendor' then
      perform from public.vendors where id=a.vendor_id for update;
      select * into q from public.customisation_vendor_quotations x where x.id=a.latest_quote_id;
      if a.id is null or a.status<>'quoted' or q.id is null or q.valid_until<today or q.minimum_quantity>r.quantity
        or not public.studio_vendor_eligible(a.vendor_id,r.category_id,r.quantity)
        or exists(select from public.customisation_vendor_assignments where request_id=target and status='selected') then
        raise exception 'Choose a current quotation from an eligible vendor' using errcode='22023';
      end if;
      update public.customisation_vendor_assignments
        set status=case when id=a.id then 'selected' else 'not_selected' end,updated_at=now()
        where request_id=target and status in ('invited','accepted','quoted');
      update public.customisation_requests set production_mode='vendor' where id=target;
    when 'fulfilment' then
      if a.id is null or a.status<>'selected' or ((payload->>'vendor_fulfilment')::boolean is true and not exists(
        select from public.customisation_vendor_capabilities c where c.vendor_id=a.vendor_id and c.approval_status='approved' and c.supports_fulfilment
      )) then raise exception 'Choose the selected vendor and an approved fulfilment method' using errcode='22023'; end if;
      update public.customisation_vendor_assignments set vendor_fulfilment=coalesce((payload->>'vendor_fulfilment')::boolean,false),updated_at=now() where id=a.id;
    when 'accept', 'decline', 'question', 'quote' then
      if a.id is null or not public.studio_vendor_member(a.vendor_id) then raise exception 'Your vendor assignment is required' using errcode='42501'; end if;
      if a.quote_deadline<today or a.status not in ('invited','accepted','quoted') then
        raise exception 'This quotation request is closed' using errcode='22023';
      end if;
      if operation='accept' and a.status='invited' then
        update public.customisation_vendor_assignments set status='accepted',updated_at=now() where id=a.id;
      elsif operation='decline' then
        if length(remark)>2000 then raise exception 'Shorten the decline reason' using errcode='22023'; end if;
        update public.customisation_vendor_assignments set status='declined',vendor_response=remark,updated_at=now() where id=a.id;
      elsif operation='question' and remark is not null and length(remark)<=2000 then
        update public.customisation_vendor_assignments set information_request=remark,updated_at=now() where id=a.id;
      elsif operation='quote' and a.status in ('accepted','quoted') then
        manufacturing:=(payload->>'manufacturing_paise')::bigint; material:=(payload->>'material_paise')::bigint; custom:=(payload->>'customisation_paise')::bigint;
        duration:=(payload->>'production_days')::int; minimum:=(payload->>'minimum_quantity')::int; deadline:=(payload->>'valid_until')::date;
        if manufacturing is null or material is null or custom is null or manufacturing not between 0 and 10000000000
          or material not between 0 and 10000000000 or custom not between 0 and 10000000000
          or manufacturing+material+custom not between 1 and 10000000000 or duration not between 1 and 730
          or minimum not between 1 and r.quantity or deadline is null or deadline<today or deadline>today+365
          or remark is null or length(remark)>4000 then raise exception 'Check costs, quantity, production days, validity and terms' using errcode='22023'; end if;
        select coalesce(max(version),0)+1 into version_no from public.customisation_vendor_quotations where assignment_id=a.id;
        insert into public.customisation_vendor_quotations(assignment_id,version,total_paise,production_days,minimum_quantity,valid_until,estimated_completion_on,terms,created_by)
          values(a.id,version_no,manufacturing+material+custom,duration,minimum,deadline,today+duration,remark,actor) returning id into result_id;
        insert into public.customisation_vendor_quotation_items(quotation_id,component,amount_paise)
          values(result_id,'manufacturing',manufacturing),(result_id,'material',material),(result_id,'customisation',custom);
        update public.customisation_vendor_assignments set status='quoted',latest_quote_id=result_id,updated_at=now() where id=a.id;
      else raise exception 'Choose an allowed response and complete its details' using errcode='22023';
      end if;
    else raise exception 'Unknown assignment action' using errcode='22023';
  end case;
  insert into public.customisation_workflow_events(request_id,actor_id,operation,details)
    values(target,actor,'manufacturing_'||operation,jsonb_build_object('assignment_id',coalesce(a.id,result_id),'record_id',result_id,'note',case when operation='withdraw' then remark end));
  return jsonb_build_object('id',result_id);
end
$$;

create function public.studio_production_action(target uuid, operation text, payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  p public.customisation_production_orders; a public.customisation_vendor_assignments; r public.customisation_requests;
  u public.customisation_production_updates; inspection public.customisation_quality_inspections; shipment public.customisation_shipments;
  settlement public.customisation_vendor_settlements;
  admin boolean:=public.customisation_admin(); actor uuid:=auth.uid(); selected uuid; result_id uuid; following text; stage_after text;
  today date:=timezone('Asia/Kolkata',now())::date; new_date date; estimate date; dispatched date; delivered date;
  note text:=nullif(btrim(payload->>'note'),''); courier text; tracking text; url text; payment_kind text;
  checks jsonb; address jsonb; amount bigint;
begin
  if actor is null or jsonb_typeof(payload) is distinct from 'object' or octet_length(payload::text)>65536 then
    raise exception 'Sign in to manage production' using errcode='42501';
  end if;
  select p0.* into p from public.customisation_production_orders p0
    left join public.customisation_vendor_assignments a0 on a0.id=p0.vendor_assignment_id
    where p0.id=target and (admin or (p0.released_at is not null and p0.status<>'cancelled'
      and a0.status='selected' and public.studio_vendor_member(a0.vendor_id)));
  if not found then raise exception 'Production order unavailable' using errcode='42501'; end if;
  select * into r from public.customisation_requests where customisation_requests.id=p.request_id for update;
  select * into p from public.customisation_production_orders where customisation_production_orders.id=target for update;
  select * into a from public.customisation_vendor_assignments where customisation_vendor_assignments.id=p.vendor_assignment_id;
  if not admin and (p.released_at is null or p.status='cancelled' or a.status is distinct from 'selected'
    or not public.studio_vendor_member(a.vendor_id)) then raise exception 'Production order unavailable' using errcode='42501'; end if;
  following:=p.stages[array_position(p.stages,p.stage)+1];
  selected:=nullif(payload->>'id','')::uuid;
  if operation in ('inspection_review','approve_change','reject_change','dispatch_address','settlement_payment','complete') and not admin then
    raise exception 'Administrator approval is required' using errcode='42501';
  end if;
  if operation='dispatch_address' then
    if p.status not in ('confirmed','in_production') or p.fulfilment_mode<>'vendor' or p.stage in ('shipped','delivered','completed') then
      raise exception 'Configure vendor delivery details before dispatch' using errcode='22023';
    end if;
    address:=jsonb_build_object('recipient',btrim(payload->>'recipient'),'phone',btrim(payload->>'phone'),'address',btrim(payload->>'address'),
      'city',btrim(payload->>'city'),'state',btrim(payload->>'state'),'pin',btrim(payload->>'pin'));
    if coalesce(length(address->>'recipient'),0) not between 1 and 120 or coalesce(length(address->>'address'),0) not between 1 and 300
      or coalesce(length(address->>'city'),0) not between 1 and 100 or coalesce(length(address->>'state'),0) not between 1 and 100
      or coalesce(address->>'phone','') !~ '^[+0-9 ()-]{8,24}$' or coalesce(address->>'pin','') !~ '^[1-9][0-9]{5}$' then
      raise exception 'Enter the verified recipient address and delivery phone' using errcode='22023';
    end if;
    insert into public.customisation_shipments(production_id,dispatch_address,updated_by)
      values(p.id,address,actor) on conflict(production_id) do update set dispatch_address=excluded.dispatch_address,updated_by=excluded.updated_by,updated_at=now();
  elsif operation='settlement_payment' then
    select * into settlement from public.customisation_vendor_settlements where production_id=p.id for update;
    amount:=(payload->>'amount_paise')::bigint;
    payment_kind:=payload->>'kind';
    if settlement.id is null or p.status not in ('in_production','completed') or amount is null or amount not between 1 and settlement.outstanding_paise
      or payment_kind is null or payment_kind not in ('advance','balance') or (payment_kind='balance' and p.status<>'completed')
      or note is null or length(note)>160 then raise exception 'Enter the actual payment reference and an amount within the outstanding balance' using errcode='22023'; end if;
    insert into public.customisation_vendor_settlement_payments(settlement_id,vendor_id,amount_paise,kind,reference,recorded_by)
      values(settlement.id,settlement.vendor_id,amount,payment_kind,note,actor) returning customisation_vendor_settlement_payments.id into result_id;
    update public.customisation_vendor_settlements set paid_paise=paid_paise+amount,
      advance_paise=advance_paise+case when payment_kind='advance' then amount else 0 end where customisation_vendor_settlements.id=settlement.id;
  elsif p.status<>'in_production' or p.released_at is null then
    raise exception 'Release an approved and paid order before recording production activity' using errcode='22023';
  else
    case operation
      when 'advance' then
        stage_after:=payload->>'stage';
        if stage_after is null or stage_after is distinct from following or stage_after in ('shipped','delivered','completed') then
          raise exception 'Choose the next configured stage' using errcode='22023';
        end if;
        if (p.stage='quality_inspection' or (stage_after='ready_for_dispatch' and p.inspection_required)) and not exists(
          select from (select status from public.customisation_quality_inspections where production_id=p.id
            order by created_at desc,customisation_quality_inspections.id desc limit 1) latest where latest.status='passed'
        ) then raise exception 'An administrator must approve the latest quality inspection' using errcode='22023'; end if;
      when 'progress','shortage','extension','issue','extra_charge' then
        amount:=nullif(payload->>'amount_paise','')::bigint; new_date:=nullif(payload->>'requested_date','')::date;
        if note is null or length(note)>4000 or (operation='extension' and (new_date is null or new_date<=greatest(today,p.planned_delivery_date)))
          or (operation='extra_charge' and (a.id is null or amount is null or amount not between 1 and 10000000000)) then
          raise exception 'Enter the progress note, requested date or additional cost' using errcode='22023';
        end if;
        insert into public.customisation_production_updates(production_id,kind,stage,body,created_by,review_status,requested_date,amount_paise)
          values(p.id,operation,p.stage,note,actor,case when operation='progress' then 'recorded' else 'pending' end,new_date,amount)
          returning customisation_production_updates.id into result_id;
      when 'approve_change','reject_change' then
        select * into u from public.customisation_production_updates x where x.id=selected and x.production_id=p.id and x.review_status='pending';
        if not found or note is null or length(note)>2000 then raise exception 'Choose a pending change and enter the review outcome' using errcode='22023'; end if;
        if operation='approve_change' and u.kind='extension' then
          if u.requested_date<=greatest(today,p.planned_delivery_date) then raise exception 'Choose a revised deadline after the current date' using errcode='22023'; end if;
          update public.customisation_production_orders set planned_delivery_date=u.requested_date where customisation_production_orders.id=p.id;
        elsif operation='approve_change' and u.kind='extra_charge' then
          update public.customisation_vendor_settlements set additional_paise=additional_paise+u.amount_paise where production_id=p.id;
          if not found then raise exception 'Vendor settlement unavailable' using errcode='22023'; end if;
        end if;
        update public.customisation_production_updates set review_status=case when operation='approve_change' then 'approved' else 'rejected' end,
          review_note=note,reviewed_by=actor,reviewed_at=now() where customisation_production_updates.id=u.id;
        result_id:=u.id;
      when 'inspect' then
        checks:=payload->'checks';
        if p.stage<>'quality_inspection' or jsonb_typeof(checks) is distinct from 'object' or exists(
          select from unnest(array['condition','material','colour','design','measurements','finishing','quantity']) field
            where coalesce(checks->>field,'') not in ('pass','fail','not_applicable')
        ) or (select count(*) from jsonb_object_keys(checks))<>7 then
          raise exception 'Record all inspection checks at the quality stage' using errcode='22023';
        end if;
        insert into public.customisation_quality_inspections(production_id,checks,defects,notes,created_by,created_at)
          values(p.id,checks,coalesce(payload->>'defects',''),coalesce(note,''),actor,clock_timestamp())
          returning customisation_quality_inspections.id into result_id;
      when 'inspection_review' then
        select * into inspection from public.customisation_quality_inspections x where x.id=selected and x.production_id=p.id and x.status='pending';
        if not found or p.stage<>'quality_inspection' or coalesce(payload->>'outcome','') not in ('passed','failed','rework_required')
          or note is null or length(note)>2000 or ((payload->>'outcome')='passed' and (
            inspection.checks->>'condition'<>'pass' or inspection.checks->>'quantity'<>'pass' or exists(
              select from jsonb_each_text(inspection.checks) item where item.value='fail'
            ))) then raise exception 'Choose a pending inspection, valid outcome and review note' using errcode='22023'; end if;
        if exists(select from public.customisation_manufacturing_files f where f.inspection_id=inspection.id and not exists(
          select from storage.objects o where o.bucket_id='customisation-manufacturing' and o.name=f.object_path
            and o.metadata->>'mimetype'=f.mime_type and o.metadata->>'size'=f.byte_size::text
        )) then raise exception 'Finish uploading the inspection images' using errcode='22023'; end if;
        update public.customisation_quality_inspections set status=payload->>'outcome',review_note=note,reviewed_at=now(),reviewed_by=actor
          where customisation_quality_inspections.id=inspection.id;
        if payload->>'outcome' in ('failed','rework_required') then
          stage_after:=case when 'finishing'=any(p.stages) then 'finishing' else 'manufacturing' end;
        end if;
        result_id:=inspection.id;
      when 'dispatch' then
        if p.stage<>'ready_for_dispatch' or following<>'shipped' or (not admin and p.fulfilment_mode<>'vendor') then
          raise exception 'Dispatch needs a ready order and authorised fulfilment' using errcode='22023';
        end if;
        if p.inspection_required and not exists(select from public.customisation_quality_inspections where production_id=p.id and status='passed') then
          raise exception 'Quality approval is required before dispatch' using errcode='22023';
        end if;
        select * into shipment from public.customisation_shipments where production_id=p.id;
        if p.fulfilment_mode='vendor' and shipment.dispatch_address is null then
          raise exception 'The administrator must provide the verified dispatch address' using errcode='22023';
        end if;
        courier:=nullif(btrim(payload->>'courier'),''); tracking:=nullif(btrim(payload->>'tracking_number'),'');
        url:=nullif(btrim(payload->>'tracking_url'),''); dispatched:=nullif(payload->>'dispatch_date','')::date;
        estimate:=nullif(payload->>'estimated_delivery','')::date;
        if courier is null or tracking is null or dispatched is null or dispatched>today or estimate is null or estimate<dispatched
          or (url is not null and url !~ '^https://[^[:space:]]+$') then
          raise exception 'Enter courier, tracking number and valid dates, with an HTTPS tracking link if available' using errcode='22023';
        end if;
        insert into public.customisation_shipments(production_id,courier,tracking_number,tracking_url,dispatched_on,estimated_delivery,updated_by)
          values(p.id,courier,tracking,url,dispatched,estimate,actor) on conflict(production_id) do update
          set courier=excluded.courier,tracking_number=excluded.tracking_number,tracking_url=excluded.tracking_url,
            dispatched_on=excluded.dispatched_on,estimated_delivery=excluded.estimated_delivery,updated_by=excluded.updated_by,updated_at=now();
        stage_after:='shipped';
      when 'deliver' then
        delivered:=nullif(payload->>'delivered_on','')::date;
        if p.stage<>'shipped' or following<>'delivered' or delivered is null or delivered>today or (not admin and p.fulfilment_mode<>'vendor') then
          raise exception 'Only an authorised fulfiller can confirm a valid delivery date' using errcode='22023';
        end if;
        update public.customisation_shipments set delivered_on=delivered,updated_by=actor,updated_at=now()
          where production_id=p.id and dispatched_on<=delivered returning production_id into result_id;
        if not found then raise exception 'Delivery cannot be before dispatch' using errcode='22023'; end if;
        stage_after:='delivered';
      when 'complete' then
        perform public.customisation_workflow_action(p.request_id,'complete_production');
      else raise exception 'Unknown production action' using errcode='22023';
    end case;
  end if;
  if stage_after is not null then
    update public.customisation_production_orders set stage=stage_after where customisation_production_orders.id=p.id;
    insert into public.customisation_production_updates(production_id,kind,stage,body,created_by)
      values(p.id,case when operation in ('dispatch','deliver') then 'shipment' else 'stage' end,
        stage_after,coalesce(note,replace(stage_after,'_',' ')),actor) returning customisation_production_updates.id into result_id;
  end if;
  insert into public.customisation_workflow_events(request_id,actor_id,operation,details)
    values(p.request_id,actor,'production_'||operation,jsonb_build_object('production_id',p.id,'record_id',result_id,'stage',coalesce(stage_after,p.stage)));
  return jsonb_build_object('id',result_id,'stage',coalesce(stage_after,p.stage));
end
$$;

create function public.studio_manufacturing_file_reserve(parent text,target uuid,payload jsonb)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare p public.customisation_production_orders; a public.customisation_vendor_assignments; f public.customisation_manufacturing_files;
  vendor uuid; update_key uuid; inspection_key uuid; production_key uuid; file_id uuid:=gen_random_uuid();
begin
  if auth.uid() is null then raise exception 'Sign in to upload' using errcode='42501'; end if;
  if parent='portfolio' then
    if not public.studio_vendor_member(target) or not exists(select from public.customisation_vendor_capabilities where vendor_id=target) then
      raise exception 'Save your vendor profile before uploading portfolio images' using errcode='42501';
    end if;
    perform from public.vendors where id=target for update;
    vendor:=target;
  elsif parent in ('progress','inspection') then
    if parent='progress' then
      update_key:=target;
      select production_id into production_key from public.customisation_production_updates
        where id=target and created_by=auth.uid() and kind in ('progress','shortage','issue','extension','extra_charge');
    else
      inspection_key:=target;
      select production_id into production_key from public.customisation_quality_inspections where id=target and status='pending'
        and (created_by=auth.uid() or public.customisation_admin());
    end if;
    if production_key is null then raise exception 'Upload only to your production update or a pending inspection' using errcode='42501'; end if;
    select * into p from public.customisation_production_orders where id=production_key for share;
    select * into a from public.customisation_vendor_assignments where id=p.vendor_assignment_id and status='selected';
    if p.status<>'in_production' or p.released_at is null or (not public.customisation_admin() and not public.studio_vendor_member(a.vendor_id)) then
      raise exception 'Production upload unavailable' using errcode='42501';
    end if;
    if parent='inspection' and not exists(select from public.customisation_quality_inspections where id=target and status='pending') then
      raise exception 'Inspection already reviewed' using errcode='22023';
    end if;
    -- Serialise concurrent file reservations on the specific parent.
    if parent='progress' then perform from public.customisation_production_updates where id=target for update;
    else perform from public.customisation_quality_inspections where id=target for update; end if;
  else raise exception 'Unsupported upload destination' using errcode='22023';
  end if;
  if (select count(*) from public.customisation_manufacturing_files where vendor_id=vendor or update_id=update_key or inspection_id=inspection_key)
    >= (case when parent='portfolio' then 20 else 10 end) then raise exception 'Remove an image before adding another' using errcode='22023'; end if;
  insert into public.customisation_manufacturing_files(id,vendor_id,update_id,inspection_id,uploader_id,object_path,filename,mime_type,byte_size)
    values(file_id,vendor,update_key,inspection_key,auth.uid(),target||'/'||file_id,payload->>'filename',payload->>'mime',(payload->>'bytes')::int)
    returning * into f;
  return to_jsonb(f);
end
$$;

create function public.studio_manufacturing_file_remove(target uuid)
returns void language plpgsql security definer set search_path = ''
as $$
declare f public.customisation_manufacturing_files;
begin
  select * into f from public.customisation_manufacturing_files where id=target;
  if not found or not public.studio_manufacturing_file_access(f.object_path,true) or exists(
    select from storage.objects where bucket_id='customisation-manufacturing' and name=f.object_path
  ) then raise exception 'Remove the draft image from storage before clearing it' using errcode='42501'; end if;
  delete from public.customisation_manufacturing_files where id=target;
end
$$;

create function public.studio_manufacturer_capability_data(target uuid)
returns jsonb language sql stable security definer set search_path = ''
as $$
  select to_jsonb(c)||jsonb_build_object('categories',coalesce((select jsonb_agg(category_id)
    from public.customisation_vendor_capability_categories x where x.vendor_id=c.vendor_id),'[]'),
    'files',coalesce((select jsonb_agg(to_jsonb(f)||jsonb_build_object('uploaded',exists(select from storage.objects o
      where o.bucket_id='customisation-manufacturing' and o.name=f.object_path)) order by f.created_at)
      from public.customisation_manufacturing_files f where f.vendor_id=c.vendor_id),'[]'))
  from public.customisation_vendor_capabilities c where c.vendor_id=target
$$;

create function public.studio_production_data(order_row public.customisation_production_orders, admin boolean)
returns jsonb language sql stable security definer set search_path = ''
as $$
  select (case when admin then to_jsonb(order_row) else jsonb_build_object(
    'id',order_row.id,'stage',order_row.stage,'stages',order_row.stages,'status',order_row.status,
    'released_at',order_row.released_at,'fulfilment_mode',order_row.fulfilment_mode,'planned_delivery_date',order_row.planned_delivery_date,
    'inspection_required',order_row.inspection_required
  ) end)||jsonb_build_object(
    'updates',coalesce((select jsonb_agg(to_jsonb(u)||jsonb_build_object('files',coalesce((
      select jsonb_agg(to_jsonb(f)||jsonb_build_object('uploaded',exists(select from storage.objects o
        where o.bucket_id='customisation-manufacturing' and o.name=f.object_path)) order by f.created_at)
        from public.customisation_manufacturing_files f where f.update_id=u.id),'[]')) order by u.created_at desc,u.id)
      from public.customisation_production_updates u where u.production_id=order_row.id),'[]'),
    'inspections',coalesce((select jsonb_agg(to_jsonb(i)||jsonb_build_object('files',coalesce((
      select jsonb_agg(to_jsonb(f)||jsonb_build_object('uploaded',exists(select from storage.objects o
        where o.bucket_id='customisation-manufacturing' and o.name=f.object_path)) order by f.created_at)
        from public.customisation_manufacturing_files f where f.inspection_id=i.id),'[]')) order by i.created_at desc,i.id desc)
      from public.customisation_quality_inspections i where i.production_id=order_row.id),'[]'),
    'shipment',(select case when admin or order_row.fulfilment_mode='vendor' then to_jsonb(s) else to_jsonb(s)-'dispatch_address' end
      from public.customisation_shipments s where s.production_id=order_row.id),
    'settlement',(select to_jsonb(s)||jsonb_build_object('payments',coalesce((
      select jsonb_agg(to_jsonb(l) order by l.recorded_at,l.id) from public.customisation_vendor_settlement_payments l where l.settlement_id=s.id
    ),'[]')) from public.customisation_vendor_settlements s where s.production_id=order_row.id)
  )
$$;

create function public.studio_vendor_assignment_data(a public.customisation_vendor_assignments, admin boolean)
returns jsonb language sql stable security definer set search_path = ''
as $$
  select (to_jsonb(a)-'shared_references'-'assigned_by')||jsonb_build_object(
    'vendor_name',(select store_name from public.vendors where id=a.vendor_id),
    'capacity',(select monthly_capacity from public.customisation_vendor_capabilities where vendor_id=a.vendor_id),
    'supports_fulfilment',(select supports_fulfilment from public.customisation_vendor_capabilities where vendor_id=a.vendor_id),
    'previous_completed',(select count(*) from public.customisation_production_orders p
      join public.customisation_vendor_assignments x on x.id=p.vendor_assignment_id where x.vendor_id=a.vendor_id and p.status='completed'),
    'previous_on_time',(select count(*) from public.customisation_production_orders p
      join public.customisation_vendor_assignments x on x.id=p.vendor_assignment_id
      join public.customisation_shipments s on s.production_id=p.id where x.vendor_id=a.vendor_id and p.status='completed'
        and p.planned_delivery_date is not null and s.delivered_on<=p.planned_delivery_date),
    'previous_measured',(select count(*) from public.customisation_production_orders p
      join public.customisation_vendor_assignments x on x.id=p.vendor_assignment_id
      join public.customisation_shipments s on s.production_id=p.id where x.vendor_id=a.vendor_id and p.status='completed'
        and p.planned_delivery_date is not null and s.delivered_on is not null),
    'request',(select jsonb_build_object('reference',r.reference,'product_name',r.product_name,'category',r.category_label,'subcategory',r.subcategory,
      'quantity',r.quantity,'required_delivery',r.delivery_date,'closed',r.status in ('cancelled','rejected','closed','completed'))
      from public.customisation_requests r where r.id=a.request_id),
    'measurements',case when a.share_measurements and a.status in ('invited','accepted','quoted','selected') and exists(
      select from public.customisation_requests r where r.id=a.request_id and r.status not in ('cancelled','closed','rejected')
    ) then (
      select jsonb_build_object('sizing_method',m.sizing_method,'unit',m.unit,'standard_size',m.standard_size,'values',(
        select jsonb_object_agg(x.definition->>'label',x.value) from public.customisation_responses x
        where x.request_id=a.request_id and x.section='measurements' and x.definition->>'type' in ('number','measurement')
      )) from public.customer_measurements m where m.request_id=a.request_id
    ) end,
    'quotes',coalesce((select jsonb_agg(to_jsonb(q)||jsonb_build_object('items',(
      select jsonb_object_agg(i.component,i.amount_paise) from public.customisation_vendor_quotation_items i where i.quotation_id=q.id
    )) order by q.version desc) from public.customisation_vendor_quotations q where q.assignment_id=a.id),'[]'),
    'files',coalesce((select jsonb_agg(file) from (
      select jsonb_build_object('id',f.id,'filename',f.filename,'object_path',f.object_path,'mime_type',f.mime_type,'bucket','customisation-references') as file
      from public.customisation_attachments f where f.request_id=a.request_id and f.id=any(a.shared_references)
        and (admin or public.studio_vendor_can_read_reference('customisation-references',f.object_path))
      union all
      select jsonb_build_object('id',f.id,'filename',f.filename,'object_path',f.object_path,'mime_type',f.mime_type,'bucket','customisation-workflow')
      from public.customisation_production_orders p join public.customisation_workflow_files f on f.design_id=p.design_id
      where p.vendor_assignment_id=a.id and f.mime_type like 'image/%'
        and (admin or public.studio_vendor_can_read_reference('customisation-workflow',f.object_path))
    ) relevant),'[]'),
    'production',(select public.studio_production_data(p,admin) from public.customisation_production_orders p
      where p.vendor_assignment_id=a.id and (admin or (p.released_at is not null and p.status<>'cancelled')))
  )
$$;

create function public.studio_vendor_accounts()
returns jsonb language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id',v.id,'name',v.store_name,'role',u.role) order by v.store_name,v.id),'[]')
  from public.vendor_users u join public.vendors v on v.id=u.vendor_id where u.user_id=auth.uid() and v.status='approved'
$$;

create function public.studio_vendor_portal(target uuid)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.studio_vendor_member(target) then raise exception 'Approved vendor membership is required' using errcode='42501'; end if;
  return jsonb_build_object('capabilities',public.studio_manufacturer_capability_data(target),
    'categories',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'label',c.label) order by c.sort_order,c.id)
      from public.customisation_categories c where c.is_active),'[]'),
    'assignments',coalesce((select jsonb_agg(public.studio_vendor_assignment_data(a,false) order by a.updated_at desc,a.id)
      from public.customisation_vendor_assignments a where a.vendor_id=target),'[]'));
end
$$;

create function public.studio_manufacturing_admin(target uuid default null)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare r public.customisation_requests;
begin
  if not public.customisation_admin() then raise exception 'Administrator approval is required' using errcode='42501'; end if;
  if target is null then
    return jsonb_build_object('vendors',coalesce((select jsonb_agg(jsonb_build_object(
        'id',v.id,'name',v.store_name,'vendor_status',v.status,'capabilities',public.studio_manufacturer_capability_data(v.id)
      ) order by v.store_name,v.id) from public.vendors v join public.customisation_vendor_capabilities c on c.vendor_id=v.id),'[]'),
      'categories',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'label',c.label,
         'stages',coalesce(p.stages,public.studio_default_production_stages()),'inspection_required',coalesce(p.inspection_required,true)
       ) order by c.sort_order,c.id) from public.customisation_categories c left join public.customisation_production_templates p on p.category_id=c.id),'[]'));
  end if;
  select * into r from public.customisation_requests where id=target and submitted_at is not null;
  if not found then raise exception 'Request unavailable' using errcode='42501'; end if;
  return jsonb_build_object('mode',r.production_mode,'assignments',coalesce((
    select jsonb_agg(public.studio_vendor_assignment_data(a,true) order by a.created_at,a.id)
    from public.customisation_vendor_assignments a where a.request_id=target),'[]'),
    'vendors',coalesce((select jsonb_agg(jsonb_build_object('id',v.id,'name',v.store_name,'capabilities',public.studio_manufacturer_capability_data(v.id))
      order by v.store_name,v.id) from public.vendors v join public.customisation_vendor_capability_categories c on c.vendor_id=v.id and c.category_id=r.category_id
      where public.studio_vendor_eligible(v.id,r.category_id,r.quantity) and not public.studio_vendor_member(v.id)),'[]'),
    'production',(select public.studio_production_data(p,true) from public.customisation_production_orders p where p.request_id=target));
end
$$;

create function public.studio_customer_shipping(target uuid)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
begin
  if not exists(select from public.customisation_requests where id=target and customer_id=auth.uid()) then
    raise exception 'Order unavailable' using errcode='42501';
  end if;
  return (select jsonb_build_object('stage',p.stage,'planned_delivery_date',p.planned_delivery_date,
    'shipment',case when s.dispatched_on is not null then jsonb_build_object('courier',s.courier,'tracking_number',s.tracking_number,
      'tracking_url',s.tracking_url,'dispatched_on',s.dispatched_on,'estimated_delivery',s.estimated_delivery,'delivered_on',s.delivered_on) end)
    from public.customisation_production_orders p left join public.customisation_shipments s on s.production_id=p.id
    where p.request_id=target and p.status<>'cancelled');
end
$$;

revoke all on function public.studio_vendor_member(uuid),public.studio_vendor_eligible(uuid,uuid,integer),
  public.studio_manufacturing_release(),public.studio_capability_save(uuid,jsonb),public.studio_capability_review(uuid,boolean,text),
  public.studio_production_template_save(uuid,text[],boolean),public.studio_assignment_action(uuid,text,jsonb),
  public.studio_production_action(uuid,text,jsonb),public.studio_manufacturing_file_reserve(text,uuid,jsonb),
  public.studio_manufacturing_file_remove(uuid),public.studio_manufacturer_capability_data(uuid),
  public.studio_production_data(public.customisation_production_orders,boolean),public.studio_vendor_assignment_data(public.customisation_vendor_assignments,boolean),
  public.studio_vendor_accounts(),public.studio_vendor_portal(uuid),public.studio_manufacturing_admin(uuid),public.studio_customer_shipping(uuid)
from public,anon,authenticated;

grant execute on function public.studio_capability_save(uuid,jsonb),public.studio_capability_review(uuid,boolean,text),
  public.studio_production_template_save(uuid,text[],boolean),public.studio_assignment_action(uuid,text,jsonb),
  public.studio_production_action(uuid,text,jsonb),public.studio_manufacturing_file_reserve(text,uuid,jsonb),
  public.studio_manufacturing_file_remove(uuid),public.studio_vendor_accounts(),public.studio_vendor_portal(uuid),
  public.studio_manufacturing_admin(uuid),public.studio_customer_shipping(uuid) to authenticated;

commit;
