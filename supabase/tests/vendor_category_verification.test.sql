-- Run against a disposable database with Seller Central and migrations 023–028.
-- This file rolls all fixtures and its simulated passage of time back.
begin;

create function pg_temp.fixture_id(n integer) returns uuid language sql immutable
as $$ select ('a2800000-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid $$;

create function pg_temp.assert_category_check(pass boolean, message text) returns void language plpgsql
as $$ begin if pass is distinct from true then raise exception '%',message; end if; end $$;

create function pg_temp.expect_category_failure(statement text, expected_state text, message_part text default null)
returns void language plpgsql as $$
begin
  begin
    execute statement;
  exception when others then
    if sqlstate=expected_state and (message_part is null or position(message_part in sqlerrm)>0) then return; end if;
    raise;
  end;
  raise exception 'Expected failure with SQLSTATE %',expected_state;
end
$$;

select '1..7';

insert into auth.users(id)
select pg_temp.fixture_id(n) from generate_series(1,3) as n;
insert into public.roles(id,code,name) values(pg_temp.fixture_id(5),'admin','Admin') on conflict(code) do nothing;
insert into public.user_roles(user_id,role_id)
select pg_temp.fixture_id(1),id from public.roles where code='admin' on conflict do nothing;

insert into public.vendors(id,created_by_user_id,store_name,business_name,business_type,business_email,business_phone,status,onboarding_completed)
values(pg_temp.fixture_id(10),pg_temp.fixture_id(2),'Category Fixture Store','Category Fixture','individual','seller-028@example.test',
  '1234567890','approved',true),
 (pg_temp.fixture_id(11),pg_temp.fixture_id(3),'Other Fixture Store','Other Fixture','individual','other-028@example.test',
  '1234567890','draft',false);
insert into public.vendor_users(vendor_id,user_id,role) values
  (pg_temp.fixture_id(10),pg_temp.fixture_id(2),'owner'),(pg_temp.fixture_id(11),pg_temp.fixture_id(3),'owner');
insert into public.vendor_addresses(vendor_id,address_type,address_line1,city,country,postal_code)
select pg_temp.fixture_id(10),type,'Fixture address','Mysuru','IN','570001'
from unnest(array['registered','pickup','return']) as type;
insert into public.vendor_bank_accounts(vendor_id,account_holder_name,bank_name,encrypted_account_number)
values(pg_temp.fixture_id(10),'Fixture Owner','Fixture Bank','isolated-fixture-token');
insert into public.vendor_agreements(vendor_id,accepted_by,agreement_version)
values(pg_temp.fixture_id(10),pg_temp.fixture_id(2),'028-fixture');
insert into public.categories(id,name,slug,vendor_expiring_documents)
values(pg_temp.fixture_id(20),'Existing test category','existing-test-028','{}'),
  (pg_temp.fixture_id(21),'Certificate parent','certificate-parent-028',array['certificate_028']);
insert into public.categories(id,name,slug,parent_id)
values(pg_temp.fixture_id(22),'Additional certificate category','certificate-child-028',pg_temp.fixture_id(21));
insert into public.vendor_categories(vendor_id,category_id)
values (pg_temp.fixture_id(10),pg_temp.fixture_id(20)),(pg_temp.fixture_id(10),pg_temp.fixture_id(22));

insert into storage.buckets(id,name,public)
values ('isolated-028-documents','isolated-028-documents',false),('isolated-028-media','isolated-028-media',false);

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"a2800000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select public.admin_set_vendor_storage('isolated-028-documents','isolated-028-media');
set local "request.jwt.claims" = '{"sub":"a2800000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
insert into storage.objects(bucket_id,name,metadata)
values('isolated-028-documents',pg_temp.fixture_id(2)::text||'/registration.pdf','{"mimetype":"application/pdf"}');
reset role;
insert into public.vendor_documents(id,vendor_id,document_type,storage_path)
values(pg_temp.fixture_id(31),pg_temp.fixture_id(10),'business_registration_028',pg_temp.fixture_id(2)::text||'/registration.pdf');
set local role authenticated;
set local "request.jwt.claims" = '{"sub":"a2800000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select public.admin_review_vendor_evidence(pg_temp.fixture_id(10),pg_temp.fixture_id(31),'verify_document');
select public.admin_review_vendor_evidence(pg_temp.fixture_id(10),pg_temp.fixture_id(20),'approve_category');
select pg_temp.expect_category_failure(
  $$select public.admin_review_vendor_evidence(pg_temp.fixture_id(10),pg_temp.fixture_id(22),'approve_category')$$,
  '23514','Upload required document: certificate_028');
select pg_temp.assert_category_check((
  select (c->'documents'->0->>'state')='missing'
  from jsonb_array_elements(public.admin_vendor_category_verification(pg_temp.fixture_id(10))->'categories') c
  where c->>'id'=pg_temp.fixture_id(22)::text
),'Readiness reports the missing inherited certificate');
select 'ok 1 - Additional category approval blocks missing inherited evidence';

reset role;
select pg_temp.expect_category_failure(
  $$update public.vendor_categories set approved_at=now(),approved_by=pg_temp.fixture_id(1)
    where vendor_id=pg_temp.fixture_id(10) and category_id=pg_temp.fixture_id(22)$$,'23514','Upload required document');
set local role authenticated;
set local "request.jwt.claims" = '{"sub":"a2800000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal2"}';
select pg_temp.expect_category_failure(
  $$select public.admin_review_vendor_evidence(pg_temp.fixture_id(10),pg_temp.fixture_id(22),'approve_category')$$,'42501');
select pg_temp.expect_category_failure(
  $$update public.vendor_categories set approved_at=now(),approved_by=pg_temp.fixture_id(2)
    where vendor_id=pg_temp.fixture_id(10) and category_id=pg_temp.fixture_id(22)$$,'42501');
select 'ok 2 - Direct writes and unauthorised category approval are blocked';

set local "request.jwt.claims" = '{"sub":"a2800000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select public.admin_review_vendor_evidence_dated(pg_temp.fixture_id(10),pg_temp.fixture_id(22),'request_category_corrections','Upload the required certificate');
set local "request.jwt.claims" = '{"sub":"a2800000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
select pg_temp.assert_category_check((
  select vc.review_note='Upload the required certificate'
  from public.vendor_categories vc where vc.vendor_id=pg_temp.fixture_id(10) and vc.category_id=pg_temp.fixture_id(22)
),'Corrections instructions are visible to the vendor');
select pg_temp.assert_category_check((
  select count(*)=1 from public.vendor_notifications n where n.vendor_id=pg_temp.fixture_id(10) and n.body='Upload the required certificate'
),'Corrections sent a vendor notification');
select pg_temp.assert_category_check((
  select v.status='approved' from public.vendors v where v.id=pg_temp.fixture_id(10)
),'Category corrections did not reset the account');
select pg_temp.assert_category_check((
  select vc.approved_at is not null from public.vendor_categories vc
  where vc.vendor_id=pg_temp.fixture_id(10) and vc.category_id=pg_temp.fixture_id(20)
),'Existing approval survived corrections');
select 'ok 3 - Corrections notify the vendor and preserve an existing approved category';

select pg_temp.expect_category_failure(
  $$insert into storage.objects(bucket_id,name) values('isolated-028-documents',pg_temp.fixture_id(3)::text||'/forged.pdf')$$,'42501');
insert into storage.objects(bucket_id,name,metadata)
values('isolated-028-documents',pg_temp.fixture_id(2)::text||'/certificate.pdf','{"mimetype":"application/pdf"}');
select pg_temp.assert_category_check(exists(select from storage.objects where bucket_id='isolated-028-documents'
  and name=pg_temp.fixture_id(2)::text||'/certificate.pdf'),'Owner can access the new unregistered upload');
reset role;
insert into public.vendor_documents(id,vendor_id,document_type,storage_path)
values(pg_temp.fixture_id(30),pg_temp.fixture_id(10),'certificate_028',pg_temp.fixture_id(2)::text||'/certificate.pdf');
set local role authenticated;
select pg_temp.expect_category_failure(
  $$update public.vendor_documents set expires_on=current_date+10 where id=pg_temp.fixture_id(30)$$,'42501');
select pg_temp.assert_category_check((
  select count(*)=0 from storage.objects where bucket_id='isolated-028-documents' and name=pg_temp.fixture_id(2)::text||'/certificate.pdf'
),'Registered uploads are only accessible through the signer');
set local "request.jwt.claims" = '{"sub":"a2800000-0000-4000-8000-000000000003","role":"authenticated","aal":"aal1"}';
select pg_temp.assert_category_check((
  select count(*)=0 from storage.objects where bucket_id='isolated-028-documents'
),'Other vendor cannot read uploaded certificate');
select pg_temp.expect_category_failure(
  $$select public.vendor_documents_status(pg_temp.fixture_id(10))$$,'42501');
select pg_temp.expect_category_failure(
  $$select public.admin_vendor_document_location(pg_temp.fixture_id(30))$$,'42501');
select pg_temp.expect_category_failure(
  $$insert into storage.objects(bucket_id,name) values('isolated-028-media',pg_temp.fixture_id(3)::text||'/draft.jpg')$$,'42501');
set local "request.jwt.claims" = '{"sub":"a2800000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
insert into storage.objects(bucket_id,name) values('isolated-028-media',pg_temp.fixture_id(10)::text||'/draft.jpg');
set local role anon;
set local "request.jwt.claims" = '{}';
select pg_temp.assert_category_check(
  not public.vendor_private_storage_read_scope('isolated-028-documents',pg_temp.fixture_id(2)::text||'/certificate.pdf')
  and not public.vendor_private_storage_read_scope('isolated-028-media',pg_temp.fixture_id(10)::text||'/draft.jpg'),
  'An anonymous client has no access to private documents or draft media');
select 'ok 4 - Private uploads accept the owner and reject cross-vendor and anonymous access';

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"a2800000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select pg_temp.expect_category_failure(
  $$select public.admin_review_vendor_evidence(pg_temp.fixture_id(10),pg_temp.fixture_id(22),'approve_category')$$,
  '23514','Verify required document: certificate_028');
select pg_temp.expect_category_failure(
  $$select public.admin_review_vendor_evidence(pg_temp.fixture_id(10),pg_temp.fixture_id(30),'verify_document')$$,
  'P0001','Record the expiry date');
select pg_temp.expect_category_failure(
  $$select public.admin_review_vendor_evidence_dated(pg_temp.fixture_id(10),pg_temp.fixture_id(30),'verify_document',null,current_date-2)$$,
  'P0001','requires a current document');
set local role service_role;
select pg_temp.assert_category_check(exists(select from public.vendor_verification_document_signing_location(
  pg_temp.fixture_id(30),pg_temp.fixture_id(1),'aal2','admin') where bucket='isolated-028-documents'),
  'The signer can resolve a private evidence object on behalf of an independent MFA Admin');
set local role authenticated;
select 'ok 5 - Unverified files and missing or elapsed expiry dates block approval';

select public.admin_review_vendor_evidence_dated(pg_temp.fixture_id(10),pg_temp.fixture_id(30),'verify_document','Checked certificate',current_date+365);
select public.admin_review_vendor_evidence(pg_temp.fixture_id(10),pg_temp.fixture_id(22),'approve_category','Checked eligibility');
select pg_temp.assert_category_check((
  select c->>'approved_at' is not null and c->'documents'->0->>'state'='verified'
  from jsonb_array_elements(public.admin_vendor_category_verification(pg_temp.fixture_id(10))->'categories') c
  where c->>'id'=pg_temp.fixture_id(22)::text
),'A current verified certificate allows approval');
select 'ok 6 - Verified current evidence enables category approval through the compatible RPC';

reset role;
-- Simulate a formerly valid certificate reaching expiry, only in this isolated transaction.
alter table public.vendor_documents disable trigger enforce_vendor_document_verification;
update public.vendor_documents set expires_on=current_date-2 where id=pg_temp.fixture_id(30);
alter table public.vendor_documents enable trigger enforce_vendor_document_verification;
select pg_temp.assert_category_check((
  select c->>'approved_at' is not null and c->'documents'->0->>'state'='expired'
  from jsonb_array_elements(public.admin_vendor_category_verification(pg_temp.fixture_id(10))->'categories') c
  where c->>'id'=pg_temp.fixture_id(22)::text
),'Approval history persists while readiness shows expiry');

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"a2800000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
select pg_temp.expect_category_failure(
  $$insert into public.vendor_products(id,vendor_id,name,sku,slug,category_id,approval_status)
    values(pg_temp.fixture_id(40),pg_temp.fixture_id(10),'Expired test','expired-028','expired-028',pg_temp.fixture_id(22),'submitted')$$,
  '23514','Replace expired document: certificate_028');
select 'ok 7 - Expired evidence blocks product submission while preserving approval history';

rollback;
