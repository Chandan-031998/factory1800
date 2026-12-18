begin;

create sequence public.vendor_category_request_reference;
create table public.vendor_category_requests (
  id uuid primary key default gen_random_uuid(),
  reference text not null unique default ('CAT-'||nextval('public.vendor_category_request_reference')),
  vendor_id uuid not null references public.vendors(id),
  category_id uuid not null references public.categories(id),
  previous_request uuid references public.vendor_category_requests(id),
  state text not null default 'draft' check (state in ('draft','submitted','under_review','corrections_requested','resubmitted','approved','rejected')),
  revision integer not null default 0,
  version integer not null default 0,
  submitted_at timestamptz,
  reviewed_by uuid references auth.users(id) on delete set null,
  decided_at timestamptz,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp()
);
create unique index vendor_category_one_open on public.vendor_category_requests(vendor_id,category_id)
  where state not in ('approved','rejected');
create index vendor_category_request_queue on public.vendor_category_requests(updated_at desc,id);
create table public.vendor_category_request_versions (
  request_id uuid not null references public.vendor_category_requests(id),
  version integer not null,
  reason text not null,
  examples text,
  checklist jsonb not null,
  submitted_by uuid references auth.users(id) on delete set null,
  submitted_at timestamptz not null default clock_timestamp(),
  primary key(request_id,version)
);
create table public.vendor_category_request_evidence (
  request_id uuid not null,
  version integer not null,
  document_id uuid not null references public.vendor_documents(id),
  primary key(request_id,version,document_id),
  foreign key(request_id,version) references public.vendor_category_request_versions(request_id,version)
);
create index vendor_category_evidence_document on public.vendor_category_request_evidence(document_id);
create table public.vendor_category_request_events (
  id bigint generated always as identity primary key,
  request_id uuid not null references public.vendor_category_requests(id),
  action text not null,
  state text not null,
  version integer not null,
  reason text,
  actor_id uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default clock_timestamp()
);
create index vendor_category_events_request on public.vendor_category_request_events(request_id,id);
create table public.vendor_verification_commands (
  actor uuid not null references auth.users(id) on delete cascade,
  request_id uuid not null,
  input jsonb not null,
  result jsonb not null,
  primary key(actor,request_id)
);

alter table public.vendor_documents
  add column category_request_id uuid references public.vendor_category_requests(id),
  add column replaces_document_id uuid references public.vendor_documents(id),
  add column registered_by uuid references auth.users(id) on delete set null;
create unique index vendor_document_one_replacement on public.vendor_documents(replaces_document_id)
  where replaces_document_id is not null;
create index vendor_document_category_request on public.vendor_documents(category_request_id) where category_request_id is not null;

do $$
declare relation text;
begin
  foreach relation in array array['vendor_category_requests','vendor_category_request_versions',
    'vendor_category_request_evidence','vendor_category_request_events','vendor_verification_commands'] loop
    execute format('alter table public.%I enable row level security',relation);
    execute format('revoke all on public.%I from public,anon,authenticated',relation);
  end loop;
end $$;
revoke all on sequence public.vendor_category_request_reference from public,anon,authenticated;

create function public.vendor_verification_replay(key uuid, payload jsonb)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare prior public.vendor_verification_commands;
begin
  if auth.uid() is null or key is null then raise exception 'Sign in and provide a request ID' using errcode='42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended('vendor-verification:'||auth.uid()||':'||key,0));
  select * into prior from public.vendor_verification_commands c where c.actor=auth.uid() and c.request_id=key;
  if prior.input is distinct from payload and prior.result is not null then
    raise exception 'Request ID already used with different details' using errcode='22023';
  end if;
  return prior.result;
end
$$;

create function public.vendor_verification_member(target uuid)
returns boolean language sql stable security definer set search_path=''
as $$
  select auth.uid() is not null and (coalesce(public.is_vendor_member(target),false) or exists(
    select from public.vendors v where v.id=target and v.created_by_user_id=auth.uid()))
$$;

create function public.vendor_category_available(target uuid)
returns boolean language sql stable security definer set search_path=''
as $$
  select exists(select from public.vendor_category_ancestry(target) c where c.parent_id is null)
    and not exists(select from public.vendor_category_ancestry(target) c where not c.is_active)
$$;

create function public.guard_vendor_document_identity()
returns trigger language plpgsql security invoker set search_path=''
as $$
begin
  if current_user in ('authenticated','anon') then
    if tg_op='INSERT' then
      if new.category_request_id is not null or new.replaces_document_id is not null or new.registered_by is not null then
        raise exception 'Use the authorised document registration operation' using errcode='42501';
      end if;
      return new;
    end if;
    if old.registered_by is not null or public.vendor_document_has_request_link(old.id) or old.category_request_id is not null or old.replaces_document_id is not null then
      raise exception 'Register a new document to replace submitted evidence' using errcode='42501';
    end if;
    if tg_op='UPDATE' and (new.category_request_id,new.replaces_document_id,new.registered_by)
      is distinct from (old.category_request_id,old.replaces_document_id,old.registered_by) then
      raise exception 'Document scope and version are protected' using errcode='42501';
    end if;
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end
$$;

-- Internal lookup for the invoker trigger. It only answers for the caller's own document.
create function public.vendor_document_has_request_link(document uuid)
returns boolean language sql stable security definer set search_path=''
as $$
  select exists(select from public.vendor_category_request_evidence e join public.vendor_documents d on d.id=e.document_id
    where d.id=document and public.vendor_verification_member(d.vendor_id))
$$;
revoke all on function public.vendor_document_has_request_link(uuid) from public,anon,authenticated;
grant execute on function public.vendor_document_has_request_link(uuid) to authenticated;
create trigger guard_vendor_document_identity before insert or update or delete on public.vendor_documents
for each row execute function public.guard_vendor_document_identity();

create function public.guard_vendor_category_application()
returns trigger language plpgsql security invoker set search_path=''
as $$
begin
  if current_user in ('authenticated','anon') and
    (tg_op='INSERT' or (new.vendor_id,new.category_id) is distinct from (old.vendor_id,old.category_id)) and
    exists(select from public.vendors v where v.id=new.vendor_id and (v.status in ('approved','suspended') or v.approved_at is not null)) then
    raise exception 'Use a category expansion request for an existing approved account' using errcode='42501';
  end if;
  return new;
end
$$;

create trigger guard_vendor_category_application before insert or update on public.vendor_categories
for each row execute function public.guard_vendor_category_application();

create or replace function public.vendor_document_locked(bucket text, object_name text)
returns boolean language sql stable security definer set search_path=''
as $$
  select coalesce(bucket=public.vendor_review_bucket(),false) and exists (
    select from public.vendor_documents d join public.vendors v on v.id=d.vendor_id
    where d.storage_path=object_name and public.vendor_document_object(d.vendor_id,object_name)
      and (d.reviewed_at is not null or v.status='under_review' or d.registered_by is not null
        or exists(select from public.vendor_category_request_evidence e where e.document_id=d.id))
  )
$$;

create or replace function public.vendor_category_document_checks(target uuid, category uuid)
returns table (document_type text, expiry_required boolean, document_id uuid, filename text, expires_on date, state text)
language sql stable set search_path = ''
as $$
  select r.document_type,r.expiry_required,d.id,regexp_replace(d.storage_path,'^.*/',''),d.expires_on,
    case
      when d.id is null then 'missing'
      when d.status='rejected' then 'rejected'
      when d.expires_on < timezone('Asia/Kolkata',now())::date then 'expired'
      when d.status<>'verified' or d.reviewed_at is null or d.reviewed_by is null then 'unverified'
      when r.expiry_required and d.expires_on is null then 'expiry_required'
      when not public.vendor_document_available(target,d.storage_path) then 'unavailable'
      else 'verified'
    end
  from public.vendor_category_document_rules(category) r
  left join lateral (
    select d.* from public.vendor_documents d
    where d.vendor_id=target and d.document_type=r.document_type
      and not exists(select from public.vendor_documents replacement where replacement.replaces_document_id=d.id) and (
      d.category_request_id is null or exists(select from public.vendor_category_requests q where q.id=d.category_request_id
        and q.vendor_id=target and q.category_id=category and q.state not in ('draft','rejected')))
    order by d.created_at desc,d.id desc limit 1
  ) d on true
$$;

create or replace function public.vendor_category_review_blockers(target uuid, category uuid)
returns text[] language sql stable set search_path = ''
as $$
  select coalesce(public.vendor_business_review_blockers(target),array['Vendor account is unavailable'])
    || case when not exists (select from public.vendors v where v.id=target and v.status in ('under_review','approved','suspended'))
      then array['Start account review before approving categories'] else '{}'::text[] end
    || case when not exists (
      select from (
        select distinct on(d.document_type) d.document_type,d.status,d.reviewed_at,d.reviewed_by,d.expires_on,d.storage_path
        from public.vendor_documents d where d.vendor_id=target and d.category_request_id is null
          and not exists(select from public.vendor_documents replacement where replacement.replaces_document_id=d.id)
        order by d.document_type,d.created_at desc,d.id desc
      ) current_doc where current_doc.status='verified' and current_doc.reviewed_at is not null
        and current_doc.reviewed_by is not null
        and (current_doc.expires_on is null or current_doc.expires_on>=timezone('Asia/Kolkata',now())::date)
        and public.vendor_document_available(target,current_doc.storage_path)
    ) then array['Verify at least one current private business document'] else '{}'::text[] end
    || case when not exists (select from public.vendor_categories vc where vc.vendor_id=target and vc.category_id=category)
      then array['The vendor has not requested this category'] else '{}'::text[] end
    || case when not exists (select from public.vendor_category_ancestry(category) c where c.parent_id is null)
      or exists (select from public.vendor_category_ancestry(category) c where not c.is_active)
      then array['The category and its parent categories must be active'] else '{}'::text[] end
    || coalesce((
      select array_agg(
        case d.state
          when 'missing' then 'Upload required document: '
          when 'rejected' then 'Replace rejected document: '
          when 'expired' then 'Replace expired document: '
          when 'expiry_required' then 'Record expiry when verifying: '
          when 'unavailable' then 'Restore authorised private file: '
          else 'Verify required document: '
        end || d.document_type order by d.document_type)
      from public.vendor_category_document_checks(target,category) d where d.state<>'verified'
    ),'{}'::text[])
$$;

create or replace function public.vendor_review_requirements(target uuid)
returns text[] language sql stable security definer set search_path = ''
as $$
  with current_documents as (
    select distinct on(d.document_type) d.*
    from public.vendor_documents d where d.vendor_id=target and d.category_request_id is null
      and not exists(select from public.vendor_documents replacement where replacement.replaces_document_id=d.id)
    order by d.document_type,d.created_at desc,d.id desc
  )
  select public.vendor_business_review_blockers(v.id) || array_remove(array[
    case when not exists (select from current_documents) then 'Upload business verification documents'
      when exists (select from current_documents where status <> 'verified' or reviewed_at is null or reviewed_by is null
        or expires_on < timezone('Asia/Kolkata',now())::date or not public.vendor_document_available(target,storage_path))
      then 'Verify current, unexpired private documents for each submitted type' end,
    case when not exists (select from public.vendor_categories where vendor_id=v.id) then 'Select at least one product category'
      when exists (select from public.vendor_categories vc where vc.vendor_id=v.id and vc.approved_at is null)
      then 'Approve each requested active category' end
  ],null) || coalesce((
    select array_agg(distinct blocker order by blocker)
    from public.vendor_categories vc
    cross join lateral unnest(public.vendor_category_review_blockers(v.id,vc.category_id)) as x(blocker)
    where vc.vendor_id=v.id and blocker<>all(public.vendor_business_review_blockers(v.id))
  ),'{}'::text[])
  from public.vendors v where v.id=target
$$;

create or replace function public.admin_review_vendor_evidence_dated(
  target uuid, evidence uuid, operation text, note text, valid_until date default null
)
returns void language plpgsql security definer set search_path = ''
as $$
declare
  account_status text;
  item public.vendor_documents;
  next_status text;
  message_title text;
  review_table text;
  previous_status text;
begin
  perform public.require_vendor_admin(target);
  select v.status into strict account_status from public.vendors v where v.id=target for update;
  if account_status not in ('under_review','approved') then
    raise exception 'Start account review before reviewing evidence';
  end if;
  note := nullif(btrim(note),'');
  if length(note)>2000 then raise exception 'Review notes must be at most 2,000 characters'; end if;

  if operation in ('approve_category','request_category_corrections') then
    review_table := 'vendor_categories';
    previous_status := 'pending';
    if exists(select from public.vendor_category_requests r where r.vendor_id=target and r.category_id=evidence) then
      raise exception 'Review this category in its expansion request';
    end if;
    if operation='approve_category' then
      update public.vendor_categories vc set approved_at=now(),approved_by=auth.uid(),review_note=coalesce(note,vc.review_note)
      where vc.vendor_id=target and vc.category_id=evidence and vc.approved_at is null;
      if not found then raise exception 'No pending category request was found'; end if;
      next_status := 'approved';
      message_title := 'Category request approved';
    else
      if note is null then raise exception 'Correction instructions are required'; end if;
      update public.vendor_categories vc
      set review_note=note,corrections_requested_at=now(),corrections_requested_by=auth.uid()
      where vc.vendor_id=target and vc.category_id=evidence and vc.approved_at is null;
      if not found then raise exception 'No pending category request was found'; end if;
      next_status := 'corrections_requested';
      message_title := 'Category corrections requested';
    end if;
    message_title := message_title || ': ' || (select c.name from public.categories c where c.id=evidence);
  elsif operation in ('verify_document','reject_document','replace_document') then
    review_table := 'vendor_documents';
    select * into strict item from public.vendor_documents d where d.id=evidence and d.vendor_id=target for update;
    if exists(select from public.vendor_category_requests q where q.id=item.category_request_id and q.state='draft') then
      raise exception 'The vendor has not submitted this evidence' using errcode='42501';
    end if;
    previous_status := item.status;
    if operation='verify_document' then
      if (item.status<>'pending' and not (item.status='verified' and item.expires_on is null and valid_until is not null))
        or not public.vendor_document_available(target,item.storage_path) then
        raise exception 'Select a pending private document or record the missing expiry of a verified document';
      end if;
      if valid_until is null and exists (
        select from public.vendor_categories vc
        cross join lateral public.vendor_category_document_rules(vc.category_id) r
        where vc.vendor_id=target and r.document_type=item.document_type and r.expiry_required
          and item.category_request_id is null
        union all
        select from public.vendor_category_requests q cross join lateral public.vendor_category_document_rules(q.category_id) r
        where q.vendor_id=target and r.document_type=item.document_type and r.expiry_required
          and (q.id=item.category_request_id or (item.category_request_id is null and q.state not in ('draft','rejected')))
      ) then raise exception 'Record the expiry date shown on this document'; end if;
    elsif note is null then raise exception 'A rejection or replacement reason is required'; end if;
    next_status := case when operation='verify_document' then 'verified' else 'rejected' end;
    if previous_status=next_status and operation<>'verify_document' then
      raise exception 'This document already has that review status';
    end if;
    message_title := case operation when 'verify_document' then 'Document verified'
      when 'replace_document' then 'Replacement document requested' else 'Document rejected' end;
    update public.vendor_documents d set status=next_status,reviewed_at=now(),reviewed_by=auth.uid(),
      review_note=note,expires_on=case when operation='verify_document' then valid_until else d.expires_on end
    where d.id=evidence and d.vendor_id=target;
  else raise exception 'Unknown evidence action' using errcode='22023';
  end if;
  insert into public.vendor_notifications(vendor_id,title,body,destination) values(target,message_title,coalesce(note,message_title),
    case when review_table='vendor_documents' then '/documents?document='||evidence else '/onboarding' end);
  insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
    values(auth.uid(),'vendor.'||operation,review_table,evidence::text,jsonb_build_object('status',previous_status),
      jsonb_build_object('vendor_id',target,'status',next_status,'note',note,
        'expires_on',case when operation='verify_document' then valid_until end));
end
$$;

create or replace function public.admin_review_vendor(target uuid, operation text, note text, attest boolean default false)
returns void language plpgsql security definer set search_path = ''
as $$
declare
  account public.vendors;
  next_status text;
  message_title text;
  blockers text[];
begin
  perform public.require_vendor_admin(target);
  select * into strict account from public.vendors where id=target for update;
  note := nullif(btrim(note),'');
  if length(note) > 2000 or (operation <> 'start' and note is null) then
    raise exception 'Enter review remarks of up to 2,000 characters' using errcode = '22023';
  end if;
  case operation
    when 'start' then
      if account.status <> 'pending_verification' or not account.onboarding_completed then
        raise exception 'Only submitted accounts can enter review';
      end if;
      next_status := 'under_review';
      message_title := 'Verification started';
    when 'approve' then
      if account.status <> 'under_review' or attest is distinct from true then
        raise exception 'Start review and confirm the business, bank and applicable tax evidence before approval';
      end if;
      blockers := public.vendor_review_requirements(target);
      if cardinality(blockers) > 0 then raise exception '%', array_to_string(blockers, '; '); end if;
      next_status := 'approved';
      message_title := 'Vendor account approved';
    when 'corrections' then
      if account.status not in ('pending_verification','under_review') then raise exception 'Account is not in review'; end if;
      next_status := 'draft';
      message_title := 'Corrections or additional documents required';
    when 'reject' then
      if account.status not in ('pending_verification','under_review') then raise exception 'Account is not in review'; end if;
      next_status := 'rejected';
      message_title := 'Vendor account rejected';
    when 'suspend' then
      if account.status <> 'approved' then raise exception 'Only approved accounts can be suspended'; end if;
      next_status := 'suspended';
      message_title := 'Vendor account suspended';
    when 'reactivate' then
      if account.status <> 'suspended' or account.approved_at is null then raise exception 'A prior approval is required'; end if;
      blockers := public.vendor_review_requirements(target);
      if cardinality(blockers) > 0 then raise exception '%', array_to_string(blockers, '; '); end if;
      next_status := 'approved';
      message_title := 'Vendor account reactivated';
    else raise exception 'Unknown review action' using errcode = '22023';
  end case;

  update public.vendors set status=next_status, reviewed_by=auth.uid(), reviewed_at=now(), verification_remarks=note,
    onboarding_completed=case when operation='corrections' then false else account.onboarding_completed end,
    approved_by=case when operation='approve' then auth.uid() else account.approved_by end,
    approved_at=case when operation='approve' then now() else account.approved_at end
  where id=target;

  insert into public.vendor_notifications(vendor_id,title,body,destination)
    values(target,message_title,coalesce(note,'Factory1800 has started reviewing your submission.'),'/onboarding');
  insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
    values(auth.uid(),'vendor.' || operation,'vendors',target::text,jsonb_build_object('status',account.status),
      jsonb_build_object('status',next_status,'note',note,'evidence_confirmed',operation='approve' and attest));
end
$$;

create or replace function public.notify_admins_of_vendor_event()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare
  row_data jsonb := to_jsonb(new);
  event_title text;
  destination text;
begin
  case tg_table_name
    when 'vendors' then
      if tg_op='INSERT' then
        event_title := 'New vendor registration';
        destination := '/admin/vendors/'||new.id;
      elsif new.status='pending_verification' and old.status is distinct from new.status then
        event_title := 'Vendor verification submitted';
        destination := '/admin/vendors/approvals';
      end if;
    when 'vendor_documents' then
      if not exists(select from public.vendor_category_requests q where q.id=(row_data->>'category_request_id')::uuid and q.state='draft') then
        event_title := 'New vendor document';
        destination := '/admin/vendors/'||(row_data->>'vendor_id')||'?tab=documents&document='||(row_data->>'id');
      end if;
    when 'vendor_categories' then
      if not exists(select from public.vendor_category_requests q where q.vendor_id=(row_data->>'vendor_id')::uuid
        and q.category_id=(row_data->>'category_id')::uuid and q.state='under_review') then
        event_title := 'Vendor category request'; destination := '/admin/vendors/categories/legacy';
      end if;
    when 'vendor_products' then
      if new.approval_status='submitted' and (tg_op='INSERT' or old.approval_status is distinct from new.approval_status) then
        event_title := 'Vendor product submitted';
        destination := '/admin/vendors/products/'||new.id;
      end if;
    when 'vendor_quotes' then
      if new.status='submitted' and (tg_op='INSERT' or old.status is distinct from new.status) then
        event_title := 'Vendor quotation submitted'; destination := '/admin/vendors/quotations';
      end if;
    when 'vendor_support_tickets' then event_title := 'New vendor support ticket'; destination := '/admin/vendors/support/'||new.id;
    when 'vendor_return_cases' then event_title := 'New vendor return case'; destination := '/admin/vendors/returns';
    when 'vendor_settlements' then event_title := 'New vendor settlement'; destination := '/admin/vendors/settlements';
    else return new;
  end case;

  if event_title is not null then
    insert into public.notifications(user_id,type,title,body,data)
      select distinct ur.user_id,'vendor_activity',event_title,'Open Vendor Management to review the record.',
        jsonb_build_object('url',destination,'vendor_id',coalesce(row_data->>'vendor_id',row_data->>'id'))
      from public.user_roles ur join public.roles r on r.id=ur.role_id where r.code='admin';
  end if;
  return new;
end
$$;


create function public.vendor_category_request_checklist(target uuid, category uuid)
returns jsonb language sql stable set search_path=''
as $$
  select jsonb_build_object(
    'requirements',coalesce((select jsonb_agg(to_jsonb(d) order by d.document_type)
      from public.vendor_category_document_checks(target,category) d),'[]'),
    'blockers',array_remove(public.vendor_category_review_blockers(target,category),'The vendor has not requested this category'))
$$;

create function public.vendor_category_permissions(target uuid)
returns jsonb language plpgsql stable security definer set search_path=''
as $$
begin
  if not public.vendor_verification_member(target) then raise exception 'Vendor unavailable' using errcode='42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'parent_id',c.parent_id,'parent_name',parent.name,
    'approved_at',vc.approved_at,'can_submit_products',public.vendor_operational_member(target) and public.catalog_vendor_eligible(target,c.id),
    'can_request',public.vendor_operational_member(target) and vc.approved_at is null and q.id is null and public.vendor_category_available(c.id),
    'request_id',q.id,'request_state',q.state,
    'document_rules',coalesce((select jsonb_agg(to_jsonb(r) order by r.document_type) from public.vendor_category_document_rules(c.id) r),'[]'))
    order by coalesce(parent.name,c.name),c.name,c.id)
    from public.categories c left join public.categories parent on parent.id=c.parent_id
    left join public.vendor_categories vc on vc.category_id=c.id and vc.vendor_id=target
    left join public.vendor_category_requests q on q.category_id=c.id and q.vendor_id=target and q.state not in ('approved','rejected')
    where public.vendor_category_available(c.id) or vc.approved_at is not null),'[]');
end
$$;

create function public.vendor_document_rows(target uuid)
returns table (id uuid, document_type text, status text, filename text, mime_type text, size_bytes text,
  created_at timestamptz, reviewed_at timestamptz, reviewed_by uuid, review_note text, expires_on date,
  category_request_id uuid, replaces_document_id uuid, replaced_by uuid, preview_available boolean, expiry_required boolean)
language sql stable set search_path=''
as $$
  select d.id,d.document_type,d.status,regexp_replace(d.storage_path,'^.*/',''),o.metadata->>'mimetype',o.metadata->>'size',
    d.created_at,d.reviewed_at,d.reviewed_by,d.review_note,d.expires_on,d.category_request_id,d.replaces_document_id,
    (select replacement.id from public.vendor_documents replacement where replacement.replaces_document_id=d.id),
    public.vendor_document_available(target,d.storage_path),
    exists(select from public.vendor_categories vc cross join lateral public.vendor_category_document_rules(vc.category_id) r
      where vc.vendor_id=target and d.category_request_id is null and r.expiry_required and r.document_type=d.document_type
      union all select from public.vendor_category_requests q cross join lateral public.vendor_category_document_rules(q.category_id) r
      where q.vendor_id=target and (q.id=d.category_request_id or (d.category_request_id is null and q.state not in ('draft','rejected')))
        and r.expiry_required and r.document_type=d.document_type)
  from public.vendor_documents d left join storage.objects o on o.bucket_id=public.vendor_review_bucket()
    and o.name=d.storage_path and public.vendor_document_object(target,o.name)
  where d.vendor_id=target
$$;

create function public.vendor_documents_status(target uuid)
returns jsonb language plpgsql stable security definer set search_path=''
as $$
begin
  if not public.vendor_verification_member(target) then raise exception 'Vendor unavailable' using errcode='42501'; end if;
  return coalesce((select jsonb_agg(to_jsonb(d)-'reviewed_by'||jsonb_build_object('preview_available',
      d.preview_available and public.vendor_private_storage_access(public.vendor_review_bucket(),raw.storage_path,false))
    order by d.created_at desc,d.id)
    from public.vendor_document_rows(target) d join public.vendor_documents raw on raw.id=d.id),'[]');
end
$$;

create function public.vendor_document_location(target uuid,evidence uuid)
returns jsonb language plpgsql stable security definer set search_path=''
as $$
declare path text; bucket text:=public.vendor_review_bucket();
begin
  if not public.vendor_verification_member(target) then raise exception 'Vendor unavailable' using errcode='42501'; end if;
  select d.storage_path into path from public.vendor_documents d where d.id=evidence and d.vendor_id=target;
  if not coalesce(public.vendor_document_available(target,path),false) or
    not coalesce(public.vendor_private_storage_access(bucket,path,false),false) then
    raise exception 'Document unavailable' using errcode='42501';
  end if;
  return jsonb_build_object('bucket',bucket,'path',path);
end
$$;

create function public.vendor_verification_storage(target uuid)
returns jsonb language plpgsql stable security definer set search_path=''
as $$
declare bucket text:=public.vendor_review_bucket();
begin
  if not public.vendor_verification_member(target) then raise exception 'Vendor unavailable' using errcode='42501'; end if;
  return jsonb_build_object(
    'bucket',bucket,'prefix',target::text||'/',
    'max_bytes',(select least(coalesce(b.file_size_limit,10485760),10485760) from storage.buckets b where b.id=bucket),
    'mime_types',coalesce((select jsonb_agg(t order by t) from storage.buckets b
      cross join unnest(array['application/pdf','image/jpeg','image/png','image/webp']) t
      where b.id=bucket and (b.allowed_mime_types is null or t=any(b.allowed_mime_types))),'[]'),
    'can_upload',coalesce(public.vendor_private_storage_access(bucket,target::text||'/document',true),false)
  );
end
$$;

create function public.vendor_register_document(target uuid, document_type text, storage_path text,
  request_id uuid, category_request uuid default null, replaces uuid default null)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare payload jsonb; replay jsonb; account text; stored jsonb; previous public.vendor_documents; inserted uuid;
  q public.vendor_category_requests; bucket text:=public.vendor_review_bucket(); bytes numeric; limit_bytes bigint; allowed_types text[];
begin
  if not public.vendor_verification_member(target) then raise exception 'Vendor unavailable' using errcode='42501'; end if;
  payload:=jsonb_build_array('document',target,document_type,storage_path,category_request,replaces);
  replay:=public.vendor_verification_replay(request_id,payload);
  if replay is not null then return replay; end if;
  select v.status into strict account from public.vendors v where v.id=target for update;
  if account not in ('draft','pending_verification','rejected','approved') or
    not coalesce(public.vendor_document_object(target,storage_path),false) or
    not coalesce(public.vendor_private_storage_access(bucket,storage_path,true),false) then
    raise exception 'Document upload is unavailable' using errcode='42501';
  end if;
  if not coalesce(length(btrim(document_type)) between 1 and 80,false) or document_type<>btrim(document_type) then
    raise exception 'Provide a document type of up to 80 characters';
  end if;
  if category_request is not null then
    select * into q from public.vendor_category_requests r where r.id=category_request and r.vendor_id=target;
    if account<>'approved' or q.id is null or q.state not in ('draft','corrections_requested','approved') then
      raise exception 'This category request is not open for uploads' using errcode='42501';
    end if;
  end if;
  if replaces is not null then
    select * into previous from public.vendor_documents d where d.id=replaces and d.vendor_id=target;
    if previous.id is null or previous.document_type<>document_type or previous.category_request_id is distinct from category_request
      or previous.status not in ('verified','rejected') then raise exception 'Select a reviewed document from the same scope'; end if;
  end if;
  select o.metadata,least(coalesce(b.file_size_limit,10485760),10485760),b.allowed_mime_types into stored,limit_bytes,allowed_types
  from storage.objects o join storage.buckets b on b.id=o.bucket_id
  where o.bucket_id=bucket and o.name=storage_path;
  if stored->>'size' ~ '^[0-9]{1,12}$' then bytes:=(stored->>'size')::numeric; end if;
  if not coalesce(stored->>'mimetype' in ('application/pdf','image/jpeg','image/png','image/webp'),false)
    or (allowed_types is not null and not coalesce((stored->>'mimetype')=any(allowed_types),false))
    or not coalesce(bytes between 1 and limit_bytes,false) then
    raise exception 'Upload a private PDF, JPEG, PNG or WebP within the verification bucket limit';
  end if;
  if exists(select from public.vendor_documents d where d.storage_path=vendor_register_document.storage_path) then
    raise exception 'Use a new unique private object key';
  end if;
  insert into public.vendor_documents(vendor_id,document_type,storage_path,status,category_request_id,replaces_document_id,registered_by,created_at)
    values(target,document_type,storage_path,'pending',category_request,replaces,auth.uid(),clock_timestamp()) returning id into inserted;
  replay:=jsonb_build_object('id',inserted,'status','pending');
  insert into public.vendor_verification_commands values(auth.uid(),request_id,payload,replay);
  return replay;
end
$$;

create function public.vendor_onboarding_submission_blockers(target uuid)
returns text[] language sql stable set search_path=''
as $$
  select array_remove(public.vendor_business_review_blockers(target),'Complete and submit onboarding')
    || case when not exists(select from public.vendor_categories vc where vc.vendor_id=target)
      then array['Select at least one active category'] else '{}'::text[] end
    || array(select 'Category unavailable: '||c.name from public.vendor_categories vc join public.categories c on c.id=vc.category_id
      where vc.vendor_id=target and not public.vendor_category_available(c.id))
    || case when not exists(select from public.vendor_documents d where d.vendor_id=target and d.category_request_id is null
      and d.status in ('pending','verified') and public.vendor_document_available(target,d.storage_path))
      then array['Upload business verification documents'] else '{}'::text[] end
    || array(select distinct 'Upload a current document for '||r.document_type from public.vendor_categories vc
      cross join lateral public.vendor_category_document_checks(target,vc.category_id) r
      where vc.vendor_id=target and r.state in ('missing','rejected','expired','unavailable'))
$$;

create function public.vendor_onboarding_status(target uuid)
returns jsonb language plpgsql stable security definer set search_path=''
as $$
declare v public.vendors; blockers text[];
begin
  if not public.vendor_verification_member(target) then raise exception 'Vendor unavailable' using errcode='42501'; end if;
  select * into strict v from public.vendors where id=target;
  blockers:=public.vendor_onboarding_submission_blockers(target);
  return jsonb_build_object('id',target,'status',v.status,'store_name',v.store_name,'business_name',v.business_name,
    'onboarding_step',v.onboarding_step,'completed',v.onboarding_completed,'updated_at',v.updated_at,
    'submitted_at',v.submitted_at,'reviewed_at',v.reviewed_at,'remarks',v.verification_remarks,
    'submission_blockers',blockers,'review_blockers',public.vendor_review_requirements(target),
    'can_edit',v.status in ('draft','rejected','pending_verification'),
    'can_upload',(public.vendor_verification_storage(target)->>'can_upload')::boolean,
    'can_submit',v.created_by_user_id=auth.uid() and v.status in ('draft','rejected') and cardinality(blockers)=0,
    'bank_on_file',exists(select from public.vendor_bank_accounts b where b.vendor_id=target and nullif(btrim(b.encrypted_account_number),'') is not null),
    'history',coalesce((select jsonb_agg(row_to_json(e) order by e.created_at desc,e.id desc) from (
      select l.id,l.created_at,l.action,l.old_data->>'status' as from_status,l.new_data->>'status' as status,l.new_data->>'note' as note
      from public.audit_logs l where l.table_name='vendors' and l.record_id=target::text and l.action like 'vendor.%'
      order by l.created_at desc,l.id desc limit 100
    ) e),'[]'));
end
$$;

create function public.vendor_submit_onboarding(target uuid, expected_updated_at timestamptz, request_id uuid)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare v public.vendors; blockers text[]; payload jsonb; replay jsonb;
begin
  if not exists(select from public.vendors a where a.id=target and a.created_by_user_id=auth.uid()) then
    raise exception 'Only the vendor account owner may submit onboarding' using errcode='42501';
  end if;
  payload:=jsonb_build_array('onboarding',target,expected_updated_at);
  replay:=public.vendor_verification_replay(request_id,payload);
  if replay is not null then return replay; end if;
  select * into strict v from public.vendors a where a.id=target and a.created_by_user_id=auth.uid() for update;
  if v.updated_at is distinct from expected_updated_at then raise exception 'Account changed. Refresh before submitting.' using errcode='40001'; end if;
  if v.status not in ('draft','rejected') then raise exception 'Only a draft or corrected application can be submitted'; end if;
  blockers:=public.vendor_onboarding_submission_blockers(target);
  if cardinality(blockers)>0 then raise exception '%',array_to_string(blockers,' • ') using errcode='23514'; end if;
  update public.vendors set status='pending_verification',onboarding_completed=true where id=target
    returning jsonb_build_object('id',id,'status',status,'updated_at',updated_at) into replay;
  insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
    values(auth.uid(),'vendor.onboarding_submitted','vendors',target::text,jsonb_build_object('status',v.status),
      jsonb_build_object('status','pending_verification'));
  insert into public.vendor_verification_commands values(auth.uid(),request_id,payload,replay);
  return replay;
end
$$;

create function public.vendor_category_request_actions(state text, operational boolean, side text)
returns text[] language sql immutable set search_path=''
as $$
  select case when not operational then '{}'::text[]
    when side='vendor' and state in ('draft','corrections_requested') then array['submit']
    when side='admin' and state in ('submitted','resubmitted') then array['start']
    when side='admin' and state='under_review' then array['corrections','approve','reject']
    when side='vendor' and state='rejected' then array['reapply']
    else '{}'::text[] end
$$;

create function public.vendor_category_request_command(target uuid, supplier uuid, category uuid, side text, action text,
  expected_revision integer, request_id uuid, body jsonb default '{}')
returns jsonb language plpgsql security definer set search_path=''
as $$
declare q public.vendor_category_requests; v public.vendors; payload jsonb; replay jsonb; reason text; examples text;
  ids uuid[]; checklist jsonb; next_state text; latest_rejected uuid;
begin
  if side='admin' then perform public.require_vendor_admin(supplier);
  elsif side is distinct from 'vendor' or not public.vendor_operational_member(supplier) then
    raise exception 'Vendor unavailable' using errcode='42501';
  end if;
  if jsonb_typeof(body) is distinct from 'object' then raise exception 'Provide a request object'; end if;
  payload:=jsonb_build_array('category',target,supplier,category,side,action,expected_revision,body);
  replay:=public.vendor_verification_replay(request_id,payload);
  if replay is not null then return replay; end if;
  select * into strict v from public.vendors where id=supplier for update;
  if v.status<>'approved' or not public.vendor_category_available(category) then
    raise exception 'An approved account and active category are required' using errcode='42501';
  end if;
  if side='vendor' and not public.vendor_operational_member(supplier) then raise exception 'Vendor unavailable' using errcode='42501'; end if;
  if target is null or action='reapply' then
    if exists(select from public.vendor_categories c where c.vendor_id=supplier and c.category_id=category and c.approved_at is not null) then
      raise exception 'This exact category is already approved';
    end if;
    if side<>'vendor' or not coalesce(action in ('create','reapply'),false) then raise exception 'Choose a valid request action' using errcode='42501'; end if;
    if target is null and (action<>'create' or expected_revision is distinct from 0) then raise exception 'Invalid draft request'; end if;
    if target is not null and not exists(select from public.vendor_category_requests r where r.id=target and r.vendor_id=supplier
      and r.category_id=category and r.state='rejected' and r.revision=expected_revision) then
      raise exception 'Select the latest rejected application to reapply' using errcode='40001';
    end if;
    select r.id into latest_rejected from public.vendor_category_requests r where r.vendor_id=supplier and r.category_id=category
      and r.state='rejected' order by r.created_at desc,r.id desc limit 1;
    if target is not null and target is distinct from latest_rejected then raise exception 'Reapply from the latest rejected request' using errcode='40001'; end if;
    if exists(select from public.vendor_category_requests r where r.vendor_id=supplier and r.category_id=category
      and r.state not in ('approved','rejected')) then raise exception 'An open request already exists for this category' using errcode='23505'; end if;
    insert into public.vendor_category_requests(vendor_id,category_id,previous_request)
      values(supplier,category,latest_rejected) returning * into q;
    replay:=jsonb_build_object('id',q.id,'reference',q.reference,'state',q.state,'revision',q.revision,'version',q.version);
    insert into public.vendor_verification_commands values(auth.uid(),request_id,payload,replay);
    return replay;
  end if;
  select * into q from public.vendor_category_requests r where r.id=target and r.vendor_id=supplier and r.category_id=category for update;
  if not found or (side='admin' and q.state='draft') then raise exception 'Request unavailable' using errcode='42501'; end if;
  if expected_revision is distinct from q.revision then raise exception 'Request changed. Refresh before continuing.' using errcode='40001'; end if;
  if not coalesce(action=any(public.vendor_category_request_actions(q.state,true,side)),false) then
    raise exception 'This action is unavailable for the current state' using errcode='42501';
  end if;
  reason:=nullif(btrim(body->>'reason'),'');
  if length(reason)>2000 or (action in ('submit','corrections','reject') and reason is null) then
    raise exception 'Provide a reason of up to 2,000 characters';
  end if;
  if action='submit' then
    examples:=nullif(btrim(body->>'examples'),'');
    if length(examples)>4000 or jsonb_typeof(coalesce(body->'document_ids','[]')) is distinct from 'array'
      or jsonb_array_length(coalesce(body->'document_ids','[]'))>30 then raise exception 'Check examples and supporting documents'; end if;
    ids:=array(select distinct item::uuid from jsonb_array_elements_text(coalesce(body->'document_ids','[]')) item);
    if exists(select from unnest(ids) id where not exists(
      select from public.vendor_documents d where d.id=id and d.vendor_id=supplier
        and (d.category_request_id is null or d.category_request_id=q.id)
        and public.vendor_document_available(supplier,d.storage_path)
    )) then raise exception 'Attach evidence belonging to this vendor and request' using errcode='42501'; end if;
    -- Promote the first draft inside this transaction so scoped files enter the submitted snapshot.
    if q.version=0 then
      update public.vendor_category_requests set state='submitted' where id=q.id;
    end if;
    checklist:=public.vendor_category_request_checklist(supplier,category);
    insert into public.vendor_category_request_versions values(q.id,q.version+1,reason,examples,checklist,auth.uid(),clock_timestamp());
    insert into public.vendor_category_request_evidence
      select q.id,q.version+1,id from (
        select unnest(ids) as id
        union select (item->>'document_id')::uuid from jsonb_array_elements(checklist->'requirements') item
          where item->>'document_id' is not null
        union select d.id from public.vendor_documents d where d.category_request_id=q.id
      ) documents;
    next_state:=case when q.version=0 then 'submitted' else 'resubmitted' end;
  elsif action='approve' then
    -- Existing trigger rechecks exact category, business data, evidence, expiry and private availability.
    insert into public.vendor_categories(vendor_id,category_id) values(supplier,category)
      on conflict(vendor_id,category_id) do nothing;
    update public.vendor_categories set approved_at=clock_timestamp(),approved_by=auth.uid(),review_note=reason
      where vendor_id=supplier and category_id=category and approved_at is null;
    if not found then raise exception 'This category was already approved'; end if;
    next_state:='approved';
  else
    next_state:=case action when 'start' then 'under_review' when 'corrections' then 'corrections_requested' else 'rejected' end;
  end if;
  update public.vendor_category_requests r set state=next_state,revision=r.revision+1,
    version=r.version+case when action='submit' then 1 else 0 end,
    updated_at=clock_timestamp(),submitted_at=case when action='submit' then clock_timestamp() else r.submitted_at end,
    reviewed_by=case when side='admin' then auth.uid() when action='submit' then null else r.reviewed_by end,
    decided_at=case when action in ('approve','reject','corrections') then clock_timestamp() else null end
    where r.id=q.id returning * into q;
  insert into public.vendor_category_request_events(request_id,action,state,version,reason,actor_id)
    values(q.id,action,q.state,q.version,case when side='admin' then reason end,auth.uid());
  if action='submit' then
    insert into public.notifications(user_id,type,title,body,data)
      select distinct u.user_id,'vendor.category_'||q.state,'Vendor category request '||q.state,q.reference,
        jsonb_build_object('url','/admin/vendors/categories/'||q.id,'request_id',q.id)
      from public.user_roles u join public.roles r on r.id=u.role_id where r.code='admin'
        and not coalesce(u.user_id=v.created_by_user_id,false)
        and not exists(select from public.vendor_users m where m.vendor_id=supplier and m.user_id=u.user_id);
  else
    insert into public.vendor_notifications(vendor_id,title,body,destination)
      values(supplier,'Category request '||replace(q.state,'_',' '),q.reference||coalesce(' · '||reason,''),
        '/category-requests/'||q.id);
    insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
      values(auth.uid(),'vendor.category_'||action,'vendor_category_requests',q.id::text,
        jsonb_build_object('vendor_id',supplier,'category_id',category,'state',q.state,'note',reason));
  end if;
  replay:=jsonb_build_object('id',q.id,'reference',q.reference,'state',q.state,'revision',q.revision,'version',q.version);
  insert into public.vendor_verification_commands values(auth.uid(),request_id,payload,replay);
  return replay;
end
$$;

create function public.vendor_category_request_list(side text, supplier uuid default null, status_filter text default null,
  category uuid default null, search text default '', from_date date default null, to_date date default null, page_number integer default 1)
returns jsonb language plpgsql stable security definer set search_path=''
as $$
begin
  if side='admin' then perform public.require_vendor_admin(supplier);
  elsif side is distinct from 'vendor' or not public.vendor_verification_member(supplier) then
    raise exception 'Vendor unavailable' using errcode='42501';
  end if;
  if not coalesce(page_number between 1 and 100000,false) or length(coalesce(search,''))>120 or from_date>to_date
    or (status_filter is not null and status_filter not in ('pending','draft','submitted','under_review','corrections_requested',
      'resubmitted','approved','rejected','history')) then raise exception 'Invalid request filters'; end if;
  return (with filtered as materialized (
    select r.*,v.business_name,v.store_name,c.name category_name,p.name parent_name,s.reason
    from public.vendor_category_requests r join public.vendors v on v.id=r.vendor_id
    join public.categories c on c.id=r.category_id left join public.categories p on p.id=c.parent_id
    left join public.vendor_category_request_versions s on s.request_id=r.id and s.version=r.version
    where (supplier is null or r.vendor_id=supplier) and (side='vendor' or r.state<>'draft')
      and (side='vendor' or (not coalesce(public.is_vendor_member(v.id),false) and v.created_by_user_id is distinct from auth.uid()))
      and (category is null or category in (c.id,c.parent_id))
      and (from_date is null or (r.submitted_at at time zone 'Asia/Kolkata')::date>=from_date)
      and (to_date is null or (r.submitted_at at time zone 'Asia/Kolkata')::date<=to_date)
      and strpos(lower(concat_ws(' ',r.reference,v.business_name,v.store_name,c.name,p.name,s.reason)),lower(btrim(coalesce(search,''))))>0
  ), matching as materialized (
    select * from filtered f where status_filter is null or f.state=status_filter
      or (status_filter='pending' and f.state in ('submitted','resubmitted'))
      or (status_filter='history' and f.state in ('approved','rejected'))
  )
  select jsonb_build_object('count',(select count(*) from matching),'counts',(select jsonb_build_object(
      'all',count(*),'pending',count(*) filter(where state in ('submitted','resubmitted')),
      'under_review',count(*) filter(where state='under_review'),'corrections_requested',count(*) filter(where state='corrections_requested'),
      'approved',count(*) filter(where state='approved'),'rejected',count(*) filter(where state='rejected'),
      'history',count(*) filter(where state in ('approved','rejected'))) from filtered),
    'rows',coalesce((select jsonb_agg((to_jsonb(f)-case when side='vendor' then 'reviewed_by' else '' end)||jsonb_build_object(
      'ready',jsonb_array_length(public.vendor_category_request_checklist(f.vendor_id,f.category_id)->'blockers')=0,
      'approved_categories',coalesce((select jsonb_agg(c.name order by c.name,c.id) from public.vendor_categories vc
        join public.categories c on c.id=vc.category_id where vc.vendor_id=f.vendor_id and vc.approved_at is not null),'[]'))
      order by f.updated_at desc,f.id)
      from (select * from matching order by updated_at desc,id limit 25 offset (page_number-1)*25) f),'[]')));
end
$$;

create function public.vendor_category_request_detail(target uuid, side text)
returns jsonb language plpgsql stable security definer set search_path=''
as $$
declare q public.vendor_category_requests; v public.vendors; actions text[];
begin
  if side='admin' then perform public.require_vendor_admin(); end if;
  select * into q from public.vendor_category_requests where id=target;
  if not found then raise exception 'Request unavailable' using errcode='42501'; end if;
  if side='admin' then
    perform public.require_vendor_admin(q.vendor_id);
    if q.state='draft' then raise exception 'Request unavailable' using errcode='42501'; end if;
  elsif side is distinct from 'vendor' or not public.vendor_verification_member(q.vendor_id) then
    raise exception 'Request unavailable' using errcode='42501';
  end if;
  select * into v from public.vendors where id=q.vendor_id;
  actions:=public.vendor_category_request_actions(q.state,v.status='approved' and public.vendor_category_available(q.category_id)
    and (side='admin' or public.vendor_operational_member(q.vendor_id)),side);
  if q.state='rejected' and (exists(select from public.vendor_categories vc where vc.vendor_id=q.vendor_id
      and vc.category_id=q.category_id and vc.approved_at is not null)
    or exists(select from public.vendor_category_requests r where r.vendor_id=q.vendor_id and r.category_id=q.category_id
      and r.previous_request=q.id)) then
    actions:='{}';
  end if;
  return (to_jsonb(q)-case when side='vendor' then 'reviewed_by' else '' end)||jsonb_build_object(
    'vendor_name',v.business_name,'vendor_status',v.status,'allowed_actions',actions,
    'category',(select jsonb_build_object('name',c.name,'parent_name',p.name) from public.categories c
      left join public.categories p on p.id=c.parent_id where c.id=q.category_id),
    'approved_categories',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name) order by c.name)
      from public.vendor_categories vc join public.categories c on c.id=vc.category_id where vc.vendor_id=q.vendor_id and vc.approved_at is not null),'[]'),
    'checklist',public.vendor_category_request_checklist(q.vendor_id,q.category_id),
    'versions',coalesce((select jsonb_agg((to_jsonb(s)-case when side='vendor' then 'submitted_by' else '' end)
      ||jsonb_build_object('document_ids',coalesce((select jsonb_agg(e.document_id order by e.document_id)
        from public.vendor_category_request_evidence e where e.request_id=s.request_id and e.version=s.version),'[]'))
      order by s.version desc) from public.vendor_category_request_versions s where s.request_id=q.id),'[]'),
    'documents',coalesce((select jsonb_agg(case when side='vendor' then to_jsonb(d)-'reviewed_by'||jsonb_build_object(
        'preview_available',d.preview_available and public.vendor_private_storage_access(public.vendor_review_bucket(),raw.storage_path,false))
        else to_jsonb(d) end order by d.created_at desc,d.id)
      from public.vendor_document_rows(q.vendor_id) d join public.vendor_documents raw on raw.id=d.id where d.category_request_id=q.id
        or (d.category_request_id is null and exists(select from public.vendor_category_document_rules(q.category_id) r where r.document_type=d.document_type))
        or exists(select from public.vendor_category_request_evidence e where e.document_id=d.id and e.request_id=q.id)),'[]'),
    'events',coalesce((select jsonb_agg(to_jsonb(e)-case when side='vendor' then 'actor_id' else '' end order by e.id desc)
      from public.vendor_category_request_events e where e.request_id=q.id),'[]'));
end
$$;

create function public.admin_vendor_documents(target uuid default null, page_number integer default 1)
returns jsonb language plpgsql stable security definer set search_path=''
as $$
begin
  perform public.require_vendor_admin();
  if not coalesce(page_number between 1 and 100000,false) then raise exception 'Invalid document page'; end if;
  return (with docs as materialized (
    select d.id,d.vendor_id,d.created_at from public.vendor_documents d where (target is null or d.vendor_id=target)
      and not exists(select from public.vendor_category_requests q where q.id=d.category_request_id and q.state='draft')
  ), page as (
    select * from docs order by created_at desc,id limit 25 offset (page_number-1)*25
  ) select jsonb_build_object('count',(select count(*) from docs),'rows',coalesce((select jsonb_agg(to_jsonb(d)||
    jsonb_build_object('vendor_id',p.vendor_id,'vendor_name',v.store_name,'request_reference',q.reference)
    order by p.created_at desc,p.id)
    from page p join public.vendors v on v.id=p.vendor_id join lateral public.vendor_document_rows(p.vendor_id) d on d.id=p.id
    left join public.vendor_category_requests q on q.id=d.category_request_id),'[]')));
end
$$;

create or replace function public.vendor_admin_can_read_object(bucket text, object_name text)
returns boolean language sql stable security definer set search_path = ''
as $$
  select coalesce(public.vendor_admin_authorized(),false) and bucket = public.vendor_review_bucket()
    and exists (
      select from public.vendor_documents d where d.storage_path=object_name
        and not exists(select from public.vendor_category_requests q where q.id=d.category_request_id and q.state='draft')
      and public.vendor_document_object(d.vendor_id, object_name)
    )
$$;

create or replace function public.admin_vendor_document_location(evidence uuid)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare path text;
begin
  perform public.require_vendor_admin();
  select d.storage_path into path from public.vendor_documents d
  where d.id=evidence and not exists(select from public.vendor_category_requests q where q.id=d.category_request_id and q.state='draft')
    and public.vendor_document_available(d.vendor_id,d.storage_path);
  if path is null then raise exception 'The document is unavailable in authorised private storage'; end if;
  return jsonb_build_object('bucket',public.vendor_review_bucket(),'path',path,
    'type',(select metadata->>'mimetype' from storage.objects where bucket_id=public.vendor_review_bucket() and name=path));
end
$$;

create or replace function public.admin_vendor_profile(target uuid)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare result jsonb;
begin
  perform public.require_vendor_admin();
  select jsonb_build_object(
    'account',to_jsonb(v) - 'created_by_user_id' || jsonb_build_object('owner_name',p.full_name),
    'requirements',public.vendor_review_requirements(v.id),
    'addresses',coalesce((select jsonb_agg(to_jsonb(a) - 'vendor_id' order by a.address_type,a.created_at) from public.vendor_addresses a where a.vendor_id=v.id),'[]'),
    'documents',coalesce((select jsonb_agg(to_jsonb(d)||jsonb_build_object(
        'request_reference',q.reference,'history',coalesce((select jsonb_agg(jsonb_build_object('action',l.action,
          'date',l.created_at,'note',l.new_data->>'note','status',l.new_data->>'status') order by l.id desc)
          from public.audit_logs l where l.table_name='vendor_documents' and l.record_id=d.id::text),'[]'))
      order by d.created_at desc,d.id) from public.vendor_document_rows(v.id) d
      left join public.vendor_category_requests q on q.id=d.category_request_id
      where q.state is distinct from 'draft'),'[]'),
    'categories',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'is_active',c.is_active,'approved_at',vc.approved_at)
      order by c.name) from public.vendor_categories vc join public.categories c on c.id=vc.category_id where vc.vendor_id=v.id),'[]'),
    'bank_accounts',coalesce((select jsonb_agg(jsonb_build_object('id',b.id,'account_holder_name',b.account_holder_name,
      'bank_name',b.bank_name,'branch',b.branch,'account_on_file',nullif(btrim(b.encrypted_account_number),'') is not null) order by b.created_at)
      from public.vendor_bank_accounts b where b.vendor_id=v.id),'[]'),
    'agreements',coalesce((select jsonb_agg(jsonb_build_object('id',a.id,'agreement_version',a.agreement_version,'accepted_at',a.accepted_at)
      order by a.accepted_at desc) from public.vendor_agreements a where a.vendor_id=v.id),'[]'),
    'activity',coalesce((select jsonb_agg(to_jsonb(a) order by a.created_at desc) from (
      select l.id,l.created_at,l.action,l.actor_id,l.new_data->>'note' as note
      from public.audit_logs l where l.action like 'vendor.%' and (
        (l.table_name='vendors' and l.record_id=v.id::text) or l.new_data->>'vendor_id'=v.id::text
      )
      order by l.created_at desc limit 100
    ) a),'[]')
  ) into strict result
  from public.vendors v left join public.profiles p on p.id=v.created_by_user_id where v.id=target;
  return result;
end
$$;

create or replace function public.admin_vendor_evidence_queue(evidence_type text, page_number integer default 1, page_size integer default 25)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare result jsonb;
begin
  perform public.require_vendor_admin();
  if page_number not between 1 and 100000 or page_size not between 1 and 100
    or evidence_type not in ('documents','categories') then
    raise exception 'Invalid evidence filter or pagination' using errcode='22023';
  end if;

  with matches as (
    select v.id vendor_id,v.store_name,d.id evidence_id,d.document_type label,d.status,d.created_at,
      d.reviewed_by,d.reviewed_at,regexp_replace(d.storage_path,'^.*/','') filename
    from public.vendor_documents d join public.vendors v on v.id=d.vendor_id where evidence_type='documents'
      and not exists(select from public.vendor_category_requests q where q.id=d.category_request_id and q.state='draft')
    union all
    select v.id,v.store_name,c.id,c.name,case when vc.approved_at is null then 'pending' else 'approved' end,
      null,vc.approved_by,vc.approved_at,null
    from public.vendor_categories vc join public.vendors v on v.id=vc.vendor_id
    join public.categories c on c.id=vc.category_id where evidence_type='categories'
  ), page_rows as (
    select * from matches
    order by created_at desc nulls last,store_name,label,vendor_id,evidence_id
    offset (page_number-1)*page_size limit page_size
  )
  select jsonb_build_object('count',(select count(*) from matches),
    'rows',coalesce((select jsonb_agg(to_jsonb(page_rows)) from page_rows),'[]')) into result;
  return result;
end
$$;

create or replace function public.admin_vendor_category_verification(target uuid)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare
  own_account boolean;
  account_status text;
begin
  perform public.require_vendor_admin();
  select v.status,coalesce(v.created_by_user_id=auth.uid(),false) or public.is_vendor_member(target)
    into strict account_status,own_account from public.vendors v where v.id=target;
  return jsonb_build_object(
    'categories',coalesce((select jsonb_agg(jsonb_build_object(
      'id',c.id,'name',c.name,'approved_at',vc.approved_at,'review_note',vc.review_note,
      'corrections_requested_at',vc.corrections_requested_at,
      'can_review',not own_account and account_status in ('under_review','approved') and vc.approved_at is null
        and not exists(select from public.vendor_category_requests q where q.vendor_id=target and q.category_id=c.id),
      'blockers',public.vendor_category_review_blockers(target,c.id),
      'documents',coalesce((select jsonb_agg(to_jsonb(d) order by d.document_type)
        from public.vendor_category_document_checks(target,c.id) d),'[]')
    ) order by c.name,c.id) from public.vendor_categories vc
    join public.categories c on c.id=vc.category_id where vc.vendor_id=target),'[]'),
    'documents',coalesce((select jsonb_object_agg(d.id,jsonb_build_object(
      'expires_on',d.expires_on,
      'expired',coalesce(d.expires_on<timezone('Asia/Kolkata',now())::date,false),
      'expiry_required',d.expiry_required,
      'can_review',not own_account and account_status in ('under_review','approved')
    )) from public.vendor_document_rows(target) d
    where not exists(select from public.vendor_category_requests q where q.id=d.category_request_id and q.state='draft')),'{}')
  );
end
$$;

revoke all on function public.vendor_verification_replay(uuid,jsonb),public.vendor_verification_member(uuid),
  public.vendor_category_available(uuid),public.guard_vendor_document_identity(),public.guard_vendor_category_application(),public.vendor_category_request_checklist(uuid,uuid),
  public.vendor_document_rows(uuid),public.vendor_onboarding_submission_blockers(uuid),public.vendor_category_request_actions(text,boolean,text)
  from public,anon,authenticated;
revoke all on function public.vendor_category_permissions(uuid),public.vendor_documents_status(uuid),public.vendor_document_location(uuid,uuid),
  public.vendor_register_document(uuid,text,text,uuid,uuid,uuid),public.vendor_verification_storage(uuid),public.vendor_onboarding_status(uuid),
  public.vendor_submit_onboarding(uuid,timestamptz,uuid),public.vendor_category_request_command(uuid,uuid,uuid,text,text,integer,uuid,jsonb),
  public.vendor_category_request_list(text,uuid,text,uuid,text,date,date,integer),public.vendor_category_request_detail(uuid,text),
  public.admin_vendor_documents(uuid,integer) from public,anon,authenticated;
grant execute on function public.vendor_category_permissions(uuid),public.vendor_documents_status(uuid),public.vendor_document_location(uuid,uuid),
  public.vendor_register_document(uuid,text,text,uuid,uuid,uuid),public.vendor_verification_storage(uuid),public.vendor_onboarding_status(uuid),
  public.vendor_submit_onboarding(uuid,timestamptz,uuid),public.vendor_category_request_command(uuid,uuid,uuid,text,text,integer,uuid,jsonb),
  public.vendor_category_request_list(text,uuid,text,uuid,text,date,date,integer),public.vendor_category_request_detail(uuid,text),
  public.admin_vendor_documents(uuid,integer) to authenticated;
commit;
