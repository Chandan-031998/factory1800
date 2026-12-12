-- Read-only. Run this on the intended project and save the results privately.
begin read only;
set local statement_timeout = '30s';

select current_database() as database_name, current_user as reader,
  current_setting('server_version') as postgres_version,
  to_regclass('supabase_migrations.schema_migrations') as migration_history;
select version from supabase_migrations.schema_migrations order by version;

with scope as (
  select c.oid,n.nspname,c.relname,c.relrowsecurity,c.relforcerowsecurity,c.reltuples
  from pg_catalog.pg_class c join pg_catalog.pg_namespace n on n.oid=c.relnamespace
  where c.relkind in ('r','p') and (
    (n.nspname='public' and (c.relname like 'vendor%' or c.relname in
      ('categories','category_attributes','category_attribute_groups','attribute_options','commission_rules',
       'products','product_variants','profiles','orders','order_items','notifications','audit_logs',
       'website_settings','roles','user_roles','addresses','customers','payments','carts','inventory')))
    or (n.nspname='storage' and c.relname in ('objects','buckets'))
    or (n.nspname='auth' and c.relname in ('users','mfa_factors'))
  )
)
select nspname as schema_name,relname as table_name,relrowsecurity as rls,relforcerowsecurity as force_rls,
  reltuples::bigint as estimated_rows,
  pg_catalog.has_table_privilege('anon',oid,'SELECT') as anon_select_grant,
  pg_catalog.has_table_privilege('authenticated',oid,'SELECT') as authenticated_select_grant,
  pg_catalog.has_table_privilege('authenticated',oid,'UPDATE') as authenticated_update_grant,
  (select jsonb_agg(jsonb_build_object('name',a.attname,'type',format_type(a.atttypid,a.atttypmod),
    'not_null',a.attnotnull,'default',pg_get_expr(d.adbin,d.adrelid)) order by a.attnum)
   from pg_catalog.pg_attribute a left join pg_catalog.pg_attrdef d on d.adrelid=a.attrelid and d.adnum=a.attnum
   where a.attrelid=scope.oid and a.attnum>0 and not a.attisdropped) as columns,
  (select jsonb_object_agg(k.conname,pg_get_constraintdef(k.oid)) from pg_catalog.pg_constraint k where k.conrelid=scope.oid) as constraints,
  (select jsonb_object_agg(i.relname,pg_get_indexdef(i.oid)) from pg_catalog.pg_index x
   join pg_catalog.pg_class i on i.oid=x.indexrelid where x.indrelid=scope.oid) as indexes,
  (select jsonb_object_agg(t.tgname,jsonb_build_object('definition',pg_get_triggerdef(t.oid),'enabled',t.tgenabled))
   from pg_catalog.pg_trigger t where t.tgrelid=scope.oid and not t.tgisinternal) as triggers,
  (select jsonb_agg(to_jsonb(p) - 'schemaname' - 'tablename' order by p.policyname)
   from pg_catalog.pg_policies p where p.schemaname=scope.nspname and p.tablename=scope.relname) as policies
from scope order by nspname,relname;

select n.nspname as schema_name,p.proname as function_name,pg_get_function_identity_arguments(p.oid) as parameters,
  pg_get_userbyid(p.proowner) as owner,p.prosecdef as security_definer,p.proconfig as settings,
  has_function_privilege('anon',p.oid,'EXECUTE') as anon_execute,
  has_function_privilege('authenticated',p.oid,'EXECUTE') as authenticated_execute,
  has_function_privilege('service_role',p.oid,'EXECUTE') as service_role_execute,
  p.proacl::text as acl,
  case when p.proname in ('is_administrator','is_vendor_member','adjust_vendor_product_stock',
       'prevent_vendor_product_sensitive_changes') then pg_get_functiondef(p.oid) end as definition
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public' and p.prokind='f' order by p.proname,parameters;

select id,public,file_size_limit,allowed_mime_types,
  (select count(*) from storage.objects o where o.bucket_id=b.id) as object_count
from storage.buckets b order by id;
select key,is_public,jsonb_typeof(value) as value_type from public.website_settings
where key in ('vendor_document_bucket','vendor_product_media_bucket');
select status,onboarding_completed,count(*) as vendors from public.vendors group by 1,2 order by 1,2;
select 'auth.users' as relation,count(*) as row_count from auth.users
union all select 'profiles',count(*) from public.profiles
union all select 'products',count(*) from public.products
union all select 'product_variants',count(*) from public.product_variants
union all select 'categories',count(*) from public.categories
union all select 'orders',count(*) from public.orders
union all select 'order_items',count(*) from public.order_items
union all select 'vendor_users',count(*) from public.vendor_users
union all select 'vendor_products',count(*) from public.vendor_products
union all select 'vendor_categories',count(*) from public.vendor_categories
union all select 'vendor_documents',count(*) from public.vendor_documents
union all select 'vendor_addresses',count(*) from public.vendor_addresses
union all select 'vendor_bank_accounts',count(*) from public.vendor_bank_accounts
union all select 'vendor_agreements',count(*) from public.vendor_agreements;

select count(distinct ur.user_id) filter (where f.status='verified') as admins_with_verified_mfa,
       count(distinct ur.user_id) as admins
from public.user_roles ur join public.roles r on r.id=ur.role_id
left join auth.mfa_factors f on f.user_id=ur.user_id where r.code='admin';

rollback;
