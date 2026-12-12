begin;

-- Seller Central can have existing product uploads in the verification bucket.
-- Prefer the dedicated media bucket, and exclude evidence from the fallback.
create function public.vendor_product_media_bucket_for_object(object_name text)
returns text language sql stable security definer set search_path = ''
as $$
  select o.bucket_id
  from storage.objects o
  cross join (select public.vendor_media_bucket() as media, public.vendor_review_bucket() as documents) buckets
  where o.name = object_name
    and o.metadata->>'mimetype' in ('image/jpeg','image/png','image/webp','image/avif','video/mp4','video/webm')
    and (
      o.bucket_id = buckets.media
      or (
        o.bucket_id = buckets.documents
        and not exists (select from public.vendor_documents d where d.storage_path = object_name)
        and not exists (select from public.vendor_bank_accounts b where b.verification_document_path = object_name)
      )
    )
  order by (o.bucket_id = buckets.media) desc nulls last
  limit 1
$$;

revoke all on function public.vendor_product_media_bucket_for_object(text) from public, anon, authenticated;

create or replace function public.vendor_reviewable_media(target uuid)
returns table (id uuid,object_name text,mimetype text,is_primary boolean,display_order integer,alt_text text)
language sql stable security definer set search_path = ''
as $$
  select m.id,m.storage_path,o.metadata->>'mimetype',m.is_primary,m.display_order,m.alt_text
  from public.vendor_product_media m
  join public.vendor_products p on p.id = m.product_id
  join storage.objects o on o.bucket_id = public.vendor_product_media_bucket_for_object(m.storage_path)
    and o.name = m.storage_path
  where m.product_id = target and public.vendor_document_object(p.vendor_id,m.storage_path)
$$;

create or replace function public.vendor_admin_can_read_media(bucket text, object_name text)
returns boolean language sql stable security definer set search_path = ''
as $$
  select coalesce(public.vendor_admin_authorized(),false) and exists (
    select from public.vendor_product_media m
    join public.vendor_products p on p.id = m.product_id
    where m.storage_path = object_name and public.vendor_document_object(p.vendor_id,object_name)
      and bucket = public.vendor_product_media_bucket_for_object(object_name)
  )
$$;

create or replace function public.vendor_media_locked(bucket text, object_name text)
returns boolean language sql stable security definer set search_path = ''
as $$
  select coalesce(bucket in (public.vendor_media_bucket(),public.vendor_review_bucket()),false) and exists (
    select from public.vendor_product_media m
    join public.vendor_products p on p.id = m.product_id
    where m.storage_path = object_name and public.vendor_document_object(p.vendor_id,object_name)
      and p.approval_status in ('under_review','approved','inactive','archived')
  )
$$;

create or replace function public.admin_vendor_product_media(target uuid, evidence uuid default null)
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
    select jsonb_build_object('bucket',public.vendor_product_media_bucket_for_object(m.object_name),
      'path',m.object_name,'type',m.mimetype)
      into result from public.vendor_reviewable_media(target) m where m.id=evidence;
    if result is null then raise exception 'This media file is unavailable in authorised storage'; end if;
  end if;
  return result;
end
$$;

commit;
