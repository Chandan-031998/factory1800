-- Requires the Seller baseline and 052 on a disposable database. All fixtures roll back.
\if :{?expansion_race}
select pg_catalog.inet_server_addr() is null and left(:'HOST',1)='/' as local_socket \gset
\if :local_socket
\else
do $$ begin raise exception 'Run the race only on a disposable Unix-socket database'; end $$;
\quit
\endif
\endif
begin;

create function pg_temp.fixture(n integer) returns uuid language sql immutable
as $$ select ('a5200000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid $$;
create function pg_temp.check_phase4(pass boolean, label text) returns text language plpgsql
as $$ begin if pass is distinct from true then raise exception '%',label; end if; return 'ok - '||label; end $$;
create function pg_temp.deny_phase4(command text, expected text) returns void language plpgsql
as $$
begin
  begin execute command;
  exception when others then if sqlstate=expected then return; end if; raise;
  end;
  raise exception 'Expected denial %',expected;
end
$$;

create temp table responses(key text primary key,value jsonb);
grant all on responses to authenticated;
grant select on responses to service_role;
create function pg_temp.id(key text) returns uuid language sql
as $$ select (value->>'id')::uuid from responses where responses.key=id.key $$;
create function pg_temp.command(saved text,category integer,side text,operation text,revision integer,token integer,body jsonb default '{}')
returns jsonb language sql
as $$ select public.vendor_category_request_command(pg_temp.id(saved),pg_temp.fixture(10),pg_temp.fixture(category),side,operation,revision,pg_temp.fixture(token),body) $$;

insert into auth.users(id) select pg_temp.fixture(n) from generate_series(1,3) n;
insert into public.roles(code,name) values('admin','Administrator') on conflict(code) do nothing;
insert into public.user_roles(user_id,role_id) select pg_temp.fixture(1),id from public.roles where code='admin';
insert into public.vendors(id,created_by_user_id,store_name,business_name,business_type,business_email,business_phone,status)
values(pg_temp.fixture(10),pg_temp.fixture(2),'Expansion Store','Expansion Business','individual','expansion@example.test','1234567890','draft'),
  (pg_temp.fixture(11),pg_temp.fixture(3),'Other Store','Other Business','individual','other@example.test','1234567890','draft');
insert into public.vendor_users(vendor_id,user_id,role) values (pg_temp.fixture(10),pg_temp.fixture(2),'owner'),(pg_temp.fixture(11),pg_temp.fixture(3),'owner');
insert into public.categories(id,name,slug,is_active,vendor_expiring_documents)
values (pg_temp.fixture(20),'Sarees fixture','sarees-052',true,'{}'),
  (pg_temp.fixture(21),'Jewellery fixture','jewellery-052',true,array['certificate_052']),
  (pg_temp.fixture(23),'Watches fixture','watches-052',true,'{}'),
  (pg_temp.fixture(24),'Inactive fixture','inactive-052',false,'{}');
insert into public.categories(id,name,slug,parent_id) values
  (pg_temp.fixture(22),'Earrings fixture','earrings-052',pg_temp.fixture(21)),
  (pg_temp.fixture(25),'Inactive child fixture','inactive-child-052',pg_temp.fixture(24));
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values
  ('isolated-052-docs','isolated-052-docs',false,10485760,array['application/pdf','image/png','image/jpeg','image/webp']),
  ('isolated-052-media','isolated-052-media',false,10485760,array['image/png']);

set local role authenticated;
set local "request.jwt.claims"='{"sub":"a5200000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select public.admin_set_vendor_storage('isolated-052-docs','isolated-052-media');
set local "request.jwt.claims"='{"sub":"a5200000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
select pg_temp.check_phase4(not (public.vendor_onboarding_status(pg_temp.fixture(10))->>'can_submit')::boolean,'New draft reports genuine onboarding blockers');
select pg_temp.deny_phase4($$select public.vendor_submit_onboarding(pg_temp.fixture(10),(public.vendor_onboarding_status(pg_temp.fixture(10))->>'updated_at')::timestamptz,pg_temp.fixture(100))$$,'23514');
select pg_temp.deny_phase4($$select pg_temp.command('unset',22,'vendor','create',0,101)$$,'42501');
select pg_temp.check_phase4(true,'Incomplete drafts cannot submit or expand categories');

insert into public.vendor_categories(vendor_id,category_id) values(pg_temp.fixture(10),pg_temp.fixture(20));
reset role;
insert into public.vendor_addresses(vendor_id,address_type,address_line1,city,country,postal_code)
select pg_temp.fixture(10),kind,'Fixture road','Mysuru','IN','570001' from unnest(array['registered','pickup','return']) kind;
insert into public.vendor_bank_accounts(vendor_id,account_holder_name,bank_name,encrypted_account_number)
values(pg_temp.fixture(10),'Fixture Owner','Fixture Bank','private-bank-fixture');
insert into public.vendor_agreements(vendor_id,accepted_by,agreement_version) values(pg_temp.fixture(10),pg_temp.fixture(2),'052-fixture');
insert into public.products(id,category_id,name,slug,status)
values(pg_temp.fixture(50),pg_temp.fixture(22),'Curated earrings','curated-earrings-052','draft');
insert into public.product_variants(id,product_id,sku,title,selling_price_paise)
values(pg_temp.fixture(51),pg_temp.fixture(50),'CATALOGUE-052','Default',20000);

set local role authenticated;
insert into storage.objects(bucket_id,name,metadata)
values('isolated-052-docs',pg_temp.fixture(2)::text||'/registration.pdf','{"mimetype":"application/pdf","size":1800}');
select pg_temp.check_phase4(public.vendor_verification_storage(pg_temp.fixture(10))->>'prefix'=pg_temp.fixture(10)::text||'/'
  and (public.vendor_verification_storage(pg_temp.fixture(10))->>'max_bytes')::int=10485760,
  'Seller gets only the configured verification bucket and its own upload prefix');
insert into responses values('registration',public.vendor_register_document(pg_temp.fixture(10),'registration_052',pg_temp.fixture(2)::text||'/registration.pdf',pg_temp.fixture(102)));
insert into responses values('onboarding_snapshot',public.vendor_onboarding_status(pg_temp.fixture(10)));
insert into responses values('onboarding',public.vendor_submit_onboarding(pg_temp.fixture(10),
  (select (value->>'updated_at')::timestamptz from responses where key='onboarding_snapshot'),pg_temp.fixture(103)));
select pg_temp.check_phase4(
 (select value from responses where key='onboarding')=public.vendor_submit_onboarding(pg_temp.fixture(10),
   (select (value->>'updated_at')::timestamptz from responses where key='onboarding_snapshot'),pg_temp.fixture(103))
 and public.vendor_onboarding_status(pg_temp.fixture(10))::text not like '%private-bank-fixture%',
 'Owner submits through versioned onboarding with replay and masked banking');

set local "request.jwt.claims"='{"sub":"a5200000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal1"}';
select pg_temp.deny_phase4($$select public.admin_review_vendor(pg_temp.fixture(10),'start','',false)$$,'42501');
set local "request.jwt.claims"='{"sub":"a5200000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select public.admin_review_vendor(pg_temp.fixture(10),'start','',false);
select pg_temp.deny_phase4($$select public.admin_review_vendor(pg_temp.fixture(10),'approve','Incomplete',true)$$,'P0001');
select public.admin_review_vendor(pg_temp.fixture(10),'corrections','Clarify business address',false);
select pg_temp.check_phase4(true,'Admin MFA and evidence gates block incomplete account approval');

set local "request.jwt.claims"='{"sub":"a5200000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
select pg_temp.check_phase4(public.vendor_onboarding_status(pg_temp.fixture(10))->>'remarks'='Clarify business address','Owner sees corrections before resubmitting');
select public.vendor_submit_onboarding(pg_temp.fixture(10),(public.vendor_onboarding_status(pg_temp.fixture(10))->>'updated_at')::timestamptz,pg_temp.fixture(104));
set local "request.jwt.claims"='{"sub":"a5200000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select public.admin_review_vendor(pg_temp.fixture(10),'start','',false);
select public.admin_review_vendor_evidence_dated(pg_temp.fixture(10),pg_temp.id('registration'),'verify_document','Valid business file',null);
select public.admin_review_vendor_evidence_dated(pg_temp.fixture(10),pg_temp.fixture(20),'approve_category',null,null);
select public.admin_review_vendor(pg_temp.fixture(10),'approve','Business and bank evidence checked',true);
select pg_temp.check_phase4(not exists(select from jsonb_array_elements(public.commercial_quote_products(pg_temp.fixture(10),'admin','Curated earrings')) x
  where x->>'id'=pg_temp.fixture(50)::text),'Phase 3 hides a product outside approved categories');

set local "request.jwt.claims"='{"sub":"a5200000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
select pg_temp.deny_phase4($$insert into public.vendor_categories(vendor_id,category_id) values(pg_temp.fixture(10),pg_temp.fixture(22))$$,'42501');
select pg_temp.deny_phase4($$select pg_temp.command('unset',20,'vendor','create',0,105)$$,'P0001');
select pg_temp.deny_phase4($$select pg_temp.command('unset',25,'vendor','create',0,106)$$,'42501');
insert into responses values('earrings',pg_temp.command('unset',22,'vendor','create',0,107)),
  ('watches',pg_temp.command('unset',23,'vendor','create',0,108)),
  ('parent',pg_temp.command('unset',21,'vendor','create',0,109));
select pg_temp.deny_phase4($$select pg_temp.command('unset',22,'vendor','create',0,110)$$,'23505');
select pg_temp.check_phase4((public.vendor_category_request_list('vendor',pg_temp.fixture(10))->>'count')::int=3,
 'Approved vendor can open several exact categories, with no duplicate or inactive ancestry');
select pg_temp.check_phase4(exists(select from jsonb_array_elements(public.vendor_category_permissions(pg_temp.fixture(10))) x
  where x->>'id'=pg_temp.fixture(20)::text and (x->>'can_submit_products')::boolean)
  and not exists(select from jsonb_array_elements(public.vendor_category_permissions(pg_temp.fixture(10))) x
  where x->>'id'=pg_temp.fixture(22)::text and (x->>'can_submit_products')::boolean),
  'Existing exact category remains eligible while expansion is a draft');

insert into storage.objects(bucket_id,name,metadata)
values ('isolated-052-docs',pg_temp.fixture(2)::text||'/optional.png','{"mimetype":"image/png","size":2}'),
       ('isolated-052-docs',pg_temp.fixture(2)::text||'/invalid.bin','{"mimetype":"application/octet-stream","size":2}');
select pg_temp.deny_phase4($$select public.vendor_register_document(pg_temp.fixture(10),'optional',pg_temp.fixture(2)::text||'/invalid.bin',pg_temp.fixture(111),pg_temp.id('earrings'))$$,'P0001');
insert into responses values('optional',public.vendor_register_document(pg_temp.fixture(10),'optional_052',pg_temp.fixture(2)::text||'/optional.png',
  pg_temp.fixture(112),pg_temp.id('earrings')));
set local "request.jwt.claims"='{"sub":"a5200000-0000-4000-8000-000000000003","role":"authenticated","aal":"aal1"}';
select pg_temp.deny_phase4($$select public.vendor_category_request_detail(pg_temp.id('earrings'),'vendor')$$,'42501');
select pg_temp.deny_phase4($$select public.vendor_category_request_list('vendor',pg_temp.fixture(10))$$,'42501');
select pg_temp.deny_phase4($$select public.vendor_documents_status(pg_temp.fixture(10))$$,'42501');
select pg_temp.deny_phase4($$select public.vendor_document_location(pg_temp.fixture(10),pg_temp.id('optional'))$$,'42501');
select pg_temp.deny_phase4($$select public.vendor_onboarding_status(pg_temp.fixture(10))$$,'42501');
select pg_temp.check_phase4(true,'Vendor B cannot read Vendor A verification records or locate its private object');

set local "request.jwt.claims"='{"sub":"a5200000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select pg_temp.deny_phase4($$select public.vendor_category_request_detail(pg_temp.id('earrings'),'admin')$$,'42501');
set local role service_role;
select pg_temp.check_phase4(not exists(select from public.vendor_verification_document_signing_location(
  pg_temp.id('optional'),pg_temp.fixture(1),'aal2','admin')),'Signer keeps draft category evidence private from Admin');
set local role authenticated;
select pg_temp.check_phase4(not exists(select from jsonb_array_elements(public.admin_vendor_profile(pg_temp.fixture(10))->'documents') x
  where x->>'id'=pg_temp.id('optional')::text)
  and not (public.admin_vendor_category_verification(pg_temp.fixture(10))->'documents' ? pg_temp.id('optional')::text),
  'Private drafts and their uploads stay hidden from Admin surfaces');

set local "request.jwt.claims"='{"sub":"a5200000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
insert into responses values('original',pg_temp.command('earrings',22,'vendor','submit',0,113,'{"reason":"Extend our earring range","examples":"Silver studs"}'));
select pg_temp.check_phase4((select value from responses where key='original')=
  pg_temp.command('earrings',22,'vendor','submit',0,113,'{"reason":"Extend our earring range","examples":"Silver studs"}'),
 'Identical submission retry returns the committed result');
select pg_temp.deny_phase4($$select pg_temp.command('earrings',22,'vendor','submit',0,113,'{"reason":"Different payload"}')$$,'22023');
select pg_temp.deny_phase4($$update public.vendor_documents set storage_path=storage_path||'.pdf' where id=pg_temp.id('optional')$$,'42501');

set local "request.jwt.claims"='{"sub":"a5200000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal1"}';
select pg_temp.deny_phase4($$select pg_temp.command('earrings',22,'admin','start',1,114)$$,'42501');
set local "request.jwt.claims"='{"sub":"a5200000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select pg_temp.command('earrings',22,'admin','start',1,115);
select pg_temp.deny_phase4($$select pg_temp.command('earrings',22,'admin','approve',2,116)$$,'23514');
select pg_temp.check_phase4(public.vendor_category_request_detail(pg_temp.id('earrings'),'admin')#>>'{checklist,requirements,0,state}'='missing',
  'Inherited checklist blocks approval');
set local role service_role;
select pg_temp.check_phase4(exists(select from public.vendor_verification_document_signing_location(
  pg_temp.id('optional'),pg_temp.fixture(1),'aal2','admin') where bucket='isolated-052-docs'),
  'Submitted evidence can be signed for an independent MFA Admin');
set local role authenticated;
select pg_temp.command('earrings',22,'admin','corrections',2,117,'{"reason":"Provide the inherited certificate"}');

set local "request.jwt.claims"='{"sub":"a5200000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
insert into storage.objects(bucket_id,name,metadata)
values ('isolated-052-docs',pg_temp.fixture(2)::text||'/certificate.pdf','{"mimetype":"application/pdf","size":500}'),
       ('isolated-052-docs',pg_temp.fixture(2)::text||'/certificate-replacement.pdf','{"mimetype":"application/pdf","size":600}');
insert into responses values('certificate',public.vendor_register_document(pg_temp.fixture(10),'certificate_052',pg_temp.fixture(2)::text||'/certificate.pdf',
  pg_temp.fixture(118),pg_temp.id('earrings')));
select pg_temp.command('earrings',22,'vendor','submit',3,119,'{"reason":"Attach current certificate"}');
set local "request.jwt.claims"='{"sub":"a5200000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select pg_temp.command('earrings',22,'admin','start',4,120);
select pg_temp.deny_phase4($$select public.admin_review_vendor_evidence_dated(pg_temp.fixture(10),pg_temp.id('certificate'),'verify_document',null,null)$$,'P0001');
select pg_temp.deny_phase4($$select public.admin_review_vendor_evidence_dated(pg_temp.fixture(10),pg_temp.id('certificate'),'verify_document',null,current_date-2)$$,'P0001');
select public.admin_review_vendor_evidence_dated(pg_temp.fixture(10),pg_temp.id('certificate'),'verify_document','Certificate checked',current_date+30);
-- Simulate time passing while preserving the original review metadata.
reset role;
alter table public.vendor_documents disable trigger enforce_vendor_document_verification;
update public.vendor_documents set expires_on=current_date-2 where id=pg_temp.id('certificate');
alter table public.vendor_documents enable trigger enforce_vendor_document_verification;
set local role authenticated;
select pg_temp.deny_phase4($$select pg_temp.command('earrings',22,'admin','approve',5,121)$$,'23514');
select pg_temp.check_phase4(public.vendor_category_request_detail(pg_temp.id('earrings'),'admin')#>>'{checklist,requirements,0,state}'='expired',
  'Expired evidence blocks category approval even when previously verified');
select public.admin_review_vendor_evidence_dated(pg_temp.fixture(10),pg_temp.id('certificate'),'replace_document','Upload a renewed certificate',null);
select pg_temp.command('earrings',22,'admin','corrections',5,122,'{"reason":"Renew the expired certificate"}');
set local "request.jwt.claims"='{"sub":"a5200000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
insert into responses values('renewed',public.vendor_register_document(pg_temp.fixture(10),'certificate_052',pg_temp.fixture(2)::text||'/certificate-replacement.pdf',
  pg_temp.fixture(123),pg_temp.id('earrings'),pg_temp.id('certificate')));
select pg_temp.check_phase4((select value from responses where key='renewed')=
  public.vendor_register_document(pg_temp.fixture(10),'certificate_052',pg_temp.fixture(2)::text||'/certificate-replacement.pdf',
  pg_temp.fixture(123),pg_temp.id('earrings'),pg_temp.id('certificate')), 'Document registration retries preserve the replacement identity');
select pg_temp.command('earrings',22,'vendor','submit',6,124,jsonb_build_object('reason','Renewed certificate','document_ids',jsonb_build_array(pg_temp.id('renewed'))));

set local "request.jwt.claims"='{"sub":"a5200000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select public.admin_review_vendor_evidence_dated(pg_temp.fixture(10),pg_temp.id('renewed'),'verify_document','Replacement verified',current_date+30);
select pg_temp.check_phase4(not exists(select from public.vendor_categories where vendor_id=pg_temp.fixture(10) and category_id=pg_temp.fixture(22)
  and approved_at is not null), 'Document verification does not grant category eligibility');
select pg_temp.command('earrings',22,'admin','start',7,125);
insert into responses values('approval',pg_temp.command('earrings',22,'admin','approve',8,126,'{"reason":"Valid inherited evidence"}'));
select pg_temp.check_phase4((select value from responses where key='approval')=
  pg_temp.command('earrings',22,'admin','approve',8,126,'{"reason":"Valid inherited evidence"}'), 'Category decision retries return the same committed approval');
select pg_temp.deny_phase4($$select pg_temp.command('earrings',22,'admin','reject',8,127,'{"reason":"Stale concurrent review"}')$$,'40001');
select pg_temp.check_phase4(
  jsonb_array_length(public.vendor_category_request_detail(pg_temp.id('earrings'),'admin')->'versions')=3
  and (public.admin_vendor_documents(pg_temp.fixture(10))->'rows') @> jsonb_build_array(jsonb_build_object('id',pg_temp.id('certificate'),'replaced_by',pg_temp.id('renewed')))
  and public.vendor_category_request_detail(pg_temp.id('earrings'),'admin')#>>'{events,0,state}'='approved',
  'Admin sees preserved versions, replacement links and final decision history');
select pg_temp.check_phase4(exists(select from jsonb_array_elements(public.commercial_quote_products(pg_temp.fixture(10),'admin','Curated earrings')) x
  where x->>'id'=pg_temp.fixture(50)::text),'Approved category enables Phase 3 quotation product selection');
select public.admin_save_catalog_assignments(pg_temp.fixture(10),jsonb_build_array(jsonb_build_object(
  'product_id',pg_temp.fixture(50),'supply_price_paise',1500,'preparation_days',3,'customization_available',false)));
select pg_temp.check_phase4(exists(select from public.catalog_vendor_assignments where product_id=pg_temp.fixture(50) and vendor_id=pg_temp.fixture(10) and ended_at is null),
 'Approved category enables Phase 2 supply assignment');

set local "request.jwt.claims"='{"sub":"a5200000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
insert into public.vendor_products(id,vendor_id,name,sku,slug,category_id,available_quantity,vendor_price)
values(pg_temp.fixture(60),pg_temp.fixture(10),'Fixture earrings','EARRINGS-052','earrings-dataset-052',pg_temp.fixture(22),6,125);
insert into storage.objects(bucket_id,name,metadata)
values('isolated-052-media',pg_temp.fixture(2)::text||'/earrings.png','{"mimetype":"image/png","size":500}');
insert into public.vendor_product_media(product_id,storage_path,media_type,is_primary,display_order)
values(pg_temp.fixture(60),pg_temp.fixture(2)::text||'/earrings.png','image',true,0);
update public.vendor_products set approval_status='submitted' where id=pg_temp.fixture(60);
select pg_temp.check_phase4(exists(select from public.vendor_products where id=pg_temp.fixture(60) and approval_status='submitted'),
 'Approved category enables Phase 1 dataset submission');
select pg_temp.check_phase4((select count(*) from jsonb_array_elements(public.vendor_category_permissions(pg_temp.fixture(10))) x
  where (x->>'can_submit_products')::boolean)=2
  and exists(select from jsonb_array_elements(public.vendor_category_permissions(pg_temp.fixture(10))) x
    where x->>'id'=pg_temp.fixture(21)::text and not (x->>'can_submit_products')::boolean),
  'Approval grants the exact child without granting its parent or dropping the original category');
select pg_temp.command('watches',23,'vendor','submit',0,128,'{"reason":"New watches range"}');
set local "request.jwt.claims"='{"sub":"a5200000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select pg_temp.command('watches',23,'admin','start',1,129);
\if :{?expansion_race}
-- Separate sessions need the committed fixture. Use a dedicated disposable clone.
reset role;
create extension if not exists dblink with schema extensions;
select pg_temp.id('watches') as contest \gset
commit;
select extensions.dblink_connect('first_review',format('host=%s port=%s dbname=%s',:'HOST',:'PORT',current_database()));
select extensions.dblink_connect('second_review',format('host=%s port=%s dbname=%s application_name=phase4_second_review',:'HOST',:'PORT',current_database()));
select extensions.dblink_exec(session,'set role authenticated')
  from unnest(array['first_review','second_review']) session;
select extensions.dblink_exec(session,
  $$set "request.jwt.claims"='{"sub":"a5200000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}'$$)
  from unnest(array['first_review','second_review']) session;
select extensions.dblink_exec('first_review','begin');
select * from extensions.dblink('first_review',format(
 $$select public.vendor_category_request_command(%L,%L,%L,'admin','reject',2,%L,'{"reason":"Confirmed decision"}')$$,
 :'contest',pg_temp.fixture(10),pg_temp.fixture(23),pg_temp.fixture(140))) as result(value jsonb);
select extensions.dblink_send_query('second_review',format(
 $$select public.vendor_category_request_command(%L,%L,%L,'admin','approve',2,%L,'{"reason":"Stale decision"}')$$,
 :'contest',pg_temp.fixture(10),pg_temp.fixture(23),pg_temp.fixture(141)));
do $$
begin
  for attempt in 1..200 loop
    perform pg_stat_clear_snapshot();
    if exists(select from pg_stat_activity where application_name='phase4_second_review' and wait_event_type='Lock') then
      return;
    end if;
    perform pg_sleep(0.01);
  end loop;
  raise exception 'The competing review did not block on the in-flight decision';
end
$$;
select extensions.dblink_exec('first_review','commit');
select pg_temp.check_phase4(
  (select count(*) from extensions.dblink_get_result('second_review',false) as result(value jsonb))=0,
  'Concurrent losing review returns no result');
select pg_temp.check_phase4(extensions.dblink_error_message('second_review') like '%Request changed%'
  and (select count(*) from public.vendor_category_request_events where request_id=:'contest' and action in ('approve','reject'))=1
  and (select count(*) from public.vendor_notifications where vendor_id=pg_temp.fixture(10)
    and destination='/category-requests/'||:'contest' and title='Category request rejected')=1,
  'Two sessions serialize decisions and commit one decision and notification');
select extensions.dblink_disconnect('first_review');
select extensions.dblink_disconnect('second_review');
\quit
\endif

select pg_temp.command('watches',23,'admin','reject',2,130,'{"reason":"Business examples incomplete"}');
select pg_temp.deny_phase4($$select pg_temp.command('watches',23,'admin','approve',2,131)$$,'40001');
select pg_temp.check_phase4((public.vendor_category_request_list('admin',pg_temp.fixture(10),'history')->>'count')::int=2
  and (select count(*) from public.notifications where data->>'url'='/admin/vendors/categories/'||pg_temp.id('earrings'))=3,
  'Historical count and Admin submission notifications reflect committed requests once per submission');
set local "request.jwt.claims"='{"sub":"a5200000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
insert into responses values('reapplied',pg_temp.command('watches',23,'vendor','reapply',3,132));
select pg_temp.check_phase4(pg_temp.id('reapplied')<>pg_temp.id('watches') and
  public.vendor_category_request_detail(pg_temp.id('reapplied'),'vendor')->>'previous_request'=pg_temp.id('watches')::text and
  public.vendor_category_request_detail(pg_temp.id('watches'),'vendor')#>>'{events,0,reason}'='Business examples incomplete',
  'Rejected application remains immutable and reapplication creates a linked draft');
select pg_temp.check_phase4(
  (select count(*) from public.vendor_notifications where vendor_id=pg_temp.fixture(10) and destination='/category-requests/'||pg_temp.id('earrings') and title='Category request approved')=1
  and exists(select from public.vendor_notifications where vendor_id=pg_temp.fixture(10)
    and destination='/documents?document='||pg_temp.id('certificate') and title='Replacement document requested')
  and exists(select from public.vendor_notifications where vendor_id=pg_temp.fixture(10) and destination='/onboarding' and title='Vendor account approved'),
  'Vendor inbox targets stable category, document and account routes without duplicate approval notifications');

set local "request.jwt.claims"='{"sub":"a5200000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select public.admin_review_vendor(pg_temp.fixture(10),'suspend','Review account access',false);
set local "request.jwt.claims"='{"sub":"a5200000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
select pg_temp.deny_phase4($$select pg_temp.command('reapplied',23,'vendor','submit',0,133,'{"reason":"Should fail"}')$$,'42501');
select pg_temp.check_phase4(public.vendor_onboarding_status(pg_temp.fixture(10))->>'status'='suspended'
 and public.vendor_category_request_detail(pg_temp.id('reapplied'),'vendor')->'allowed_actions'='[]'::jsonb,
 'Suspension blocks expansion safely while retaining account details');
set local role service_role;
select pg_temp.check_phase4(exists(select from public.vendor_verification_document_signing_location(
  pg_temp.id('renewed'),pg_temp.fixture(2),'aal1','vendor') where bucket='isolated-052-docs'),
  'Suspension retains authorized private evidence access through the signer');
set local role authenticated;
set local "request.jwt.claims"='{"sub":"a5200000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select public.admin_review_vendor(pg_temp.fixture(10),'reactivate','Account evidence reviewed',false);
select pg_temp.check_phase4((public.vendor_category_request_list('admin',pg_temp.fixture(10),'approved')->>'count')::int=1,
 'Reactivation preserves previously granted category access and history');

rollback;
