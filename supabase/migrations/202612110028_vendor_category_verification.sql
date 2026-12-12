-- Additive hardening for the deployed Seller Central schema (023–027).
begin;

alter table public.categories
  add column vendor_expiring_documents text[] not null default '{}';
alter table public.vendor_documents add column expires_on date;
alter table public.vendor_categories
  add column review_note text,
  add column corrections_requested_at timestamptz,
  add column corrections_requested_by uuid references auth.users(id);

create function public.guard_vendor_expiring_documents()
returns trigger language plpgsql set search_path = ''
as $$
begin
  if tg_op='UPDATE' and new.vendor_expiring_documents is not distinct from old.vendor_expiring_documents then
    return new;
  end if;
  if tg_op='INSERT' and cardinality(new.vendor_expiring_documents)=0 then return new; end if;
  if current_user in ('authenticated','anon') and not coalesce(public.vendor_admin_authorized(),false) then
    raise exception 'Administrator MFA is required to change document expiry requirements' using errcode='42501';
  end if;
  if cardinality(new.vendor_expiring_documents)>30 or exists (
    select from unnest(new.vendor_expiring_documents) as k(kind)
    where nullif(btrim(k.kind),'') is null or k.kind<>btrim(k.kind) or length(k.kind)>80
  ) then raise exception 'Enter up to 30 nonblank expiry-required document types'; end if;
  return new;
end
$$;

create trigger guard_vendor_expiring_documents
before insert or update of vendor_expiring_documents on public.categories
for each row execute function public.guard_vendor_expiring_documents();

create function public.vendor_category_ancestry(category uuid)
returns setof public.categories language sql stable set search_path = ''
as $$
  with recursive parents(id) as (
    select c.id from public.categories c where c.id=category
    union
    select c.parent_id from parents p join public.categories c on c.id=p.id where c.parent_id is not null
  )
  select c.* from parents p join public.categories c on c.id=p.id
$$;

create function public.vendor_category_document_rules(category uuid)
returns table (document_type text, expiry_required boolean)
language sql stable set search_path = ''
as $$
  select requirement.kind,bool_or(requirement.expiring)
  from public.vendor_category_ancestry(category) c
  cross join lateral (
    select kind,false as expiring from unnest(c.vendor_required_documents) as x(kind)
    union all
    select kind,true from unnest(c.vendor_expiring_documents) as x(kind)
  ) requirement
  group by requirement.kind
$$;

create function public.vendor_business_review_blockers(target uuid)
returns text[] language sql stable set search_path = ''
as $$
  select array_remove(array[
    case when not v.onboarding_completed then 'Complete and submit onboarding' end,
    case when v.created_by_user_id is null or not exists (
      select from public.vendor_users u where u.vendor_id=v.id and u.user_id=v.created_by_user_id and u.role='owner'
    ) then 'Verify the account owner' end,
    case when nullif(btrim(v.business_name),'') is null or nullif(btrim(v.store_name),'') is null
      or nullif(btrim(v.business_type),'') is null or v.business_email is null
      or v.business_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
      or length(regexp_replace(coalesce(v.business_phone,''),'[^0-9]','','g')) < 7
      then 'Complete business name, store, type, email and phone' end,
    case when exists (
      select from unnest(array['registered','pickup','return']) as required(kind)
      where not exists (
        select from public.vendor_addresses a where a.vendor_id=v.id and a.address_type=required.kind
          and nullif(btrim(a.address_line1),'') is not null and nullif(btrim(a.city),'') is not null
          and nullif(btrim(a.country),'') is not null and nullif(btrim(a.postal_code),'') is not null
      )
    ) then 'Provide complete registered, pickup and return addresses' end,
    case when not exists (
      select from public.vendor_bank_accounts b where b.vendor_id=v.id
        and nullif(btrim(b.account_holder_name),'') is not null and nullif(btrim(b.bank_name),'') is not null
        and nullif(btrim(b.encrypted_account_number),'') is not null
    ) then 'Provide complete bank information' end,
    case when not exists (
      select from public.vendor_agreements a where a.vendor_id=v.id and a.accepted_by=v.created_by_user_id
        and nullif(btrim(a.agreement_version),'') is not null and a.accepted_at<=now()
    ) then 'Record the owner’s agreement acceptance' end
  ],null)
  from public.vendors v where v.id=target
$$;

create function public.vendor_category_document_checks(target uuid, category uuid)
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
    order by d.created_at desc,d.id desc limit 1
  ) d on true
$$;

create function public.vendor_category_review_blockers(target uuid, category uuid)
returns text[] language sql stable set search_path = ''
as $$
  select coalesce(public.vendor_business_review_blockers(target),array['Vendor account is unavailable'])
    || case when not exists (select from public.vendors v where v.id=target and v.status in ('under_review','approved','suspended'))
      then array['Start account review before approving categories'] else '{}'::text[] end
    || case when not exists (
      select from (
        select distinct on(d.document_type) d.document_type,d.status,d.reviewed_at,d.reviewed_by,d.expires_on,d.storage_path
        from public.vendor_documents d where d.vendor_id=target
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
    from public.vendor_documents d where d.vendor_id=target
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

create function public.enforce_vendor_category_approval()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare blockers text[];
begin
  if tg_op='INSERT' then
    if new.approved_at is null and new.approved_by is null and new.review_note is null
      and new.corrections_requested_at is null and new.corrections_requested_by is null then return new; end if;
  elsif (new.vendor_id,new.category_id,new.approved_at,new.approved_by,new.review_note,
         new.corrections_requested_at,new.corrections_requested_by) is not distinct from
        (old.vendor_id,old.category_id,old.approved_at,old.approved_by,old.review_note,
         old.corrections_requested_at,old.corrections_requested_by) then
    return new;
  elsif old.approved_at is null and new.approved_at is null and new.approved_by is null
    and (new.review_note,new.corrections_requested_at,new.corrections_requested_by) is not distinct from
        (old.review_note,old.corrections_requested_at,old.corrections_requested_by) then
    if old.corrections_requested_at is null or (new.vendor_id,new.category_id)=(old.vendor_id,old.category_id) then
      return new;
    end if;
    raise exception 'Create a new request when changing a category under correction' using errcode='42501';
  end if;

  perform public.require_vendor_admin(new.vendor_id);
  if tg_op='UPDATE' and old.approved_at is not null then
    if (new.vendor_id,new.category_id,new.approved_at,new.approved_by) is distinct from
       (old.vendor_id,old.category_id,old.approved_at,old.approved_by) then
      raise exception 'Existing approved categories must be preserved';
    end if;
    return new;
  end if;

  if new.approved_at is not null or new.approved_by is not null then
    perform 1 from public.vendors v where v.id=new.vendor_id and v.status in ('under_review','approved') for update;
    if not found then raise exception 'Start account review before approving categories'; end if;
    perform 1 from public.categories c where c.id in (select p.id from public.vendor_category_ancestry(new.category_id) p)
      order by c.id for share;
    blockers := public.vendor_category_review_blockers(new.vendor_id,new.category_id);
    if cardinality(blockers)>0 then raise exception '%',array_to_string(blockers,' • ') using errcode='23514'; end if;
    new.approved_at := now();
    new.approved_by := auth.uid();
  end if;
  return new;
end
$$;

create trigger enforce_vendor_category_approval
before insert or update on public.vendor_categories
for each row execute function public.enforce_vendor_category_approval();

create function public.enforce_vendor_document_verification()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if tg_op='INSERT' then
    if new.expires_on is null and new.status='pending' and new.reviewed_by is null and new.reviewed_at is null then
      return new;
    end if;
  elsif (new.status,new.reviewed_by,new.reviewed_at,new.expires_on) is not distinct from
    (old.status,old.reviewed_by,old.reviewed_at,old.expires_on) then
    return new;
  end if;
  perform public.require_vendor_admin(new.vendor_id);
  if new.status='verified' and (
    new.reviewed_by is distinct from auth.uid() or new.reviewed_at is null or
    (new.expires_on is not null and (not isfinite(new.expires_on) or new.expires_on < timezone('Asia/Kolkata',now())::date)) or
    not public.vendor_document_available(new.vendor_id,new.storage_path)
  ) then raise exception 'Verification requires a current document in authorised private storage'; end if;
  return new;
end
$$;

create trigger enforce_vendor_document_verification
before insert or update on public.vendor_documents
for each row execute function public.enforce_vendor_document_verification();

create function public.admin_review_vendor_evidence_dated(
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
  insert into public.vendor_notifications(vendor_id,title,body) values(target,message_title,coalesce(note,message_title));
  insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
    values(auth.uid(),'vendor.'||operation,review_table,evidence::text,jsonb_build_object('status',previous_status),
      jsonb_build_object('vendor_id',target,'status',next_status,'note',note,
        'expires_on',case when operation='verify_document' then valid_until end));
end
$$;

-- Existing clients and integrations retain the original signature.
create or replace function public.admin_review_vendor_evidence(target uuid,evidence uuid,operation text,note text default null)
returns void language sql security definer set search_path = ''
as $$
  select public.admin_review_vendor_evidence_dated(target,evidence,operation,note,null)
$$;

create function public.admin_vendor_category_verification(target uuid)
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
      'can_review',not own_account and account_status in ('under_review','approved') and vc.approved_at is null,
      'blockers',public.vendor_category_review_blockers(target,c.id),
      'documents',coalesce((select jsonb_agg(to_jsonb(d) order by d.document_type)
        from public.vendor_category_document_checks(target,c.id) d),'[]')
    ) order by c.name,c.id) from public.vendor_categories vc
    join public.categories c on c.id=vc.category_id where vc.vendor_id=target),'[]'),
    'documents',coalesce((select jsonb_object_agg(d.id,jsonb_build_object(
      'expires_on',d.expires_on,
      'expired',coalesce(d.expires_on<timezone('Asia/Kolkata',now())::date,false),
      'expiry_required',coalesce(rule.expiry_required,false),
      'can_review',not own_account and account_status in ('under_review','approved')
    )) from public.vendor_documents d
    left join lateral (
      select bool_or(r.expiry_required) as expiry_required
      from public.vendor_categories vc cross join lateral public.vendor_category_document_rules(vc.category_id) r
      where vc.vendor_id=target and r.document_type=d.document_type
    ) rule on true where d.vendor_id=target),'{}')
  );
end
$$;

create function public.enforce_vendor_product_category_readiness()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare blockers text[];
begin
  if new.approval_status not in ('submitted','approved') then return new; end if;
  if tg_op='UPDATE' and (new.approval_status,new.category_id,new.vendor_id) is not distinct from
    (old.approval_status,old.category_id,old.vendor_id) then return new; end if;
  perform 1 from public.vendors v where v.id=new.vendor_id and v.status='approved' for update;
  if not found or not exists (
    select from public.vendor_categories vc where vc.vendor_id=new.vendor_id
      and vc.category_id=new.category_id and vc.approved_at is not null
  ) then raise exception 'Product submission requires an approved vendor and category' using errcode='42501'; end if;
  perform 1 from public.categories c where c.id in (select p.id from public.vendor_category_ancestry(new.category_id) p)
    order by c.id for share;
  blockers := public.vendor_category_review_blockers(new.vendor_id,new.category_id);
  if cardinality(blockers)>0 then raise exception '%',array_to_string(blockers,' • ') using errcode='23514'; end if;
  return new;
end
$$;

create trigger enforce_vendor_product_category_readiness
before insert or update of approval_status,category_id,vendor_id on public.vendor_products
for each row execute function public.enforce_vendor_product_category_readiness();

revoke all on function public.vendor_category_ancestry(uuid),
  public.vendor_category_document_rules(uuid), public.vendor_business_review_blockers(uuid),
  public.vendor_category_document_checks(uuid,uuid), public.vendor_category_review_blockers(uuid,uuid),
  public.enforce_vendor_category_approval(), public.enforce_vendor_document_verification(),
  public.enforce_vendor_product_category_readiness(), public.guard_vendor_expiring_documents()
from public,anon,authenticated;

revoke all on function public.admin_review_vendor_evidence_dated(uuid,uuid,text,text,date),
  public.admin_vendor_category_verification(uuid) from public,anon,authenticated;
grant execute on function public.admin_review_vendor_evidence_dated(uuid,uuid,text,text,date),
  public.admin_vendor_category_verification(uuid) to authenticated;

-- Bucket IDs come from existing private settings and the Seller Central deployment.
create or replace function public.vendor_review_bucket()
returns text language sql stable security definer set search_path = ''
as $$
  select b.id from public.website_settings s join storage.buckets b on b.id=s.value #>> '{}'
  where s.key='vendor_document_bucket' and not s.is_public and not b.public
    and b.versioning_status='DISABLED' and b.id not in ('customer-avatars','invoices','return-attachments')
$$;

create or replace function public.vendor_media_bucket()
returns text language sql stable security definer set search_path = ''
as $$
  select b.id from public.website_settings s join storage.buckets b on b.id=s.value #>> '{}'
  where s.key='vendor_product_media_bucket' and not s.is_public and not b.public
    and b.versioning_status='DISABLED' and b.id not in ('customer-avatars','invoices','return-attachments')
    and b.id is distinct from public.vendor_review_bucket()
$$;

create function public.guard_vendor_bucket_versioning()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if new.key in ('vendor_document_bucket','vendor_product_media_bucket') and new.value<>'null'::jsonb
    and not exists (select from storage.buckets b where b.id=new.value #>> '{}'
      and not b.public and b.versioning_status='DISABLED') then
    raise exception 'Select an existing private Seller Central bucket with versioning disabled';
  end if;
  return new;
end
$$;

revoke all on function public.guard_vendor_bucket_versioning() from public,anon,authenticated;
create trigger guard_vendor_bucket_versioning before insert or update of value,key on public.website_settings
for each row execute function public.guard_vendor_bucket_versioning();

create function public.is_configured_vendor_bucket(bucket text)
returns boolean language sql stable security definer set search_path = ''
as $$
  select exists (
    select from public.website_settings s where s.key in ('vendor_document_bucket','vendor_product_media_bucket')
      and s.value #>> '{}' = bucket
  )
$$;

create function public.vendor_private_storage_access(bucket text, object_name text, uploading boolean)
returns boolean language sql stable security definer set search_path = ''
as $$
  select auth.uid() is not null and exists (
    select from public.vendor_users u join public.vendors v on v.id=u.vendor_id
    where u.user_id=auth.uid()
      and object_name !~ '(^/|//|(^|/)\.\.?(/|$)|[[:cntrl:]])'
      and position('/' in object_name)>0
      and split_part(object_name,'/',1) in (v.id::text,auth.uid()::text)
      and (
        (bucket=public.vendor_review_bucket() and (not uploading or v.status in ('draft','pending_verification','rejected','approved')))
        or (bucket=public.vendor_media_bucket() and (not uploading or v.status='approved'))
      )
  )
$$;

create function public.vendor_private_storage_read_scope(bucket text, object_name text)
returns boolean language sql stable security definer set search_path = ''
as $$
  select not public.is_configured_vendor_bucket(bucket)
    or coalesce(
      public.vendor_private_storage_access(bucket,object_name,false)
      or public.vendor_admin_can_read_object(bucket,object_name)
      or public.vendor_admin_can_read_media(bucket,object_name),false)
$$;

revoke all on function public.is_configured_vendor_bucket(text),
  public.vendor_private_storage_access(text,text,boolean), public.vendor_private_storage_read_scope(text,text)
from public,anon,authenticated;
grant execute on function public.is_configured_vendor_bucket(text),
  public.vendor_private_storage_access(text,text,boolean), public.vendor_private_storage_read_scope(text,text)
to anon,authenticated;

create policy vendor_private_owner_select on storage.objects for select to authenticated
  using (public.vendor_private_storage_access(bucket_id,name,false));
create policy vendor_private_owner_insert on storage.objects for insert to authenticated
  with check (public.vendor_private_storage_access(bucket_id,name,true));
create policy vendor_private_read_scope on storage.objects as restrictive for select to anon,authenticated
  using (public.vendor_private_storage_read_scope(bucket_id,name));
create policy vendor_private_insert_scope on storage.objects as restrictive for insert to anon,authenticated
  with check (not public.is_configured_vendor_bucket(bucket_id) or public.vendor_private_storage_access(bucket_id,name,true));
create policy vendor_private_no_overwrite on storage.objects as restrictive for update to anon,authenticated
  using (not public.is_configured_vendor_bucket(bucket_id)) with check (not public.is_configured_vendor_bucket(bucket_id));
create policy vendor_private_no_delete on storage.objects as restrictive for delete to anon,authenticated
  using (not public.is_configured_vendor_bucket(bucket_id));

commit;
