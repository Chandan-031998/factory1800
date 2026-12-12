-- Read-only. Run only after 01 confirms migrations 023–027 are present.
-- Returns counts and configuration metadata, without any document paths or account identifiers.
begin read only;
set local statement_timeout = '30s';

with expected(key) as (values ('vendor_document_bucket'),('vendor_product_media_bucket'))
select e.key, b.id as configured_bucket, b.public as bucket_is_public, b.versioning_status,
  b.file_size_limit,b.allowed_mime_types,
  case
    when s.key is null or s.value='null'::jsonb then 'unconfigured'
    when s.is_public then 'public setting'
    when b.id is null then 'bucket missing'
    when b.public then 'bucket is public'
    when b.id in ('customer-avatars','invoices','return-attachments') then 'bucket reserved'
    when b.versioning_status is distinct from 'DISABLED' then 'versioning requires review'
    when exists (select from public.website_settings other
      where other.key in ('vendor_document_bucket','vendor_product_media_bucket')
        and other.key<>e.key and other.value=s.value) then 'buckets must differ'
    else 'private bucket resolved; test the Storage API before launch'
  end as readiness
from expected e left join public.website_settings s on s.key=e.key
left join storage.buckets b on b.id=s.value #>> '{}' order by e.key;

select policyname,cmd,permissive,roles,qual,with_check
from pg_policies where schemaname='storage' and tablename='objects' order by policyname;

with pending as (
  select v.id,v.status,v.onboarding_completed from public.vendors v
  where v.status in ('pending_verification','under_review')
)
select status,onboarding_completed,count(*) as vendor_count,
  count(*) filter (where exists(select from public.vendor_addresses a where a.vendor_id=pending.id)) as with_addresses,
  count(*) filter (where exists(select from public.vendor_documents d where d.vendor_id=pending.id)) as with_documents,
  count(*) filter (where exists(select from public.vendor_documents d where d.vendor_id=pending.id and d.status='verified' and d.reviewed_at is not null)) as with_verified_documents,
  count(*) filter (where exists(select from public.vendor_bank_accounts b where b.vendor_id=pending.id)) as with_bank_accounts,
  count(*) filter (where exists(select from public.vendor_agreements a where a.vendor_id=pending.id)) as with_agreements,
  count(*) filter (where exists(select from public.vendor_categories c where c.vendor_id=pending.id)) as with_categories,
  count(*) filter (where exists(select from public.vendor_categories c where c.vendor_id=pending.id and c.approved_at is not null)) as with_approved_categories
from pending group by status,onboarding_completed order by status,onboarding_completed;

select c.oid::regclass as relation,c.relrowsecurity as rls_enabled
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where c.relkind in ('p','r') and (
  (n.nspname='public' and (c.relname like 'vendor%' or c.relname in (
    'categories','products','orders','profiles','category_attributes','category_attribute_groups','attribute_options')))
  or (n.nspname='storage' and c.relname='objects')
) order by 1;

rollback;
