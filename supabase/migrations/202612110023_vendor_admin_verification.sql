-- Requires the existing Seller Central schema mapped in VENDOR_DATABASE_MAPPING.md.
-- Apply only after review to a database that already has those relations.
begin;

alter table public.vendors
  add column submitted_at timestamptz,
  add column reviewed_at timestamptz,
  add column reviewed_by uuid references auth.users(id),
  add column verification_remarks text,
  add column approved_at timestamptz,
  add column approved_by uuid references auth.users(id);

alter table public.vendor_documents
  add column reviewed_at timestamptz,
  add column reviewed_by uuid references auth.users(id),
  add column review_note text;

alter table public.vendor_categories
  add column approved_at timestamptz,
  add column approved_by uuid references auth.users(id);

alter table public.categories
  add column vendor_required_documents text[] not null default '{}';

create index vendors_admin_status_created_idx on public.vendors(status, created_at desc, id);
create index vendor_documents_admin_vendor_idx on public.vendor_documents(vendor_id, created_at desc);
create index vendor_orders_admin_vendor_idx on public.vendor_orders(vendor_id, created_at desc);

create function public.vendor_admin_authorized()
returns boolean language sql stable security definer set search_path = ''
as $$
  select auth.uid() is not null and (select auth.jwt()->>'aal') = 'aal2'
    and (select public.is_administrator())
$$;

create function public.require_vendor_admin(target uuid default null)
returns void language plpgsql stable security definer set search_path = ''
as $$
begin
  if not coalesce(public.vendor_admin_authorized(), false) then
    raise exception 'Administrator MFA is required' using errcode = '42501';
  end if;
  if target is not null and (
    public.is_vendor_member(target) or exists (
      select from public.vendors where id = target and created_by_user_id = auth.uid()
    )
  ) then
    raise exception 'An administrator cannot review their own vendor account' using errcode = '42501';
  end if;
end
$$;

revoke all on function public.require_vendor_admin(uuid) from public, anon, authenticated;
revoke all on function public.vendor_admin_authorized() from public, anon, authenticated;
grant execute on function public.vendor_admin_authorized() to authenticated;

-- Existing submissions have no reliable submission timestamp. Leave it unknown.
create function public.guard_vendor_review_fields()
returns trigger language plpgsql set search_path = ''
as $$
begin
  if current_user in ('authenticated', 'anon') then
    if tg_op = 'INSERT' then
      if new.submitted_at is not null or new.reviewed_at is not null or new.reviewed_by is not null
        or new.verification_remarks is not null or new.approved_at is not null or new.approved_by is not null then
        raise exception 'Review fields are managed by administrators' using errcode = '42501';
      end if;
      new.created_at := now();
      new.updated_at := now();
    else
      if row(new.id, new.created_at, new.created_by_user_id, new.submitted_at, new.reviewed_at,
             new.reviewed_by, new.verification_remarks, new.approved_at, new.approved_by)
         is distinct from
         row(old.id, old.created_at, old.created_by_user_id, old.submitted_at, old.reviewed_at,
             old.reviewed_by, old.verification_remarks, old.approved_at, old.approved_by) then
        raise exception 'Review fields and account ownership are protected' using errcode = '42501';
      end if;
    end if;
  end if;
  if tg_op = 'UPDATE' then
    if new.status = 'pending_verification' and old.status <> new.status then
      new.submitted_at := now();
    end if;
    new.updated_at := now();
  end if;
  return new;
end
$$;

create trigger guard_vendor_review_fields before insert or update on public.vendors
for each row execute function public.guard_vendor_review_fields();

create function public.lock_vendor_for_member(target uuid)
returns text language plpgsql volatile security definer set search_path = ''
as $$
declare account_status text;
begin
  if not public.is_vendor_member(target) and not exists (
    select from public.vendors where id = target and created_by_user_id = auth.uid()
  ) then
    raise exception 'Vendor ownership required' using errcode = '42501';
  end if;
  select status into strict account_status from public.vendors where id = target for update;
  return account_status;
end
$$;

revoke all on function public.lock_vendor_for_member(uuid) from public, anon, authenticated;
grant execute on function public.lock_vendor_for_member(uuid) to authenticated;

create function public.guard_vendor_review_evidence()
returns trigger language plpgsql set search_path = ''
as $$
declare
  target uuid;
  account_status text;
begin
  if current_user not in ('authenticated', 'anon') then
    if tg_op = 'DELETE' then return old; end if;
    return new;
  end if;
  if tg_op = 'INSERT' then target := new.vendor_id;
  else target := old.vendor_id;
  end if;
  account_status := public.lock_vendor_for_member(target);
  if account_status in ('under_review', 'suspended') then
    raise exception 'Verification evidence is locked while the account is under review or suspended' using errcode = '42501';
  end if;
  if tg_op = 'UPDATE' and new.vendor_id is distinct from old.vendor_id then
    raise exception 'Vendor ownership cannot change' using errcode = '42501';
  end if;
  if tg_table_name = 'vendor_categories' then
    if tg_op <> 'DELETE' and (new.approved_by is not null or new.approved_at is not null) then
      raise exception 'Category approval is managed by administrators' using errcode = '42501';
    end if;
    if tg_op in ('UPDATE','DELETE') and old.approved_at is not null then
      raise exception 'An administrator manages approved category permissions' using errcode = '42501';
    end if;
  end if;
  if tg_table_name = 'vendor_documents' then
    if tg_op = 'INSERT' then
      if new.status <> 'pending' or new.reviewed_at is not null or new.reviewed_by is not null or new.review_note is not null then
        raise exception 'Document verification is managed by administrators' using errcode = '42501';
      end if;
      new.created_at := clock_timestamp();
    elsif old.reviewed_at is not null or old.status <> 'pending' then
      raise exception 'Upload a new document to replace a reviewed document' using errcode = '42501';
    elsif tg_op = 'UPDATE' and (
      new.status <> 'pending' or new.reviewed_at is not null or new.reviewed_by is not null or new.review_note is not null
        or new.id is distinct from old.id or new.created_at is distinct from old.created_at
    ) then
      raise exception 'Document verification is managed by administrators' using errcode = '42501';
    end if;
  end if;
  if tg_table_name='vendor_agreements' then
    if tg_op in ('UPDATE','DELETE') then
      raise exception 'Record a new agreement acceptance instead of changing the history' using errcode='42501';
    end if;
    if new.accepted_by is distinct from auth.uid() then
      raise exception 'Only the signed-in user may accept an agreement' using errcode='42501';
    end if;
    new.accepted_at := now();
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end
$$;

do $$
declare relation text;
begin
  foreach relation in array array['vendor_addresses','vendor_documents','vendor_bank_accounts','vendor_agreements','vendor_categories']
  loop
    execute format('create trigger guard_vendor_review_evidence before insert or update or delete on public.%I
      for each row execute function public.guard_vendor_review_evidence()', relation);
  end loop;
end
$$;

-- Seller account status is enforced even when a client bypasses the portal UI.
create function public.guard_vendor_catalogue_write()
returns trigger language plpgsql set search_path = ''
as $$
declare owner_id uuid;
declare parent_id uuid;
begin
  if current_user in ('authenticated','anon') then
    if tg_table_name = 'vendor_products' then
      if tg_op = 'INSERT' then owner_id := new.vendor_id;
      else owner_id := old.vendor_id;
      end if;
      if tg_op <> 'INSERT' and old.approval_status not in ('draft','submitted','rejected') then
        raise exception 'The product is locked for marketplace review' using errcode = '42501';
      end if;
      if tg_op = 'INSERT' and (new.approved_by is not null or new.approved_at is not null or new.approval_notes is not null) then
        raise exception 'Product review fields are protected' using errcode = '42501';
      end if;
      if tg_op = 'UPDATE' and new.approval_notes is distinct from old.approval_notes then
        raise exception 'Product review fields are protected' using errcode = '42501';
      end if;
    else
      if tg_op = 'UPDATE' and new.product_id is distinct from old.product_id then
        raise exception 'Product ownership cannot change' using errcode = '42501';
      end if;
      if tg_op='INSERT' then parent_id := new.product_id; else parent_id := old.product_id; end if;
      select p.vendor_id into owner_id from public.vendor_products p where p.id=parent_id;
    end if;
    if owner_id is null or public.lock_vendor_for_member(owner_id) <> 'approved' then
      raise exception 'An approved vendor account and editable submission are required' using errcode = '42501';
    end if;
    if tg_table_name='vendor_products' then
      if tg_op<>'DELETE' and new.approval_status='submitted' and not exists (
        select from public.vendor_categories vc join public.categories c on c.id=vc.category_id
        where vc.vendor_id=owner_id and vc.category_id=new.category_id and vc.approved_at is not null and c.is_active
      ) then raise exception 'Product submission requires an approved category' using errcode='42501'; end if;
      if tg_op='INSERT' then new.created_at := now(); end if;
      if tg_op<>'DELETE' then
        if new.approval_status='submitted' and (tg_op='INSERT' or old.approval_status<>'submitted') then
          new.submitted_at := now();
        end if;
        new.updated_at := now();
      end if;
    elsif not exists (
      select from public.vendor_products p where p.id=parent_id and p.approval_status in ('draft','submitted','rejected')
    ) then raise exception 'The product is locked for marketplace review' using errcode='42501';
    end if;
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end
$$;

do $$
declare relation text;
begin
  foreach relation in array array['vendor_products','vendor_product_variants','vendor_product_attributes','vendor_product_media']
  loop
    execute format('create trigger guard_vendor_catalogue_write before insert or update or delete on public.%I
      for each row execute function public.guard_vendor_catalogue_write()', relation);
  end loop;
end
$$;

create or replace function public.adjust_vendor_product_stock(target_product uuid, quantity_change integer, adjustment_reason text)
returns void language plpgsql security definer set search_path = ''
as $$
declare target uuid;
begin
  select vendor_id into target from public.vendor_products where id = target_product;
  if target is null or not public.is_vendor_member(target) or public.lock_vendor_for_member(target) <> 'approved' then
    raise exception 'An approved vendor account is required' using errcode = '42501';
  end if;
  if nullif(btrim(adjustment_reason),'') is null or quantity_change is null or quantity_change = 0 then
    raise exception 'Stock adjustment and reason are required' using errcode = '22023';
  end if;
  update public.vendor_products
    set available_quantity = available_quantity + quantity_change, updated_at = now()
    where id = target_product and vendor_id = target and available_quantity + quantity_change >= 0;
  if not found then raise exception 'Stock cannot be negative'; end if;
  insert into public.vendor_inventory_movements(product_id, quantity_delta, reason, created_by)
    values(target_product, quantity_change, btrim(adjustment_reason), auth.uid());
end
$$;

revoke all on function public.adjust_vendor_product_stock(uuid,integer,text) from public, anon, authenticated;
grant execute on function public.adjust_vendor_product_stock(uuid,integer,text) to authenticated;

-- A private, dedicated bucket must be configured only after matching Seller Central's path contract.
create function public.vendor_review_bucket()
returns text language sql stable security definer set search_path = ''
as $$
  select b.id
  from public.website_settings s join storage.buckets b on b.id = s.value #>> '{}'
  where s.key = 'vendor_document_bucket' and not s.is_public and not b.public
    and b.id not in ('customer-avatars','invoices','return-attachments')
$$;

create function public.vendor_document_object(target uuid, object_name text)
returns boolean language sql stable security definer set search_path = ''
as $$
  select object_name !~ '(^/|//|(^|/)\.\.?(/|$)|[[:cntrl:]])'
    and position('/' in object_name) > 0 and (
    split_part(object_name,'/',1) = target::text or exists (
      select from public.vendor_users u where u.vendor_id=target and u.user_id::text=split_part(object_name,'/',1)
    )
  )
$$;

create function public.vendor_admin_can_read_object(bucket text, object_name text)
returns boolean language sql stable security definer set search_path = ''
as $$
  select coalesce(public.vendor_admin_authorized(),false) and bucket = public.vendor_review_bucket()
    and exists (
      select from public.vendor_documents d where d.storage_path=object_name
      and public.vendor_document_object(d.vendor_id, object_name)
    )
$$;

create function public.vendor_document_locked(bucket text, object_name text)
returns boolean language sql stable security definer set search_path = ''
as $$
  select coalesce(bucket = public.vendor_review_bucket(),false) and exists (
    select from public.vendor_documents d join public.vendors v on v.id=d.vendor_id
    where d.storage_path=object_name and public.vendor_document_object(d.vendor_id,object_name)
      and (d.reviewed_at is not null or v.status='under_review')
  )
$$;

revoke all on function public.vendor_review_bucket() from public, anon, authenticated;
revoke all on function public.vendor_document_object(uuid,text) from public, anon, authenticated;
revoke all on function public.vendor_admin_can_read_object(text,text) from public, anon, authenticated;
revoke all on function public.vendor_document_locked(text,text) from public, anon, authenticated;
grant execute on function public.vendor_admin_can_read_object(text,text) to authenticated;
grant execute on function public.vendor_document_locked(text,text) to authenticated;

create policy vendor_admin_review_document_read on storage.objects for select to authenticated
  using (public.vendor_admin_can_read_object(bucket_id,name));
create policy vendor_document_locked_preserve_insert on storage.objects as restrictive for insert to authenticated
  with check (not public.vendor_document_locked(bucket_id,name));
create policy vendor_review_document_preserve_update on storage.objects as restrictive for update to authenticated
  using (not public.vendor_document_locked(bucket_id,name))
  with check (not public.vendor_document_locked(bucket_id,name));
create policy vendor_review_document_preserve_delete on storage.objects as restrictive for delete to authenticated
  using (not public.vendor_document_locked(bucket_id,name));

create function public.vendor_document_available(target uuid, object_name text)
returns boolean language sql stable security definer set search_path = ''
as $$
  select public.vendor_document_object(target,object_name) and exists (
    select from storage.objects where bucket_id=public.vendor_review_bucket() and name=object_name
  )
$$;

revoke all on function public.vendor_document_available(uuid,text) from public, anon, authenticated;

-- Return explicit, actionable approval blockers without returning tax or account identifiers.
create function public.vendor_review_requirements(target uuid)
returns text[] language sql stable security definer set search_path = ''
as $$
  with current_documents as (
    select distinct on(d.document_type) d.*
    from public.vendor_documents d where d.vendor_id=target
    order by d.document_type,d.created_at desc,d.id desc
  )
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
      select from current_documents
    ) then 'Upload business verification documents'
    when exists (select from current_documents where status <> 'verified' or reviewed_at is null
      or not public.vendor_document_available(target,storage_path))
      then 'Verify the latest private document for each submitted type' end,
    case when not exists (
      select from public.vendor_bank_accounts b where b.vendor_id=v.id
        and nullif(btrim(b.account_holder_name),'') is not null and nullif(btrim(b.bank_name),'') is not null
        and nullif(btrim(b.encrypted_account_number),'') is not null
    ) then 'Provide complete bank information' end,
    case when not exists (
      select from public.vendor_agreements a where a.vendor_id=v.id and a.accepted_by=v.created_by_user_id
        and nullif(btrim(a.agreement_version),'') is not null and a.accepted_at <= now()
    ) then 'Record the owner’s agreement acceptance' end,
    case when not exists (select from public.vendor_categories where vendor_id=v.id)
      then 'Select at least one product category'
    when exists (
      select from public.vendor_categories vc join public.categories c on c.id=vc.category_id
      where vc.vendor_id=v.id and (vc.approved_at is null or not c.is_active)
    ) then 'Approve each requested active category' end,
    case when exists (
      select from public.vendor_categories vc join public.categories c on c.id=vc.category_id
      left join public.categories p on p.id=c.parent_id
      cross join lateral unnest(c.vendor_required_documents || coalesce(p.vendor_required_documents,'{}')) required(kind)
      where vc.vendor_id=v.id and not exists (
        select from current_documents where document_type=required.kind and status='verified' and reviewed_at is not null
          and public.vendor_document_available(target,storage_path)
      )
    ) then 'Verify all category-specific documents' end
  ],null)
  from public.vendors v where v.id=target
$$;

revoke all on function public.vendor_review_requirements(uuid) from public, anon, authenticated;

create function public.admin_review_vendor(target uuid, operation text, note text, attest boolean default false)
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

  insert into public.vendor_notifications(vendor_id,title,body)
    values(target,message_title,coalesce(note,'Factory1800 has started reviewing your submission.'));
  insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
    values(auth.uid(),'vendor.' || operation,'vendors',target::text,jsonb_build_object('status',account.status),
      jsonb_build_object('status',next_status,'note',note,'evidence_confirmed',operation='approve' and attest));
end
$$;

create function public.admin_review_vendor_evidence(target uuid, evidence uuid, operation text, note text default null)
returns void language plpgsql security definer set search_path = ''
as $$
declare
  next_status text;
  message_title text;
  review_table text;
  previous_status text;
  object_name text;
begin
  perform public.require_vendor_admin(target);
  perform 1 from public.vendors where id=target
    and (status='under_review' or (status='approved' and operation='approve_category')) for update;
  if not found then raise exception 'Start account review before reviewing evidence'; end if;
  note := nullif(btrim(note),'');
  if length(note) > 2000 then raise exception 'Review notes must be at most 2,000 characters'; end if;
  if operation='approve_category' then
    review_table := 'vendor_categories';
    update public.vendor_categories vc set approved_at=now(),approved_by=auth.uid()
    from public.categories c where vc.vendor_id=target and vc.category_id=evidence and c.id=vc.category_id and c.is_active
      and vc.approved_at is null;
    if not found then raise exception 'No pending active category request was found'; end if;
    next_status := 'approved';
    message_title := 'Category request approved';
  elsif operation in ('verify_document','reject_document','replace_document') then
    review_table := 'vendor_documents';
    select d.status,d.storage_path into strict previous_status,object_name
      from public.vendor_documents d where d.id=evidence and d.vendor_id=target for update;
    if operation='verify_document' and (previous_status <> 'pending' or not public.vendor_document_available(target,object_name)) then
      raise exception 'A pending document must exist in authorised private storage';
    end if;
    if operation<>'verify_document' and note is null then raise exception 'A rejection or replacement reason is required'; end if;
    next_status := case when operation='verify_document' then 'verified' else 'rejected' end;
    if previous_status=next_status then raise exception 'This document already has that review status'; end if;
    message_title := case operation when 'verify_document' then 'Document verified'
      when 'replace_document' then 'Replacement document requested' else 'Document rejected' end;
    update public.vendor_documents d set status=next_status, reviewed_at=now(),reviewed_by=auth.uid(),review_note=note
      where d.id=evidence and d.vendor_id=target;
  else raise exception 'Unknown evidence action' using errcode = '22023';
  end if;
  insert into public.vendor_notifications(vendor_id,title,body) values(target,message_title,coalesce(note,message_title));
  insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
    values(auth.uid(),'vendor.' || operation,review_table,evidence::text,jsonb_build_object('status',previous_status),
      jsonb_build_object('vendor_id',target,'status',next_status,'note',note));
end
$$;

create function public.admin_vendor_queue_count()
returns bigint language plpgsql stable security definer set search_path = ''
as $$
begin
  perform public.require_vendor_admin();
  return (select count(*) from public.vendors where onboarding_completed and status in ('pending_verification','under_review'));
end
$$;

create function public.admin_vendor_list(
  q text default '', wanted_status text default null, category uuid default null, business_kind text default null,
  registered_from timestamptz default null, registered_to timestamptz default null, sort_by text default 'newest',
  page_number integer default 1, page_size integer default 25, review_queue boolean default false
)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare result jsonb;
begin
  perform public.require_vendor_admin();
  if page_number not between 1 and 100000 or page_size not between 1 and 100 or length(q)>120 then
    raise exception 'Invalid search or pagination' using errcode='22023';
  end if;
  with matches as materialized (
    select v.*,p.full_name as owner_name
    from public.vendors v left join public.profiles p on p.id=v.created_by_user_id
    where (not review_queue or (v.onboarding_completed and v.status in ('pending_verification','under_review')))
      and (wanted_status is null or v.status=wanted_status)
      and (category is null or exists(select from public.vendor_categories vc where vc.vendor_id=v.id and vc.category_id=category))
      and (business_kind is null or v.business_type=business_kind)
      and (registered_from is null or v.created_at>=registered_from)
      and (registered_to is null or v.created_at<registered_to)
      and (q='' or position(lower(btrim(q)) in lower(concat_ws(' ',v.id,v.store_name,v.business_name,v.business_email,v.business_phone,p.full_name)))>0)
  ), numbered as (
    select m.*,row_number() over (order by
      case when sort_by='store' then lower(store_name) end,
      case when sort_by='oldest' then created_at end asc, created_at desc,id
    ) as row_order
    from matches m
  ), summary as (
    select n.*,
      (select count(*) from public.vendor_products p where p.vendor_id=n.id) products,
      (select count(*) from public.vendor_orders o where o.vendor_id=n.id) orders,
      coalesce((select jsonb_agg(to_jsonb(currency_total) order by currency) from (
        select o.currency,sum(o.vendor_earnings) amount from public.vendor_orders o
        where o.vendor_id=n.id and o.payment_status in ('paid','authorised') and o.status not in ('cancelled','rejected','returned')
          and o.vendor_earnings is not null group by o.currency
      ) currency_total),'[]') earnings,
      coalesce((select jsonb_agg(c.name order by c.name) from public.vendor_categories vc
        join public.categories c on c.id=vc.category_id where vc.vendor_id=n.id),'[]') categories,
      (select count(*) from public.vendor_documents d where d.vendor_id=n.id) document_count,
      case when review_queue then public.vendor_review_requirements(n.id) else null end requirements
    from numbered n
    where row_order > (page_number-1)*page_size and row_order <= page_number*page_size
  )
  select jsonb_build_object(
    'count',(select count(*) from matches),
    'rows',coalesce((select jsonb_agg(to_jsonb(summary) - array['row_order','created_by_user_id','verification_remarks','approved_by','reviewed_by'] order by row_order) from summary),'[]'),
    'business_types',coalesce((select jsonb_agg(t.business_type order by t.business_type) from (
      select distinct business_type from public.vendors where nullif(btrim(business_type),'') is not null
    ) t),'[]')
  ) into result;
  return result;
end
$$;

create function public.admin_vendor_profile(target uuid)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare result jsonb;
begin
  perform public.require_vendor_admin();
  select jsonb_build_object(
    'account',to_jsonb(v) - 'created_by_user_id' || jsonb_build_object('owner_name',p.full_name),
    'requirements',public.vendor_review_requirements(v.id),
    'addresses',coalesce((select jsonb_agg(to_jsonb(a) - 'vendor_id' order by a.address_type,a.created_at) from public.vendor_addresses a where a.vendor_id=v.id),'[]'),
    'documents',coalesce((select jsonb_agg(
      jsonb_build_object('id',d.id,'document_type',d.document_type,'status',d.status,'created_at',d.created_at,
        'reviewed_at',d.reviewed_at,'reviewed_by',d.reviewed_by,'review_note',d.review_note,
        'filename',regexp_replace(d.storage_path,'^.*/',''),'preview_available',public.vendor_document_available(v.id,d.storage_path))
      order by d.created_at desc,d.id desc) from public.vendor_documents d where d.vendor_id=v.id),'[]'),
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

create function public.admin_vendor_document_location(evidence uuid)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare path text;
begin
  perform public.require_vendor_admin();
  select d.storage_path into path from public.vendor_documents d
  where d.id=evidence and public.vendor_document_available(d.vendor_id,d.storage_path);
  if path is null then raise exception 'The document is unavailable in authorised private storage'; end if;
  return jsonb_build_object('bucket',public.vendor_review_bucket(),'path',path,
    'type',(select metadata->>'mimetype' from storage.objects where bucket_id=public.vendor_review_bucket() and name=path));
end
$$;

create function public.admin_vendor_evidence_queue(evidence_type text, page_number integer default 1, page_size integer default 25)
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

create function public.admin_vendor_overview(from_date timestamptz, to_date timestamptz)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare result jsonb;
begin
  perform public.require_vendor_admin();
  if from_date>=to_date then raise exception 'Choose a valid date range' using errcode='22023'; end if;
  select jsonb_build_object(
    'statuses',coalesce((select jsonb_object_agg(status,total) from (
      select status,count(*) total from public.vendors group by status
    ) s),'{}'),
    'pending',public.admin_vendor_queue_count(),
    'products',(select count(*) from public.vendor_products),
    'pending_products',(select count(*) from public.vendor_products where approval_status in ('submitted','under_review')),
    'orders',(select count(*) from public.vendor_orders where created_at>=from_date and created_at<to_date),
    'pending_settlements',(select count(*) from public.vendor_settlements where status='pending'),
    'disputed_settlements',(select count(*) from public.vendor_settlements where status='disputed'),
    'open_returns',(select count(*) from public.vendor_return_cases where status not in ('closed','rejected')),
    'commission',coalesce((select jsonb_agg(to_jsonb(s) order by currency) from (
      select currency,sum(amount) amount from public.vendor_transactions where transaction_type='commission'
        and occurred_at>=from_date and occurred_at<to_date group by currency
    ) s),'[]'),
    'recent_submissions',coalesce((select jsonb_agg(to_jsonb(s) order by submitted_at desc) from (
      select id,name,approval_status as status,submitted_at from public.vendor_products where submitted_at>=from_date and submitted_at<to_date
      order by submitted_at desc,id limit 8
    ) s),'[]'),
    'recent_activity',coalesce((select jsonb_agg(to_jsonb(log) order by created_at desc) from (
      select a.id,a.created_at,a.action,coalesce(a.new_data->>'vendor_id',case when a.table_name='vendors' then a.record_id end) as vendor_id
      from public.audit_logs a where a.action like 'vendor.%' and a.created_at>=from_date and a.created_at<to_date
      order by a.created_at desc,a.id desc limit 8
    ) log),'[]'),
    'top_stores',coalesce((select jsonb_agg(to_jsonb(s) order by amount desc,store_name) from (
      select v.id,v.store_name,o.currency,sum(i.unit_price*i.quantity) amount
      from public.vendor_order_items i join public.vendor_orders o on o.id=i.vendor_order_id join public.vendors v on v.id=o.vendor_id
      where o.created_at>=from_date and o.created_at<to_date and o.payment_status in ('authorised','paid')
        and o.status not in ('cancelled','rejected','returned') and i.unit_price is not null and i.status not in ('cancelled','returned','rejected')
      group by v.id,v.store_name,o.currency order by amount desc,v.store_name limit 8
    ) s),'[]'),
    'sales',coalesce((select jsonb_agg(to_jsonb(s)) from (
      select o.currency,sum(i.unit_price * i.quantity) amount from public.vendor_order_items i join public.vendor_orders o on o.id=i.vendor_order_id
      where o.created_at>=from_date and o.created_at<to_date and o.payment_status in ('authorised','paid')
        and o.status not in ('cancelled','rejected','returned') and i.unit_price is not null and i.status not in ('cancelled','returned','rejected')
      group by o.currency order by o.currency
    ) s),'[]'),
    'registrations',coalesce((select jsonb_agg(to_jsonb(r) order by day) from (
      select (created_at at time zone 'Asia/Kolkata')::date as day,count(*) total
      from public.vendors where created_at>=from_date and created_at<to_date group by 1 order by 1 desc limit 366
    ) r),'[]'),
    'category_counts',coalesce((select jsonb_agg(to_jsonb(c) order by total desc,name) from (
      select c.name,count(*) total from public.vendor_categories vc join public.categories c on c.id=vc.category_id
      group by c.id,c.name order by total desc,c.name limit 12
    ) c),'[]'),
    'recent',coalesce((select jsonb_agg(to_jsonb(r) order by created_at desc) from (
      select id,store_name,status,created_at from public.vendors
      where created_at>=from_date and created_at<to_date order by created_at desc,id limit 8
    ) r),'[]')
  ) into result;
  return result;
end
$$;

revoke all on function public.admin_review_vendor(uuid,text,text,boolean) from public, anon, authenticated;
revoke all on function public.admin_review_vendor_evidence(uuid,uuid,text,text) from public, anon, authenticated;
revoke all on function public.admin_vendor_queue_count() from public, anon, authenticated;
revoke all on function public.admin_vendor_list(text,text,uuid,text,timestamptz,timestamptz,text,integer,integer,boolean) from public, anon, authenticated;
revoke all on function public.admin_vendor_profile(uuid) from public, anon, authenticated;
revoke all on function public.admin_vendor_document_location(uuid) from public, anon, authenticated;
revoke all on function public.admin_vendor_evidence_queue(text,integer,integer) from public, anon, authenticated;
revoke all on function public.admin_vendor_overview(timestamptz,timestamptz) from public, anon, authenticated;
grant execute on function public.admin_review_vendor(uuid,text,text,boolean) to authenticated;
grant execute on function public.admin_review_vendor_evidence(uuid,uuid,text,text) to authenticated;
grant execute on function public.admin_vendor_queue_count() to authenticated;
grant execute on function public.admin_vendor_list(text,text,uuid,text,timestamptz,timestamptz,text,integer,integer,boolean) to authenticated;
grant execute on function public.admin_vendor_profile(uuid) to authenticated;
grant execute on function public.admin_vendor_document_location(uuid) to authenticated;
grant execute on function public.admin_vendor_evidence_queue(text,integer,integer) to authenticated;
grant execute on function public.admin_vendor_overview(timestamptz,timestamptz) to authenticated;

commit;
