-- Run on a disposable database with the Seller baseline and 050. All fixtures roll back.
begin;

create function pg_temp.dataset_id(n integer) returns uuid language sql immutable
as $$ select ('a5000000-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid $$;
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

insert into auth.users(id) select pg_temp.dataset_id(n) from generate_series(1,4) n;
insert into public.roles(code,name) values('admin','Administrator') on conflict(code) do nothing;
insert into public.user_roles(user_id,role_id)
select pg_temp.dataset_id(1),id from public.roles where code='admin';
insert into public.vendors(id,created_by_user_id,store_name,business_name,business_type,business_email,business_phone,status,onboarding_completed)
values(pg_temp.dataset_id(10),pg_temp.dataset_id(2),'Dataset Supplier','Dataset Supplier','individual','dataset-050@example.test','1234567890','approved',true),
  (pg_temp.dataset_id(11),pg_temp.dataset_id(3),'Other Dataset Supplier','Other Dataset Supplier','individual','other-050@example.test','1234567890','approved',true);
insert into public.vendor_users(vendor_id,user_id,role)
values(pg_temp.dataset_id(10),pg_temp.dataset_id(2),'owner'),(pg_temp.dataset_id(11),pg_temp.dataset_id(3),'owner');
insert into public.vendor_addresses(vendor_id,address_type,address_line1,city,country,postal_code)
select pg_temp.dataset_id(10),kind,'Fixture road','Mysuru','IN','570001' from unnest(array['registered','pickup','return']) kind;
insert into public.vendor_bank_accounts(vendor_id,account_holder_name,bank_name,encrypted_account_number)
values(pg_temp.dataset_id(10),'Dataset Fixture','Fixture Bank','isolated-fixture');
insert into public.vendor_agreements(vendor_id,accepted_by,agreement_version)
values(pg_temp.dataset_id(10),pg_temp.dataset_id(2),'050-fixture');
insert into public.categories(id,name,slug) values(pg_temp.dataset_id(20),'Dataset Category','dataset-050-root');
insert into public.categories(id,name,slug,parent_id)
values(pg_temp.dataset_id(21),'Dataset Subcategory','dataset-050-sub',pg_temp.dataset_id(20));
insert into public.vendor_categories(vendor_id,category_id) values(pg_temp.dataset_id(10),pg_temp.dataset_id(21));
insert into public.vendor_products(id,vendor_id,name,sku,slug,category_id,available_quantity,vendor_price,primary_image_path)
values(pg_temp.dataset_id(30),pg_temp.dataset_id(10),'Dataset Jacket','UNIT-050','unit-050',pg_temp.dataset_id(21),6,125,null),
  (pg_temp.dataset_id(31),pg_temp.dataset_id(11),'Missing Originals','MISSING-050','missing-050',null,0,45,'old-primary.png');
insert into public.vendor_product_variants(id,product_id,sku,attribute_values,available_quantity,is_active)
values(pg_temp.dataset_id(35),pg_temp.dataset_id(30),'UNIT-050-L','{"size":"L","color":"Black"}',4,true);

insert into storage.buckets(id,name,public) values('isolated-050-docs','isolated-050-docs',false);
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('isolated-050-media','isolated-050-media',false,10485760,
  array['image/jpeg','image/png','image/webp','image/avif','video/mp4','video/webm']);
set local role authenticated;
set local "request.jwt.claims" = '{"sub":"a5000000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select public.admin_set_vendor_storage('isolated-050-docs','isolated-050-media');
set local "request.jwt.claims" = '{"sub":"a5000000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
insert into storage.objects(bucket_id,name,metadata)
select case when f.name='registration.pdf' then 'isolated-050-docs' else 'isolated-050-media' end,pg_temp.dataset_id(2)::text||'/'||f.name,f.metadata
from (values ('registration.pdf','{"mimetype":"application/pdf"}'::jsonb),
  ('front.png','{"mimetype":"image/png","width":400,"height":600,"size":1928}'::jsonb),
  ('back.png','{"mimetype":"image/png","size":2248}'::jsonb)) f(name,metadata);
reset role;
insert into public.vendor_documents(id,vendor_id,document_type,storage_path)
values(pg_temp.dataset_id(40),pg_temp.dataset_id(10),'registration_050',pg_temp.dataset_id(2)::text||'/registration.pdf');
set local role authenticated;
insert into public.vendor_product_media(id,product_id,storage_path,media_type,is_primary,display_order)
select pg_temp.dataset_id(f.id),pg_temp.dataset_id(30),pg_temp.dataset_id(2)::text||'/'||f.name,'image',f.id=41,f.id-41
from (values (41,'front.png'),(42,'back.png'),(43,'absent.png')) f(id,name);

-- Create a complete approved source using the real Phase 1 review path.
insert into storage.objects(bucket_id,name,metadata)
values('isolated-050-media',pg_temp.dataset_id(2)::text||'/absent.png','{"mimetype":"image/png"}');
set local "request.jwt.claims" = '{"sub":"a5000000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select public.admin_review_vendor_evidence_dated(pg_temp.dataset_id(10),pg_temp.dataset_id(40),'verify_document',null,null);
select public.admin_review_vendor_evidence_dated(pg_temp.dataset_id(10),pg_temp.dataset_id(21),'approve_category',null,null);
set local "request.jwt.claims" = '{"sub":"a5000000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
update public.vendor_products set approval_status='submitted' where id=pg_temp.dataset_id(30);
set local "request.jwt.claims" = '{"sub":"a5000000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select public.admin_review_vendor_dataset(pg_temp.dataset_id(30),'start','',array[]::text[],
  (public.admin_vendor_dataset_detail(pg_temp.dataset_id(30))#>>'{product,updated_at}')::timestamptz);
select public.admin_review_vendor_dataset(pg_temp.dataset_id(30),'approve','Verified originals and supply data',array[]::text[],
  (public.admin_vendor_dataset_detail(pg_temp.dataset_id(30))#>>'{product,updated_at}')::timestamptz);

reset role;
insert into public.vendor_addresses(vendor_id,address_type,address_line1,city,country,postal_code)
select pg_temp.dataset_id(11),kind,'Fixture road','Mysuru','IN','570001' from unnest(array['registered','pickup','return']) kind;
insert into public.vendor_bank_accounts(vendor_id,account_holder_name,bank_name,encrypted_account_number)
values(pg_temp.dataset_id(11),'Other Supplier','Fixture Bank','isolated-fixture');
insert into public.vendor_agreements(vendor_id,accepted_by,agreement_version)
values(pg_temp.dataset_id(11),pg_temp.dataset_id(3),'050-fixture');
insert into storage.objects(bucket_id,name,metadata)
values('isolated-050-docs',pg_temp.dataset_id(11)::text||'/registered.pdf','{"mimetype":"application/pdf"}');
insert into public.vendor_documents(vendor_id,document_type,storage_path,status,reviewed_at,reviewed_by)
values(pg_temp.dataset_id(11),'registration_050',pg_temp.dataset_id(11)::text||'/registered.pdf','verified',now(),pg_temp.dataset_id(1));
insert into public.vendor_categories(vendor_id,category_id) values(pg_temp.dataset_id(11),pg_temp.dataset_id(21));
update public.vendor_categories set approved_by=pg_temp.dataset_id(1),approved_at=now() where vendor_id=pg_temp.dataset_id(11);

insert into public.products(id,category_id,name,slug,status)
select pg_temp.dataset_id(n),pg_temp.dataset_id(21),'Curated fixture '||n,'curated-source-'||n,'draft'
from generate_series(50,53) n;
insert into public.product_variants(id,product_id,sku,title,selling_price_paise)
select pg_temp.dataset_id(n+10),pg_temp.dataset_id(n),'CATALOGUE-050-'||n,'Default',20000
from generate_series(50,53) n;

create temp table phase_ids(key text primary key,id uuid);
grant all on phase_ids to authenticated;
set local role authenticated;
select pg_temp.deny_dataset($$select public.admin_link_catalogue_source(pg_temp.dataset_id(50),pg_temp.dataset_id(30),
  (public.admin_catalogue_source_options(pg_temp.dataset_id(30))->>'event_id')::bigint,array[pg_temp.dataset_id(99)],null)$$,'22023');
select pg_temp.deny_dataset($$select public.admin_link_catalogue_source(pg_temp.dataset_id(50),pg_temp.dataset_id(31),
  (public.admin_catalogue_source_options(pg_temp.dataset_id(30))->>'event_id')::bigint,array[pg_temp.dataset_id(41)],null)$$,'22023');
insert into phase_ids values('source',public.admin_link_catalogue_source(pg_temp.dataset_id(50),pg_temp.dataset_id(30),
  (public.admin_catalogue_source_options(pg_temp.dataset_id(30))->>'event_id')::bigint,array[pg_temp.dataset_id(41)],null));
select pg_temp.deny_dataset($$select public.admin_link_catalogue_source(pg_temp.dataset_id(50),pg_temp.dataset_id(30),
  (public.admin_catalogue_source_options(pg_temp.dataset_id(30))->>'event_id')::bigint,array[pg_temp.dataset_id(42)],null)$$,'40001');
select public.admin_link_catalogue_source(pg_temp.dataset_id(50),pg_temp.dataset_id(30),
  (public.admin_catalogue_source_options(pg_temp.dataset_id(30))->>'event_id')::bigint,
  array[pg_temp.dataset_id(42)],(select id from phase_ids where key='source'),'Back view used for revised content');
select pg_temp.check_dataset(jsonb_array_length(public.admin_catalogue_sources(pg_temp.dataset_id(50)))=2
  and exists(select from jsonb_array_elements(public.admin_catalogue_sources(pg_temp.dataset_id(50))) s
    where s->>'ended_at' is not null and s #>> '{media_ids,0}'=pg_temp.dataset_id(41)::text),
  'Authorized provenance and revision preserve the previous selected originals');
reset role;
select pg_temp.check_dataset(exists(select from public.products where id=pg_temp.dataset_id(50) and status='draft')
  and not exists(select from public.product_images where product_id=pg_temp.dataset_id(50))
  and not exists(select from public.catalog_vendor_assignments where product_id=pg_temp.dataset_id(50)),
  'Linking leaves manual publication, images and commercial assignment independent');
update public.products set status='published',published_at=now() where id in (pg_temp.dataset_id(50),pg_temp.dataset_id(51),pg_temp.dataset_id(52),pg_temp.dataset_id(53));
insert into public.website_settings(key,value) values('cod_eligible','true') on conflict(key) do update set value=excluded.value;
insert into public.shipping_methods(code,name,charge_paise,is_active) values('phase-050','Fixture delivery',0,true);

set local role authenticated;
select public.admin_save_catalog_assignments(pg_temp.dataset_id(10),(select jsonb_agg(jsonb_build_object(
  'product_id',pg_temp.dataset_id(n),'supply_price_paise',8000+n,'preparation_days',2,'notes','Admin only','vendor_notes','Pack flat'))
  from generate_series(50,51) n));
select public.admin_save_catalog_assignments(pg_temp.dataset_id(11),(select jsonb_agg(jsonb_build_object(
  'product_id',pg_temp.dataset_id(n),'supply_price_paise',9000+n,'preparation_days',4))
  from generate_series(52,53) n));
insert into phase_ids select 'assignment',id from public.catalog_vendor_assignments where product_id=pg_temp.dataset_id(50) and ended_at is null;

set local "request.jwt.claims" = '{"sub":"a5000000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
select pg_temp.deny_dataset($$select public.admin_catalogue_sources(pg_temp.dataset_id(50))$$,'42501');
select pg_temp.deny_dataset($$select public.vendor_submission_inventory(pg_temp.dataset_id(11))$$,'42501');
select pg_temp.check_dataset(public.vendor_submission_inventory(pg_temp.dataset_id(10)) #>>'{rows,0,catalogue_links,0,assignment_state}'='awaiting_confirmation'
  and public.vendor_dataset_thumbnail_locations(pg_temp.dataset_id(10),array[pg_temp.dataset_id(41),pg_temp.dataset_id(99)])#>>'{0,bucket}'='isolated-050-media'
  and public.vendor_catalogue_assignment((select id from phase_ids where key='assignment'))->>'notes'='Pack flat'
  and public.vendor_catalogue_assignment((select id from phase_ids where key='assignment'))#>>'{originating_submission,id}'=pg_temp.dataset_id(30)::text,
  'Vendor reads own dataset, thumbnail, assignment terms and originating source');
select public.confirm_catalog_assignment(a.id,jsonb_build_array(jsonb_build_object('variant_id',v.id,'available',8)))
  from public.catalog_vendor_assignments a join public.product_variants v on v.product_id=a.product_id
  where a.vendor_id=pg_temp.dataset_id(10) and a.ended_at is null;
set local "request.jwt.claims" = '{"sub":"a5000000-0000-4000-8000-000000000003","role":"authenticated","aal":"aal1"}';
select pg_temp.deny_dataset($$select public.vendor_catalogue_assignment((select id from phase_ids where key='assignment'))$$,'42501');
select public.confirm_catalog_assignment(a.id,jsonb_build_array(jsonb_build_object('variant_id',v.id,'available',8)))
  from public.catalog_vendor_assignments a join public.product_variants v on v.product_id=a.product_id
  where a.vendor_id=pg_temp.dataset_id(11) and a.ended_at is null;

reset role;
-- Four checkout shapes reuse the existing order and reservation implementation.
do $$
declare basket uuid; placed uuid; n integer;
begin
  for n in 1..4 loop
    insert into public.carts(user_id) values(pg_temp.dataset_id(4)) returning id into basket;
    insert into public.cart_items(cart_id,variant_id,quantity)
    select basket,pg_temp.dataset_id(59+i),1 from generate_series(1,n) i;
    perform set_config('request.jwt.claims','{"sub":"a5000000-0000-4000-8000-000000000004","role":"authenticated","aal":"aal1"}',true);
    placed:=public.create_order('{"recipient_name":"Fixture","line1":"Fixture","city":"Fixture","state":"Fixture","postal_code":"570001","country_code":"IN"}',
      'phase2-checkout-'||n,p_delivery_method=>'phase-050');
    perform pg_temp.check_dataset(
      (select count(*) from public.vendor_orders where catalog_order_id=placed)=case when n<3 then 1 else 2 end
      and (select count(*) from public.vendor_order_items i join public.vendor_orders o on i.vendor_order_id=o.id where o.catalog_order_id=placed)=n,
      'Checkout allocates one to four lines to the correct number of suppliers');
    if n=4 then insert into phase_ids values('order',placed); end if;
  end loop;
end
$$;
select pg_temp.check_dataset((select count(*) from public.inventory where variant_id=pg_temp.dataset_id(60) and quantity_reserved=4)=1,
  'Checkout for one to four lines preserves the cumulative reservation');
insert into phase_ids
select 'vendor-work',id from public.vendor_orders
where catalog_order_id=(select id from phase_ids where key='order') and vendor_id=pg_temp.dataset_id(10);

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"a5000000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
select public.adjust_assigned_catalogue_stock((select id from phase_ids where key='assignment'),
  pg_temp.dataset_id(60),-1,4,'One unit damaged',pg_temp.dataset_id(80));
select pg_temp.check_dataset(public.adjust_assigned_catalogue_stock((select id from phase_ids where key='assignment'),
  pg_temp.dataset_id(60),-1,4,'One unit damaged',pg_temp.dataset_id(80))->>'available'='3',
  'An exact retry returns the saved result without another adjustment');
select pg_temp.deny_dataset($$select public.adjust_assigned_catalogue_stock((select id from phase_ids where key='assignment'),
  pg_temp.dataset_id(60),1,4,'Stale stock',pg_temp.dataset_id(81))$$,'40001');
select pg_temp.deny_dataset($$select public.adjust_assigned_catalogue_stock((select id from phase_ids where key='assignment'),
  pg_temp.dataset_id(60),-4,3,'Would use reserved stock',pg_temp.dataset_id(82))$$,'22023');
select pg_temp.check_dataset((select jsonb_array_length(f.items)=2
  from public.vendor_fulfilment_list((select id from phase_ids where key='vendor-work')) f),
  'Seller sees only the two lines allocated to their vendor through the fulfilment projection');

set local "request.jwt.claims" = '{"sub":"a5000000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select public.admin_adjust_vendor_inventory(pg_temp.dataset_id(30),1,'Counted one additional listing unit');
select public.admin_save_catalog_assignments(pg_temp.dataset_id(11),jsonb_build_array(jsonb_build_object(
  'product_id',pg_temp.dataset_id(50),'supply_price_paise',12000,'preparation_days',5,
  'expected_assignment_id',(select id from phase_ids where key='assignment'),'replacement_reason','New supplier approved')));
insert into phase_ids select 'replacement',id from public.catalog_vendor_assignments where product_id=pg_temp.dataset_id(50) and ended_at is null;
reset role;
select pg_temp.check_dataset((select count(*) from public.inventory_transactions where reference_id=(select id from phase_ids where key='assignment')
  and idempotency_key like 'assigned-stock:%')=1 and exists (select from public.inventory
  where variant_id=pg_temp.dataset_id(60) and quantity_reserved=4 and quantity_on_hand=4),
  'One immutable adjustment survives retry and replacement preserves existing reservations');
select pg_temp.check_dataset(exists(select from public.vendor_order_items i join public.vendor_orders o on o.id=i.vendor_order_id
  where o.catalog_order_id=(select id from phase_ids where key='order') and i.catalog_assignment_id=(select id from phase_ids where key='assignment')
    and i.supply_price_paise=8050) and not public.catalog_product_routable(pg_temp.dataset_id(50)),
  'Replacement leaves historical price unchanged and awaits confirmation before routing');

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"a5000000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
select pg_temp.deny_dataset($$select public.adjust_assigned_catalogue_stock((select id from phase_ids where key='assignment'),
  pg_temp.dataset_id(60),1,0,'Previous supplier attempt',pg_temp.dataset_id(83))$$,'42501');
select pg_temp.check_dataset(public.vendor_catalogue_assignment((select id from phase_ids where key='assignment'))->>'end_reason'='New supplier approved'
  and public.vendor_catalogue_assignment((select id from phase_ids where key='assignment'))->'variants'='[]'::jsonb
  and exists(select from public.vendor_notifications where vendor_id=pg_temp.dataset_id(10)
    and destination='/assigned-products/'||(select id from phase_ids where key='assignment'))
  and exists(select from public.vendor_notifications where vendor_id=pg_temp.dataset_id(10) and destination='/products/'||pg_temp.dataset_id(30)),
  'Previous supplier history and notifications are scoped and contain no current stock');
set local "request.jwt.claims" = '{"sub":"a5000000-0000-4000-8000-000000000003","role":"authenticated","aal":"aal1"}';
select pg_temp.check_dataset(public.vendor_catalogue_assignment((select id from phase_ids where key='replacement'))->'originating_submission'='null'::jsonb,
  'Replacement supplier cannot see the source vendor submission');
select pg_temp.deny_dataset($$select public.vendor_catalogue_assignment((select id from phase_ids where key='assignment'))$$,'42501');
set local "request.jwt.claims" = '{"sub":"a5000000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select public.admin_end_catalog_assignment((select id from phase_ids where key='replacement'),'Listing moved to internal stock');
select pg_temp.check_dataset((public.admin_catalog_assignment_state(array[pg_temp.dataset_id(50)])#>>'{0,end_reason}') is not null,
  'Admin can end an assignment with a recorded reason');
rollback;
