begin;

create function public.guard_vendor_category_requirements()
returns trigger language plpgsql set search_path = ''
as $$
begin
  if tg_op='UPDATE' and new.vendor_required_documents is not distinct from old.vendor_required_documents then
    return new;
  end if;
  if tg_op='INSERT' and cardinality(new.vendor_required_documents)=0 then return new; end if;
  if current_user in ('authenticated','anon') and not coalesce(public.vendor_admin_authorized(),false) then
    raise exception 'Administrator MFA is required to change vendor verification requirements' using errcode='42501';
  end if;
  if cardinality(new.vendor_required_documents)>30 or exists (
    select from unnest(new.vendor_required_documents) item
    where item is null or btrim(item)='' or item<>btrim(item) or length(item)>80
  ) then raise exception 'Enter up to 30 nonblank document types of 80 characters or fewer'; end if;
  return new;
end
$$;

create trigger guard_vendor_category_requirements
before insert or update of vendor_required_documents on public.categories
for each row execute function public.guard_vendor_category_requirements();

create function public.guard_vendor_storage_settings()
returns trigger language plpgsql set search_path = ''
as $$
begin
  if current_user in ('authenticated','anon') then
    if tg_op<>'INSERT' and old.key in ('vendor_document_bucket','vendor_product_media_bucket') then
      raise exception 'Change Vendor Management storage through Vendor Settings' using errcode='42501';
    end if;
    if tg_op<>'DELETE' and new.key in ('vendor_document_bucket','vendor_product_media_bucket') then
      raise exception 'Change Vendor Management storage through Vendor Settings' using errcode='42501';
    end if;
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end
$$;

create trigger guard_vendor_storage_settings before insert or update or delete on public.website_settings
for each row execute function public.guard_vendor_storage_settings();

create function public.admin_vendor_storage_settings()
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
begin
  perform public.require_vendor_admin();
  return jsonb_build_object(
    'documents',public.vendor_review_bucket(),
    'media',public.vendor_media_bucket(),
    'private_buckets',coalesce((
      select jsonb_agg(id order by id) from storage.buckets
      where not public and id not in ('customer-avatars','invoices','return-attachments')
    ),'[]')
  );
end
$$;

create function public.admin_set_vendor_storage(documents text, media text)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  perform public.require_vendor_admin();
  perform pg_advisory_xact_lock(hashtextextended('factory1800-vendor-storage',0));
  documents := nullif(btrim(documents),'');
  media := nullif(btrim(media),'');
  if documents is not null and documents=media then
    raise exception 'Verification documents and product media require separate private buckets';
  end if;
  if exists (select from unnest(array[documents,media]) bucket(id)
    where bucket.id is not null and (
      bucket.id in ('customer-avatars','invoices','return-attachments') or not exists (
        select from storage.buckets b where b.id=bucket.id and not b.public
      )
    )
  ) then raise exception 'Select existing, private Seller Central buckets'; end if;

  -- Changing the pointer after a review would break the evidence chain.
  if public.vendor_review_bucket() is distinct from documents and exists (
    select from public.vendor_documents where reviewed_at is not null and status='verified'
  ) then raise exception 'Verified documents already use the configured bucket'; end if;
  if public.vendor_media_bucket() is distinct from media and exists (
    select from public.vendor_products where marketplace_price_paise is not null
  ) then raise exception 'Moderated products already use the configured bucket'; end if;

  insert into public.website_settings(key,value,is_public,description,updated_by) values
    ('vendor_document_bucket',coalesce(to_jsonb(documents),'null'),false,'Private Seller Central document bucket',auth.uid()),
    ('vendor_product_media_bucket',coalesce(to_jsonb(media),'null'),false,'Private Seller Central draft product media bucket',auth.uid())
  on conflict (key) do update set value=excluded.value,is_public=false,updated_by=excluded.updated_by;
end
$$;

create function public.notify_admins_of_vendor_event()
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
    when 'vendor_documents' then event_title := 'New vendor document'; destination := '/admin/vendors/documents';
    when 'vendor_categories' then event_title := 'Vendor category request'; destination := '/admin/vendors/categories';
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

revoke all on function public.notify_admins_of_vendor_event() from public, anon, authenticated;

create trigger vendor_registration_admin_notice after insert or update of status on public.vendors
for each row execute function public.notify_admins_of_vendor_event();
create trigger vendor_product_admin_notice after insert or update of approval_status on public.vendor_products
for each row execute function public.notify_admins_of_vendor_event();
create trigger vendor_quote_admin_notice after insert or update of status on public.vendor_quotes
for each row execute function public.notify_admins_of_vendor_event();

do $$
declare relation text;
begin
  foreach relation in array array['vendor_documents','vendor_categories','vendor_support_tickets','vendor_return_cases','vendor_settlements']
  loop
    execute format('create trigger vendor_event_admin_notice after insert on public.%I
      for each row execute function public.notify_admins_of_vendor_event()',relation);
  end loop;
end
$$;

revoke all on function public.admin_vendor_storage_settings() from public, anon, authenticated;
revoke all on function public.admin_set_vendor_storage(text,text) from public, anon, authenticated;
grant execute on function public.admin_vendor_storage_settings() to authenticated;
grant execute on function public.admin_set_vendor_storage(text,text) to authenticated;

commit;
