-- Run against a disposable Seller Central database with migrations through 064.
begin;

create function pg_temp.assert_media_check(pass boolean, message text) returns void
language plpgsql as $$
begin
  if pass is distinct from true then raise exception '%',message; end if;
end
$$;

insert into auth.users(id) values
  ('a2900000-0000-4000-8000-000000000001'),
  ('a2900000-0000-4000-8000-000000000002'),
  ('a2900000-0000-4000-8000-000000000003');
insert into public.roles(code,name) values ('admin','Admin') on conflict(code) do nothing;
insert into public.user_roles(user_id,role_id)
select 'a2900000-0000-4000-8000-000000000001',id from public.roles where code='admin';
insert into public.vendors(id,created_by_user_id,store_name,business_name,business_type,business_email,business_phone,status)
values ('a2900000-0000-4000-8000-000000000010','a2900000-0000-4000-8000-000000000002',
  'Media fixture','Media fixture','individual','media-fixture@example.test','1234567890','approved');
insert into public.vendor_users(vendor_id,user_id,role)
values ('a2900000-0000-4000-8000-000000000010','a2900000-0000-4000-8000-000000000002','owner');
insert into public.vendor_products(id,vendor_id,name,sku,slug)
values ('a2900000-0000-4000-8000-000000000020','a2900000-0000-4000-8000-000000000010',
  'Media fixture product','media-fixture','media-fixture');

insert into storage.buckets(id,name,public)
values ('isolated-029-docs','isolated-029-docs',false),('isolated-029-media','isolated-029-media',false);
insert into storage.objects(bucket_id,name,metadata)
select 'isolated-029-docs', 'a2900000-0000-4000-8000-000000000010/' || filename, '{"mimetype":"image/jpeg"}'::jsonb
from unnest(array['product.jpg','identity.jpg','bank.jpg','unlinked.jpg']) as filename;
insert into public.vendor_product_media(product_id,storage_path)
select 'a2900000-0000-4000-8000-000000000020','a2900000-0000-4000-8000-000000000010/' || filename
from unnest(array['product.jpg','identity.jpg','bank.jpg']) as filename;
insert into public.vendor_documents(vendor_id,document_type,storage_path)
values ('a2900000-0000-4000-8000-000000000010','identity_029','a2900000-0000-4000-8000-000000000010/identity.jpg');
insert into public.vendor_bank_accounts(vendor_id,account_holder_name,bank_name,encrypted_account_number,verification_document_path)
values ('a2900000-0000-4000-8000-000000000010','Fixture','Fixture','fixture',
  'a2900000-0000-4000-8000-000000000010/bank.jpg');

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"a2900000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select public.admin_set_vendor_storage('isolated-029-docs',null);
select pg_temp.assert_media_check(
  jsonb_array_length(public.admin_vendor_product_media('a2900000-0000-4000-8000-000000000020')) = 1,
  'Product listing includes the legacy image and excludes identity and bank evidence');
select pg_temp.assert_media_check((
  select count(*)=0 from storage.objects
  where bucket_id='isolated-029-docs' and name like '%/product.jpg'
),'Direct Admin Storage cannot bypass the proxy');
reset role;
select pg_temp.assert_media_check((
  select x.bucket='isolated-029-docs' from public.vendor_product_media m cross join lateral
  public.admin_dataset_original_location(m.id,'a2900000-0000-4000-8000-000000000001','aal2') x
  where m.storage_path like '%/product.jpg'
),'Authorized server locator preserves legacy bucket fallback');
set local role authenticated;
select pg_temp.assert_media_check((
  select count(*)=0 from storage.objects
  where bucket_id='isolated-029-docs' and name like '%/unlinked.jpg'
),'The admin Storage policy denies unlinked objects');

set local "request.jwt.claims" = '{"sub":"a2900000-0000-4000-8000-000000000003","role":"authenticated","aal":"aal2"}';
select pg_temp.assert_media_check((
  select count(*)=0 from storage.objects
  where bucket_id='isolated-029-docs' and name like '%/product.jpg'
),'The legacy file is hidden from other users');

reset role;
insert into storage.objects(bucket_id,name,metadata)
values ('isolated-029-media','a2900000-0000-4000-8000-000000000010/product.jpg','{"mimetype":"image/jpeg"}');
set local role authenticated;
set local "request.jwt.claims" = '{"sub":"a2900000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select public.admin_set_vendor_storage('isolated-029-docs','isolated-029-media');
reset role;
select pg_temp.assert_media_check((
  select x.bucket='isolated-029-media' from public.vendor_product_media m cross join lateral
  public.admin_dataset_original_location(m.id,'a2900000-0000-4000-8000-000000000001','aal2') x
  where m.storage_path like '%/product.jpg'
),'Server locator prefers the dedicated media bucket');
select pg_temp.assert_media_check(not exists(
  select from public.vendor_product_media m cross join lateral
  public.admin_dataset_original_location(m.id,'a2900000-0000-4000-8000-000000000001','aal1') x
),'Locator denies low assurance');
select pg_temp.assert_media_check(not exists(
  select from public.vendor_product_media m cross join lateral
  public.admin_dataset_original_location(m.id,'a2900000-0000-4000-8000-000000000003','aal2') x
),'Locator denies unauthorized actors');
rollback;
