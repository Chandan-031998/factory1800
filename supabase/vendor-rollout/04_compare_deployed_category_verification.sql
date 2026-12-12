-- Read-only verification for the exact 028 definitions reviewed on 11 December 2026.
-- One row per migration. Every mismatches array must be empty before history repair.
begin read only;
set local search_path = public, pg_catalog;
set local statement_timeout = '30s';

with expected as (
  select * from jsonb_to_recordset($expected$
[{"migration":"202612110028","kind":"function","schema_name":"public","table_name":null,"object_name":"guard_vendor_expiring_documents","definition":{"parameters":"","hash":"46e528c6d2221f08971880a4beece06c","owner":"postgres","definer":false,"settings":["search_path=\"\""],"anon_execute":false,"authenticated_execute":false,"service_role_execute":true}},
{"migration":"202612110028","kind":"function","schema_name":"public","table_name":null,"object_name":"vendor_category_ancestry","definition":{"parameters":"category uuid","hash":"b0fd63a2a466205aadd2f4fc2e56080a","owner":"postgres","definer":false,"settings":["search_path=\"\""],"anon_execute":false,"authenticated_execute":false,"service_role_execute":true}},
{"migration":"202612110028","kind":"function","schema_name":"public","table_name":null,"object_name":"vendor_category_document_rules","definition":{"parameters":"category uuid","hash":"5eb4020efbb000ce26c04dffcd1a0e3b","owner":"postgres","definer":false,"settings":["search_path=\"\""],"anon_execute":false,"authenticated_execute":false,"service_role_execute":true}},
{"migration":"202612110028","kind":"function","schema_name":"public","table_name":null,"object_name":"vendor_business_review_blockers","definition":{"parameters":"target uuid","hash":"0462f2b36383ca389645a90b02ee84b8","owner":"postgres","definer":false,"settings":["search_path=\"\""],"anon_execute":false,"authenticated_execute":false,"service_role_execute":true}},
{"migration":"202612110028","kind":"function","schema_name":"public","table_name":null,"object_name":"vendor_category_document_checks","definition":{"parameters":"target uuid, category uuid","hash":"4daf9e803ea4056bf2d1f2f5b9a3c877","owner":"postgres","definer":false,"settings":["search_path=\"\""],"anon_execute":false,"authenticated_execute":false,"service_role_execute":true}},
{"migration":"202612110028","kind":"function","schema_name":"public","table_name":null,"object_name":"vendor_category_review_blockers","definition":{"parameters":"target uuid, category uuid","hash":"0820098b1cdaab107de6db95cf02b45b","owner":"postgres","definer":false,"settings":["search_path=\"\""],"anon_execute":false,"authenticated_execute":false,"service_role_execute":true}},
{"migration":"202612110028","kind":"function","schema_name":"public","table_name":null,"object_name":"vendor_review_requirements","definition":{"parameters":"target uuid","hash":"38a99443d9ff0539fceaf3f1785caf4f","owner":"postgres","definer":true,"settings":["search_path=\"\""],"anon_execute":false,"authenticated_execute":false,"service_role_execute":true}},
{"migration":"202612110028","kind":"function","schema_name":"public","table_name":null,"object_name":"enforce_vendor_category_approval","definition":{"parameters":"","hash":"9dfcd3b4fe03bef8504cb38664aa83dc","owner":"postgres","definer":true,"settings":["search_path=\"\""],"anon_execute":false,"authenticated_execute":false,"service_role_execute":true}},
{"migration":"202612110028","kind":"function","schema_name":"public","table_name":null,"object_name":"enforce_vendor_document_verification","definition":{"parameters":"","hash":"a7a3851fba1b4af05350ad88c0394820","owner":"postgres","definer":true,"settings":["search_path=\"\""],"anon_execute":false,"authenticated_execute":false,"service_role_execute":true}},
{"migration":"202612110028","kind":"function","schema_name":"public","table_name":null,"object_name":"admin_review_vendor_evidence_dated","definition":{"parameters":"target uuid, evidence uuid, operation text, note text, valid_until date","hash":"291c9b842e7fbef3b5897bb6cde2d519","owner":"postgres","definer":true,"settings":["search_path=\"\""],"anon_execute":false,"authenticated_execute":true,"service_role_execute":true}},
{"migration":"202612110028","kind":"function","schema_name":"public","table_name":null,"object_name":"admin_review_vendor_evidence","definition":{"parameters":"target uuid, evidence uuid, operation text, note text","hash":"3d89e70adfca0f3d349f4aa81c70bda9","owner":"postgres","definer":true,"settings":["search_path=\"\""],"anon_execute":false,"authenticated_execute":true,"service_role_execute":true}},
{"migration":"202612110028","kind":"function","schema_name":"public","table_name":null,"object_name":"admin_vendor_category_verification","definition":{"parameters":"target uuid","hash":"a88b8b7721653a0d5d8c953dcd9741f2","owner":"postgres","definer":true,"settings":["search_path=\"\""],"anon_execute":false,"authenticated_execute":true,"service_role_execute":true}},
{"migration":"202612110028","kind":"function","schema_name":"public","table_name":null,"object_name":"enforce_vendor_product_category_readiness","definition":{"parameters":"","hash":"806c40a2a4311e392d5d67c2fd9d2100","owner":"postgres","definer":true,"settings":["search_path=\"\""],"anon_execute":false,"authenticated_execute":false,"service_role_execute":true}},
{"migration":"202612110028","kind":"function","schema_name":"public","table_name":null,"object_name":"vendor_review_bucket","definition":{"parameters":"","hash":"a05123547b0aa57480e3b72d819c746d","owner":"postgres","definer":true,"settings":["search_path=\"\""],"anon_execute":false,"authenticated_execute":false,"service_role_execute":true}},
{"migration":"202612110028","kind":"function","schema_name":"public","table_name":null,"object_name":"vendor_media_bucket","definition":{"parameters":"","hash":"67f1cf0ea33548323cb13afa7c46058d","owner":"postgres","definer":true,"settings":["search_path=\"\""],"anon_execute":false,"authenticated_execute":false,"service_role_execute":true}},
{"migration":"202612110028","kind":"function","schema_name":"public","table_name":null,"object_name":"guard_vendor_bucket_versioning","definition":{"parameters":"","hash":"a5c3ea1389cd6248b5294a56dff33818","owner":"postgres","definer":true,"settings":["search_path=\"\""],"anon_execute":false,"authenticated_execute":false,"service_role_execute":true}},
{"migration":"202612110028","kind":"function","schema_name":"public","table_name":null,"object_name":"is_configured_vendor_bucket","definition":{"parameters":"bucket text","hash":"74a00c637fb6ef80972a84b351afe745","owner":"postgres","definer":true,"settings":["search_path=\"\""],"anon_execute":true,"authenticated_execute":true,"service_role_execute":true}},
{"migration":"202612110028","kind":"function","schema_name":"public","table_name":null,"object_name":"vendor_private_storage_access","definition":{"parameters":"bucket text, object_name text, uploading boolean","hash":"9d7e10dbef00d66fd9d34d86ad333a86","owner":"postgres","definer":true,"settings":["search_path=\"\""],"anon_execute":true,"authenticated_execute":true,"service_role_execute":true}},
{"migration":"202612110028","kind":"function","schema_name":"public","table_name":null,"object_name":"vendor_private_storage_read_scope","definition":{"parameters":"bucket text, object_name text","hash":"b8f87373cea82e4933730515d11f702f","owner":"postgres","definer":true,"settings":["search_path=\"\""],"anon_execute":true,"authenticated_execute":true,"service_role_execute":true}},
{"migration":"202612110028","kind":"column","schema_name":"public","table_name":"categories","object_name":"vendor_expiring_documents","definition":{"default":"'{}'::text[]","name":"vendor_expiring_documents","not_null":true,"type":"text[]"}},
{"migration":"202612110028","kind":"column","schema_name":"public","table_name":"vendor_documents","object_name":"expires_on","definition":{"default":null,"name":"expires_on","not_null":false,"type":"date"}},
{"migration":"202612110028","kind":"column","schema_name":"public","table_name":"vendor_categories","object_name":"review_note","definition":{"default":null,"name":"review_note","not_null":false,"type":"text"}},
{"migration":"202612110028","kind":"column","schema_name":"public","table_name":"vendor_categories","object_name":"corrections_requested_at","definition":{"default":null,"name":"corrections_requested_at","not_null":false,"type":"timestamp with time zone"}},
{"migration":"202612110028","kind":"column","schema_name":"public","table_name":"vendor_categories","object_name":"corrections_requested_by","definition":{"default":null,"name":"corrections_requested_by","not_null":false,"type":"uuid"}},
{"migration":"202612110028","kind":"constraint","schema_name":"public","table_name":"vendor_categories","object_name":"vendor_categories_corrections_requested_by_fkey","definition":"FOREIGN KEY (corrections_requested_by) REFERENCES auth.users(id)"},
{"migration":"202612110028","kind":"policy","schema_name":"storage","table_name":"objects","object_name":"vendor_private_owner_select","definition":{"cmd":"SELECT","permissive":"PERMISSIVE","policyname":"vendor_private_owner_select","qual":"vendor_private_storage_access(bucket_id, name, false)","roles":["authenticated"],"with_check":null}},
{"migration":"202612110028","kind":"policy","schema_name":"storage","table_name":"objects","object_name":"vendor_private_owner_insert","definition":{"cmd":"INSERT","permissive":"PERMISSIVE","policyname":"vendor_private_owner_insert","qual":null,"roles":["authenticated"],"with_check":"vendor_private_storage_access(bucket_id, name, true)"}},
{"migration":"202612110028","kind":"policy","schema_name":"storage","table_name":"objects","object_name":"vendor_private_read_scope","definition":{"cmd":"SELECT","permissive":"RESTRICTIVE","policyname":"vendor_private_read_scope","qual":"vendor_private_storage_read_scope(bucket_id, name)","roles":["anon","authenticated"],"with_check":null}},
{"migration":"202612110028","kind":"policy","schema_name":"storage","table_name":"objects","object_name":"vendor_private_insert_scope","definition":{"cmd":"INSERT","permissive":"RESTRICTIVE","policyname":"vendor_private_insert_scope","qual":null,"roles":["anon","authenticated"],"with_check":"((NOT is_configured_vendor_bucket(bucket_id)) OR vendor_private_storage_access(bucket_id, name, true))"}},
{"migration":"202612110028","kind":"policy","schema_name":"storage","table_name":"objects","object_name":"vendor_private_no_overwrite","definition":{"cmd":"UPDATE","permissive":"RESTRICTIVE","policyname":"vendor_private_no_overwrite","qual":"(NOT is_configured_vendor_bucket(bucket_id))","roles":["anon","authenticated"],"with_check":"(NOT is_configured_vendor_bucket(bucket_id))"}},
{"migration":"202612110028","kind":"policy","schema_name":"storage","table_name":"objects","object_name":"vendor_private_no_delete","definition":{"cmd":"DELETE","permissive":"RESTRICTIVE","policyname":"vendor_private_no_delete","qual":"(NOT is_configured_vendor_bucket(bucket_id))","roles":["anon","authenticated"],"with_check":null}},
{"migration":"202612110028","kind":"trigger","schema_name":"public","table_name":"categories","object_name":"guard_vendor_expiring_documents","definition":{"definition":"CREATE TRIGGER guard_vendor_expiring_documents BEFORE INSERT OR UPDATE OF vendor_expiring_documents ON public.categories FOR EACH ROW EXECUTE FUNCTION guard_vendor_expiring_documents()","enabled":"O"}},
{"migration":"202612110028","kind":"trigger","schema_name":"public","table_name":"vendor_categories","object_name":"enforce_vendor_category_approval","definition":{"definition":"CREATE TRIGGER enforce_vendor_category_approval BEFORE INSERT OR UPDATE ON public.vendor_categories FOR EACH ROW EXECUTE FUNCTION enforce_vendor_category_approval()","enabled":"O"}},
{"migration":"202612110028","kind":"trigger","schema_name":"public","table_name":"vendor_documents","object_name":"enforce_vendor_document_verification","definition":{"definition":"CREATE TRIGGER enforce_vendor_document_verification BEFORE INSERT OR UPDATE ON public.vendor_documents FOR EACH ROW EXECUTE FUNCTION enforce_vendor_document_verification()","enabled":"O"}},
{"migration":"202612110028","kind":"trigger","schema_name":"public","table_name":"vendor_products","object_name":"enforce_vendor_product_category_readiness","definition":{"definition":"CREATE TRIGGER enforce_vendor_product_category_readiness BEFORE INSERT OR UPDATE OF approval_status, category_id, vendor_id ON public.vendor_products FOR EACH ROW EXECUTE FUNCTION enforce_vendor_product_category_readiness()","enabled":"O"}},
{"migration":"202612110028","kind":"trigger","schema_name":"public","table_name":"website_settings","object_name":"guard_vendor_bucket_versioning","definition":{"definition":"CREATE TRIGGER guard_vendor_bucket_versioning BEFORE INSERT OR UPDATE OF value, key ON public.website_settings FOR EACH ROW EXECUTE FUNCTION guard_vendor_bucket_versioning()","enabled":"O"}}]
$expected$::jsonb) as x(migration text,kind text,schema_name text,table_name text,object_name text,definition jsonb)
), compared as (
  select e.*, case e.kind
  when 'function' then (
    select jsonb_build_object('parameters',pg_get_function_identity_arguments(p.oid),'hash',md5(pg_get_functiondef(p.oid)),
      'owner',pg_get_userbyid(p.proowner),'definer',p.prosecdef,'settings',p.proconfig,
      'anon_execute',has_function_privilege('anon',p.oid,'EXECUTE'),
      'authenticated_execute',has_function_privilege('authenticated',p.oid,'EXECUTE'),
      'service_role_execute',has_function_privilege('service_role',p.oid,'EXECUTE'))
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname=e.schema_name and p.proname=e.object_name and p.prokind='f'
      and pg_get_function_identity_arguments(p.oid)=e.definition->>'parameters'
  )
  when 'column' then (
    select jsonb_build_object('name',a.attname,'type',format_type(a.atttypid,a.atttypmod),
      'not_null',a.attnotnull,'default',pg_get_expr(d.adbin,d.adrelid))
    from pg_attribute a left join pg_attrdef d on d.adrelid=a.attrelid and d.adnum=a.attnum
    where a.attrelid=to_regclass(format('%I.%I',e.schema_name,e.table_name))
      and a.attname=e.object_name and a.attnum>0 and not a.attisdropped
  )
  when 'constraint' then (
    select to_jsonb(pg_get_constraintdef(c.oid)) from pg_constraint c
    where c.conrelid=to_regclass(format('%I.%I',e.schema_name,e.table_name)) and c.conname=e.object_name and c.convalidated
  )
  when 'index' then (
    select to_jsonb(pg_get_indexdef(i.indexrelid)) from pg_index i join pg_class c on c.oid=i.indexrelid
    where i.indrelid=to_regclass(format('%I.%I',e.schema_name,e.table_name)) and c.relname=e.object_name and i.indisvalid
  )
  when 'trigger' then (
    select jsonb_build_object('definition',pg_get_triggerdef(t.oid),'enabled',t.tgenabled) from pg_trigger t
    where t.tgrelid=to_regclass(format('%I.%I',e.schema_name,e.table_name)) and t.tgname=e.object_name and not t.tgisinternal
  )
  when 'policy' then (
    select to_jsonb(p)-'schemaname'-'tablename' from pg_policies p
    where p.schemaname=e.schema_name and p.tablename=e.table_name and p.policyname=e.object_name
  )
  end as live_definition
  from expected e
)
select migration, count(*) as objects_checked,
  count(*) filter (where definition=live_definition) as matched,
  coalesce(jsonb_agg(jsonb_build_object('kind',kind,'schema',schema_name,'table',table_name,'name',object_name,
    'state',case when live_definition is null then 'missing' else 'different' end)
    order by kind,table_name,object_name) filter (where definition is distinct from live_definition),'[]') as mismatches,
  exists(select from supabase_migrations.schema_migrations h where h.version=compared.migration) as history_recorded
from compared group by migration order by migration;

rollback;
