-- Seller Central submission moderation. Published storefront inventory is managed separately.
begin;

alter table public.vendor_products add column marketplace_price_paise integer
  check (marketplace_price_paise > 0);

create or replace function public.prevent_vendor_product_sensitive_changes()
returns trigger language plpgsql set search_path = ''
as $$
begin
  if current_user in ('authenticated','anon') then
    if tg_op='INSERT' then
      if new.approved_by is not null or new.approved_at is not null or new.marketplace_price_paise is not null then
        raise exception 'Product review fields are protected' using errcode='42501';
      end if;
    elsif row(old.vendor_id,old.approved_by,old.approved_at,old.marketplace_price_paise)
      is distinct from row(new.vendor_id,new.approved_by,new.approved_at,new.marketplace_price_paise) then
      raise exception 'Product review fields are protected' using errcode='42501';
    end if;
  end if;
  return new;
end
$$;

create trigger vendor_product_protect_insert_fields before insert on public.vendor_products
for each row execute function public.prevent_vendor_product_sensitive_changes();

create function public.vendor_media_bucket()
returns text language sql stable security definer set search_path = ''
as $$
  select b.id from public.website_settings s join storage.buckets b on b.id=s.value #>> '{}'
  where s.key='vendor_product_media_bucket' and not s.is_public and not b.public
    and b.id not in ('customer-avatars','invoices','return-attachments')
    and b.id is distinct from public.vendor_review_bucket()
$$;

create function public.vendor_reviewable_media(target uuid)
returns table (id uuid,object_name text,mimetype text,is_primary boolean,display_order integer,alt_text text)
language sql stable security definer set search_path = ''
as $$
  select m.id,m.storage_path,o.metadata->>'mimetype',m.is_primary,m.display_order,m.alt_text
  from public.vendor_product_media m join public.vendor_products p on p.id=m.product_id
  join storage.objects o on o.bucket_id=public.vendor_media_bucket() and o.name=m.storage_path
  where m.product_id=target and public.vendor_document_object(p.vendor_id,m.storage_path)
    and o.metadata->>'mimetype' in ('image/jpeg','image/png','image/webp','image/avif','video/mp4','video/webm')
$$;

create function public.vendor_admin_can_read_media(bucket text, object_name text)
returns boolean language sql stable security definer set search_path = ''
as $$
  select coalesce(public.vendor_admin_authorized(),false) and bucket=public.vendor_media_bucket()
    and exists (
      select from public.vendor_product_media m join public.vendor_products p on p.id=m.product_id
      where m.storage_path=object_name and public.vendor_document_object(p.vendor_id,object_name)
    )
$$;

create function public.vendor_media_locked(bucket text, object_name text)
returns boolean language sql stable security definer set search_path = ''
as $$
  select coalesce(bucket=public.vendor_media_bucket(),false) and exists (
    select from public.vendor_product_media m join public.vendor_products p on p.id=m.product_id
    where m.storage_path=object_name and public.vendor_document_object(p.vendor_id,object_name)
      and p.approval_status in ('under_review','approved','inactive','archived')
  )
$$;

create policy vendor_admin_review_media_read on storage.objects for select to authenticated
  using (public.vendor_admin_can_read_media(bucket_id,name));
create policy vendor_media_locked_preserve_insert on storage.objects as restrictive for insert to authenticated
  with check (not public.vendor_media_locked(bucket_id,name));
create policy vendor_review_media_preserve_update on storage.objects as restrictive for update to authenticated
  using (not public.vendor_media_locked(bucket_id,name))
  with check (not public.vendor_media_locked(bucket_id,name));
create policy vendor_review_media_preserve_delete on storage.objects as restrictive for delete to authenticated
  using (not public.vendor_media_locked(bucket_id,name));

create function public.admin_vendor_product_media(target uuid, evidence uuid default null)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare result jsonb;
begin
  perform public.require_vendor_admin();
  if evidence is null then
    select coalesce(jsonb_agg(jsonb_build_object('id',m.id,'type',m.mimetype,'primary',m.is_primary,
      'label',coalesce(nullif(m.alt_text,''),regexp_replace(m.object_name,'^.*/','')))
      order by m.is_primary desc,m.display_order,m.id),'[]') into result from public.vendor_reviewable_media(target) m;
  else
    select jsonb_build_object('bucket',public.vendor_media_bucket(),'path',m.object_name,'type',m.mimetype)
      into result from public.vendor_reviewable_media(target) m where m.id=evidence;
    if result is null then raise exception 'This media file is unavailable in authorised storage'; end if;
  end if;
  return result;
end
$$;

create function public.admin_review_vendor_product(target uuid, operation text, note text, price_paise integer default null)
returns void language plpgsql security definer set search_path = ''
as $$
declare
  submission public.vendor_products;
  owner_id uuid;
  account_status text;
  next_status text;
begin
  perform public.require_vendor_admin();
  select vendor_id into strict owner_id from public.vendor_products where id=target;
  perform public.require_vendor_admin(owner_id);
  select status into strict account_status from public.vendors where id=owner_id for update;
  select * into strict submission from public.vendor_products where id=target and vendor_id=owner_id for update;
  note := nullif(btrim(note),'');
  if length(note)>2000 or (operation<>'start' and note is null) then
    raise exception 'Enter review remarks of up to 2,000 characters' using errcode='22023';
  end if;
  if operation='start' and submission.approval_status='submitted' then
    next_status := 'under_review';
  elsif operation in ('corrections','reject') and submission.approval_status in ('submitted','under_review') then
    next_status := case when operation='corrections' then 'draft' else 'rejected' end;
  elsif operation='approve' and submission.approval_status='under_review' then
    if account_status<>'approved' or not exists (
      select from public.vendor_categories vc join public.categories c on c.id=vc.category_id
      where vc.vendor_id=owner_id and vc.category_id=submission.category_id and vc.approved_at is not null and c.is_active
    ) then raise exception 'Seller and category permission must be approved'; end if;
    if price_paise is null or price_paise<=0 or nullif(btrim(submission.name),'') is null
      or nullif(btrim(submission.sku),'') is null or coalesce(submission.vendor_price,0)<=0 then
      raise exception 'Product name, SKU, vendor price and final selling price are required';
    end if;
    if not exists (select from public.vendor_reviewable_media(target) where mimetype like 'image/%')
      or exists (select from public.vendor_product_media m where m.product_id=target and not exists (
        select from public.vendor_reviewable_media(target) a where a.id=m.id
      )) then raise exception 'Reviewable media in private storage is required'; end if;
    if exists (
      select from public.category_attributes a
      join public.categories c on c.id=submission.category_id where a.category_id in (c.id,c.parent_id)
        and a.is_active and a.is_required and (
          (not a.is_variant_attribute and not exists (
            select from public.vendor_product_attributes pa where pa.product_id=target and pa.attribute_id=a.id
              and pa.value not in ('null','""','[]','{}')
          )) or (a.is_variant_attribute and (
            not exists (select from public.vendor_product_variants vp where vp.product_id=target and vp.is_active)
            or exists (select from public.vendor_product_variants vp where vp.product_id=target and vp.is_active
              and coalesce(vp.attribute_values->a.attribute_key,'null') in ('null','""','[]','{}'))
          ))
        )
    ) then raise exception 'Complete all required product and variant specifications'; end if;
    next_status := 'approved';
  elsif operation='archive' and submission.approval_status in ('approved','inactive','rejected') then
    next_status := 'archived';
  elsif operation='deactivate' and submission.approval_status='approved' then
    next_status := 'inactive';
  else raise exception 'This product review action is unavailable for the current status'; end if;

  update public.vendor_products p set approval_status=next_status,approval_notes=note,updated_at=now(),
    approved_by=case when operation='approve' then auth.uid() else p.approved_by end,
    approved_at=case when operation='approve' then now() else p.approved_at end,
    marketplace_price_paise=case when operation='approve' then price_paise else p.marketplace_price_paise end
  where p.id=target;
  insert into public.vendor_notifications(vendor_id,title,body)
    values(owner_id,'Product review update',submission.name || ' · ' || replace(next_status,'_',' ') || coalesce(chr(10) || note,''));
  insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
    values(auth.uid(),'vendor.product_'||operation,'vendor_products',target::text,
      jsonb_build_object('status',submission.approval_status,'marketplace_price_paise',submission.marketplace_price_paise),
      jsonb_build_object('vendor_id',owner_id,'status',next_status,'marketplace_price_paise',
        case when operation='approve' then price_paise else submission.marketplace_price_paise end,'note',note));
end
$$;

revoke all on function public.vendor_media_bucket() from public, anon, authenticated;
revoke all on function public.vendor_reviewable_media(uuid) from public, anon, authenticated;
revoke all on function public.vendor_admin_can_read_media(text,text) from public, anon, authenticated;
revoke all on function public.vendor_media_locked(text,text) from public, anon, authenticated;
revoke all on function public.admin_vendor_product_media(uuid,uuid) from public, anon, authenticated;
revoke all on function public.admin_review_vendor_product(uuid,text,text,integer) from public, anon, authenticated;
grant execute on function public.vendor_admin_can_read_media(text,text) to authenticated;
grant execute on function public.vendor_media_locked(text,text) to authenticated;
grant execute on function public.admin_vendor_product_media(uuid,uuid) to authenticated;
grant execute on function public.admin_review_vendor_product(uuid,text,text,integer) to authenticated;

commit;
