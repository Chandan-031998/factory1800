-- Read-only checks for migration 028. Run on an isolated target after applying 028.
begin read only;

with expected(signature,authenticated_execute) as (
  values
    ('public.admin_vendor_category_verification(uuid)',true),
    ('public.admin_review_vendor_evidence_dated(uuid,uuid,text,text,date)',true),
    ('public.admin_review_vendor_evidence(uuid,uuid,text,text)',true),
    ('public.vendor_category_review_blockers(uuid,uuid)',false),
    ('public.vendor_category_document_checks(uuid,uuid)',false)
)
select signature,p.oid is not null as present,
  has_function_privilege('anon',p.oid,'EXECUTE') as anonymous_can_execute,
  has_function_privilege('authenticated',p.oid,'EXECUTE')=expected.authenticated_execute as authenticated_grant_matches
from expected left join pg_proc p on p.oid=to_regprocedure(expected.signature);

select t.tgrelid::regclass as target_table,t.tgname,t.tgenabled
from pg_trigger t
where t.tgname in ('guard_vendor_expiring_documents','enforce_vendor_category_approval',
  'enforce_vendor_document_verification','enforce_vendor_product_category_readiness','guard_vendor_bucket_versioning')
order by t.tgname;

select policyname,cmd,permissive,roles from pg_policies
where schemaname='storage' and tablename='objects' and policyname like 'vendor_private_%'
order by policyname;

select c.oid::regclass as target_table,c.relrowsecurity as rls_enabled
from pg_class c where c.oid in ('public.vendors'::regclass,'public.vendor_documents'::regclass,
  'public.vendor_categories'::regclass,'public.vendor_products'::regclass,'storage.objects'::regclass)
order by 1;

rollback;
