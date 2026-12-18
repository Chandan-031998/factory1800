begin;

-- The Edge Function verifies the actual bearer token before supplying actor/AAL.
create function public.admin_dataset_original_location(media_id uuid, actor uuid, aal text)
returns table(bucket text,path text,mime_type text)
language sql stable security definer set search_path='' as $$
  select b.id,o.name,o.metadata->>'mimetype'
  from public.vendor_product_media m
  join public.vendor_products p on p.id=m.product_id
  join public.vendors v on v.id=p.vendor_id
  join storage.buckets b on b.id=public.vendor_product_media_bucket_for_object(m.storage_path) and not b.public
  join storage.objects o on o.bucket_id=b.id and o.name=m.storage_path
  where m.id=media_id and actor is not null and aal='aal2'
    and v.created_by_user_id is distinct from actor
    and exists(select from public.user_roles ur join public.roles r on r.id=ur.role_id where ur.user_id=actor and r.code='admin')
    and not exists(select from public.vendor_users u where u.vendor_id=p.vendor_id and u.user_id=actor)
    and public.vendor_document_object(p.vendor_id,m.storage_path)
    and not exists(select from public.vendor_documents d where d.storage_path=m.storage_path)
    and not exists(select from public.vendor_bank_accounts a where a.verification_document_path=m.storage_path)
    and not exists(select from public.vendor_bank_verification_history h where h.storage_path=m.storage_path)
$$;

create or replace function public.admin_vendor_product_media(target uuid,evidence uuid default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb; supplier uuid;
begin
  perform public.require_vendor_admin();
  select p.vendor_id into supplier from public.vendor_products p where p.id=target;
  if supplier is null then raise exception 'Dataset unavailable' using errcode='42501'; end if;
  perform public.require_vendor_admin(supplier);
  if evidence is not null then
    select jsonb_build_object('id',m.id,'type',m.mimetype) into result
    from public.vendor_reviewable_media(target) m where m.id=evidence;
    if result is null then raise exception 'This media file is unavailable in authorised storage'; end if;
  else
    select coalesce(jsonb_agg(jsonb_build_object('id',m.id,'type',m.mimetype,'primary',m.is_primary,
      'label',coalesce(nullif(m.alt_text,''),'Submitted file'))
      order by m.is_primary desc,m.display_order,m.id),'[]') into result from public.vendor_reviewable_media(target) m;
  end if;
  return result;
end
$$;

-- Seller uploads and reads of their own objects still use the existing Storage policy.
create policy vendor_admin_original_proxy on storage.objects as restrictive for select to anon,authenticated
using (not public.is_configured_vendor_bucket(bucket_id) or public.vendor_private_storage_access(bucket_id,name,false));

revoke execute on function public.admin_vendor_dataset_media_locations(uuid[]) from public,anon,authenticated;
revoke all on function public.admin_dataset_original_location(uuid,uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.admin_dataset_original_location(uuid,uuid,text) to service_role;

commit;
