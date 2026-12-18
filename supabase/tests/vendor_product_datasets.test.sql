-- Run only on a disposable database with Seller Central baseline and Phase 1 migration 049.
begin;

create function pg_temp.dataset_id(n integer) returns uuid language sql immutable
as $$ select ('a4900000-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid $$;
create function pg_temp.check_dataset(pass boolean, message text) returns text language plpgsql
as $$ begin if pass is distinct from true then raise exception '%',message; end if; return 'ok - '||message; end $$;
create function pg_temp.deny_dataset(command text, state text) returns void language plpgsql
as $$
begin
  begin execute command;
  exception when others then if sqlstate=state then return; end if; raise;
  end;
  raise exception 'Expected denial %',state;
end
$$;

insert into auth.users(id) select pg_temp.dataset_id(n) from generate_series(1,3) n;
insert into public.roles(code,name) values('admin','Administrator') on conflict(code) do nothing;
insert into public.user_roles(user_id,role_id)
select pg_temp.dataset_id(1),id from public.roles where code='admin';
insert into public.vendors(id,created_by_user_id,store_name,business_name,business_type,business_email,business_phone,status,onboarding_completed)
values(pg_temp.dataset_id(10),pg_temp.dataset_id(2),'Dataset Supplier','Dataset Supplier','individual','dataset-049@example.test','1234567890','approved',true),
  (pg_temp.dataset_id(11),pg_temp.dataset_id(3),'Other Dataset Supplier','Other Dataset Supplier','individual','other-049@example.test','1234567890','approved',true);
insert into public.vendor_users(vendor_id,user_id,role)
values(pg_temp.dataset_id(10),pg_temp.dataset_id(2),'owner'),(pg_temp.dataset_id(11),pg_temp.dataset_id(3),'owner');
insert into public.vendor_addresses(vendor_id,address_type,address_line1,city,country,postal_code)
select pg_temp.dataset_id(10),kind,'Fixture road','Mysuru','IN','570001' from unnest(array['registered','pickup','return']) kind;
insert into public.vendor_bank_accounts(vendor_id,account_holder_name,bank_name,encrypted_account_number)
values(pg_temp.dataset_id(10),'Dataset Fixture','Fixture Bank','isolated-fixture');
insert into public.vendor_agreements(vendor_id,accepted_by,agreement_version)
values(pg_temp.dataset_id(10),pg_temp.dataset_id(2),'049-fixture');
insert into public.categories(id,name,slug) values(pg_temp.dataset_id(20),'Dataset Category','dataset-049-root');
insert into public.categories(id,name,slug,parent_id)
values(pg_temp.dataset_id(21),'Dataset Subcategory','dataset-049-sub',pg_temp.dataset_id(20));
insert into public.vendor_categories(vendor_id,category_id) values(pg_temp.dataset_id(10),pg_temp.dataset_id(21));
insert into public.vendor_products(id,vendor_id,name,sku,slug,category_id,available_quantity,vendor_price,primary_image_path)
values(pg_temp.dataset_id(30),pg_temp.dataset_id(10),'Dataset Jacket','UNIT-049','unit-049',pg_temp.dataset_id(21),6,125,null),
  (pg_temp.dataset_id(31),pg_temp.dataset_id(11),'Missing Originals','MISSING-049','missing-049',null,0,45,'old-primary.png');
insert into public.vendor_product_variants(id,product_id,sku,attribute_values,available_quantity,is_active)
values(pg_temp.dataset_id(35),pg_temp.dataset_id(30),'UNIT-049-L','{"size":"L","color":"Black"}',4,true);

insert into storage.buckets(id,name,public) values('isolated-049-docs','isolated-049-docs',false);
set local role authenticated;
set local "request.jwt.claims" = '{"sub":"a4900000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select public.admin_set_vendor_storage('isolated-049-docs',null);
set local "request.jwt.claims" = '{"sub":"a4900000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
insert into storage.objects(bucket_id,name,metadata)
select 'isolated-049-docs',pg_temp.dataset_id(2)::text||'/'||f.name,f.metadata
from (values ('registration.pdf','{"mimetype":"application/pdf"}'::jsonb),
  ('front.png','{"mimetype":"image/png","width":400,"height":600,"size":1928}'::jsonb),
  ('back.png','{"mimetype":"image/png","size":2248}'::jsonb)) f(name,metadata);
reset role;
insert into public.vendor_documents(id,vendor_id,document_type,storage_path)
values(pg_temp.dataset_id(40),pg_temp.dataset_id(10),'registration_049',pg_temp.dataset_id(2)::text||'/registration.pdf');
set local role authenticated;
insert into public.vendor_product_media(id,product_id,storage_path,media_type,is_primary,display_order)
select pg_temp.dataset_id(f.id),pg_temp.dataset_id(30),pg_temp.dataset_id(2)::text||'/'||f.name,'image',f.id=41,f.id-41
from (values (41,'front.png'),(42,'back.png'),(43,'absent.png')) f(id,name);

select pg_temp.deny_dataset($$select public.admin_vendor_dataset_media_locations(array[pg_temp.dataset_id(41)])$$,'42501');
select pg_temp.deny_dataset($$select public.vendor_dataset_history(pg_temp.dataset_id(31))$$,'42501');
select pg_temp.deny_dataset($$select * from public.vendor_dataset_events$$,'42501');
select pg_temp.check_dataset(jsonb_array_length(public.vendor_dataset_history(pg_temp.dataset_id(30)))=0,
  'Vendor can read only permitted history and cannot call the Admin media locator');

set local "request.jwt.claims" = '{"sub":"a4900000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select public.admin_review_vendor_evidence_dated(pg_temp.dataset_id(10),pg_temp.dataset_id(40),'verify_document',null,null);
select public.admin_review_vendor_evidence_dated(pg_temp.dataset_id(10),pg_temp.dataset_id(21),'approve_category',null,null);
select pg_temp.check_dataset(
  public.admin_vendor_dataset_list('UNIT-049',pg_temp.dataset_id(10),pg_temp.dataset_id(20),null,'available','available')
    #>>'{rows,0,media,thumbnail_id}'=pg_temp.dataset_id(41)::text
  and public.admin_vendor_dataset_list('',pg_temp.dataset_id(11),null,null,'out','missing')
    #>>'{rows,0,media,state}'='legacy_unlinked',
  'Batch list filters, category parent, deterministic primary image and legacy path state');
select pg_temp.check_dataset(
  public.admin_vendor_dataset_gallery(pg_temp.dataset_id(30)) #>>'{0,width}'='400'
  and public.admin_vendor_dataset_gallery(pg_temp.dataset_id(30)) #>>'{2,available}'='false'
  and not (public.admin_vendor_dataset_gallery(pg_temp.dataset_id(30))->0 ?| array['bucket','path','storage_path']),
  'Gallery metadata identifies unavailable media and omits private paths');
select pg_temp.deny_dataset($$select public.admin_vendor_dataset_media_locations(array[pg_temp.dataset_id(41)])$$,'42501');
select pg_temp.deny_dataset($$select public.admin_dataset_original_location(pg_temp.dataset_id(41),pg_temp.dataset_id(1),'aal2')$$,'42501');
select pg_temp.deny_dataset($$select public.admin_vendor_product_media(pg_temp.dataset_id(31),pg_temp.dataset_id(41))$$,'P0001');

set local "request.jwt.claims" = '{"sub":"a4900000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
update public.vendor_products set approval_status='submitted' where id=pg_temp.dataset_id(30);
set local "request.jwt.claims" = '{"sub":"a4900000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select public.admin_review_vendor_dataset(pg_temp.dataset_id(30),'start','',array[]::text[],
  (public.admin_vendor_dataset_detail(pg_temp.dataset_id(30))#>>'{product,updated_at}')::timestamptz);
select pg_temp.deny_dataset($$select public.admin_review_vendor_dataset(pg_temp.dataset_id(30),'approve','Reviewed',array[]::text[],
  (public.admin_vendor_dataset_detail(pg_temp.dataset_id(30))#>>'{product,updated_at}')::timestamptz)$$,'P0001');
select pg_temp.deny_dataset($$select public.admin_review_vendor_dataset(pg_temp.dataset_id(30),'corrections','Fix linked file',
  array['images'],'2000-01-01'::timestamptz)$$,'40001');
select public.admin_review_vendor_dataset(pg_temp.dataset_id(30),'corrections','Replace the missing original',
  array['images','specifications'],(public.admin_vendor_dataset_detail(pg_temp.dataset_id(30))#>>'{product,updated_at}')::timestamptz);

set local "request.jwt.claims" = '{"sub":"a4900000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
select pg_temp.check_dataset(
  public.vendor_dataset_history(pg_temp.dataset_id(30)) #>>'{0,event}'='corrections'
  and public.vendor_dataset_history(pg_temp.dataset_id(30)) #>>'{0,correction_topics,0}'='images'
  and exists(select from public.vendor_notifications where vendor_id=pg_temp.dataset_id(10)
    and destination='/products/'||pg_temp.dataset_id(30)),
  'Vendor can read scoped correction topics and actionable destination');
insert into storage.objects(bucket_id,name,metadata)
values('isolated-049-docs',pg_temp.dataset_id(2)::text||'/absent.png','{"mimetype":"image/png"}');
update public.vendor_products set approval_status='submitted' where id=pg_temp.dataset_id(30);

set local "request.jwt.claims" = '{"sub":"a4900000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select public.admin_review_vendor_dataset(pg_temp.dataset_id(30),'start','',array[]::text[],
  (public.admin_vendor_dataset_detail(pg_temp.dataset_id(30))#>>'{product,updated_at}')::timestamptz);
select public.admin_review_vendor_dataset(pg_temp.dataset_id(30),'approve','Dataset verified',array[]::text[],
  (public.admin_vendor_dataset_detail(pg_temp.dataset_id(30))#>>'{product,updated_at}')::timestamptz);

reset role;
select pg_temp.check_dataset(
  exists(select from public.vendor_products where id=pg_temp.dataset_id(30) and approval_status='approved' and marketplace_price_paise is null)
  and exists(select from public.vendor_dataset_events where product_id=pg_temp.dataset_id(30) and event='resubmitted' and snapshot is not null)
  and exists(select from public.vendor_dataset_events where product_id=pg_temp.dataset_id(30) and event='approve' and actor_id=pg_temp.dataset_id(1) and snapshot is not null)
  and not exists(select from public.products where slug='unit-049'),
  'Approval needs no retail price, preserves review and resubmission snapshots and creates no catalogue product');
select pg_temp.check_dataset(not exists(select from public.orders o join public.order_items i on i.order_id=o.id where i.sku='UNIT-049')
  and not exists(select from public.vendor_orders where vendor_id=pg_temp.dataset_id(10)),
  'Approval creates no customer or vendor order');

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"a4900000-0000-4000-8000-000000000003","role":"authenticated","aal":"aal1"}';
select pg_temp.deny_dataset($$select public.vendor_dataset_history(pg_temp.dataset_id(30))$$,'42501');
select pg_temp.deny_dataset($$select public.admin_vendor_dataset_gallery(pg_temp.dataset_id(30))$$,'42501');
select pg_temp.check_dataset(not exists(select from storage.objects where name=pg_temp.dataset_id(2)::text||'/front.png'),
  'Foreign Vendor cannot read the original object');
rollback;
