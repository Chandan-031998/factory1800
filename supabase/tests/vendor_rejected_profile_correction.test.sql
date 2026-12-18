-- Run only in a disposable Seller baseline with migrations through 059.
begin;

create function pg_temp.fixture(n integer) returns uuid language sql immutable
as $$ select ('a5900000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid $$;
create function pg_temp.check_correction(pass boolean, label text) returns text language plpgsql as $$
begin if pass is distinct from true then raise exception '%',label; end if; return 'ok - '||label; end $$;
create function pg_temp.deny(command text, expected text default '42501') returns void language plpgsql as $$
begin
  begin execute command;
  exception when others then if sqlstate=expected then return; end if; raise;
  end;
  raise exception 'Expected SQLSTATE %',expected;
end
$$;
create function pg_temp.actor(n integer, assurance text default 'aal1') returns text language sql as $$
  select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.fixture(n),'role','authenticated','aal',assurance)::text,true)
$$;

create temporary table responses(key text primary key,value jsonb not null);
grant select,insert on responses to authenticated;
grant select on responses to service_role;
create function pg_temp.response(label text) returns jsonb language sql as $$
  select value from responses where key=label
$$;

insert into auth.users(id,email)
select pg_temp.fixture(n),'test-059-'||n||'@example.test' from generate_series(1,6) n;
insert into public.user_roles(user_id,role_id) select pg_temp.fixture(1),id from public.roles where code='admin';
insert into public.vendors(id,created_by_user_id,business_name,store_name,status)
values(pg_temp.fixture(11),pg_temp.fixture(4),'Foreign Business','Foreign Store','rejected'),
  (pg_temp.fixture(12),pg_temp.fixture(5),'Suspended Business','Suspended Store','suspended'),
  (pg_temp.fixture(13),pg_temp.fixture(6),'Unlinked Business','Unlinked Store','rejected');
insert into public.vendor_users(vendor_id,user_id,role)
values(pg_temp.fixture(11),pg_temp.fixture(4),'owner'),(pg_temp.fixture(12),pg_temp.fixture(5),'owner');
insert into public.categories(id,name,slug,is_active,vendor_required_documents)
values(pg_temp.fixture(20),'Secure onboarding category','secure-onboarding-059',true,array['registration_059']);
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('isolated-059-docs','isolated-059-docs',false,10485760,array['application/pdf']);

set local role authenticated;
select pg_temp.actor(1,'aal2');
select public.admin_set_vendor_storage('isolated-059-docs',null);
select pg_temp.actor(2);
insert into public.vendors(id,business_name,store_name,business_type,business_email,business_phone)
values(pg_temp.fixture(10),'Original Business','Original Store','individual','onboarding-059@example.test','1234567890');
insert into public.vendor_users(vendor_id,user_id,role) values(pg_temp.fixture(10),pg_temp.fixture(2),'owner');
update public.vendors set onboarding_step=4 where id=pg_temp.fixture(10);
select pg_temp.check_correction(public.vendor_onboarding_status(pg_temp.fixture(10))->>'onboarding_step'='4'
  and (public.vendor_onboarding_status(pg_temp.fixture(10))->>'can_edit')::boolean,
  'Draft registration, first-owner bootstrap and profile updates still work');
select pg_temp.deny($$select public.vendor_submit_onboarding(pg_temp.fixture(10),
  (public.vendor_onboarding_status(pg_temp.fixture(10))->>'updated_at')::timestamptz,pg_temp.fixture(90))$$,'23514');
insert into public.vendor_categories(vendor_id,category_id) values(pg_temp.fixture(10),pg_temp.fixture(20));
insert into public.vendor_addresses(vendor_id,address_type,address_line1,city,country,postal_code)
select pg_temp.fixture(10),kind,'Fixture road','Mysuru','IN','570001' from unnest(array['registered','pickup','return']) kind;
insert into public.vendor_agreements(vendor_id,accepted_by,agreement_version)
values(pg_temp.fixture(10),pg_temp.fixture(2),'059-fixture');
reset role;
-- Seed trusted bank metadata without relying on a configured Vault in this workflow fixture.
insert into public.vendor_bank_accounts(vendor_id,account_holder_name,bank_name,encrypted_account_number)
values(pg_temp.fixture(10),'Fixture Owner','Fixture Bank','synthetic-ciphertext');
insert into public.vendor_users(vendor_id,user_id,role) values(pg_temp.fixture(10),pg_temp.fixture(3),'member');

set local role authenticated;
insert into storage.objects(bucket_id,name,metadata)
values('isolated-059-docs',pg_temp.fixture(2)::text||'/registration-original.pdf','{"mimetype":"application/pdf","size":1200}');
insert into responses values('original',public.vendor_register_document(pg_temp.fixture(10),'registration_059',
  pg_temp.fixture(2)::text||'/registration-original.pdf',pg_temp.fixture(91)));
select public.vendor_submit_onboarding(pg_temp.fixture(10),
  (public.vendor_onboarding_status(pg_temp.fixture(10))->>'updated_at')::timestamptz,pg_temp.fixture(92));
update public.vendors set business_description='Pending profile update' where id=pg_temp.fixture(10);
select pg_temp.check_correction((select business_description='Pending profile update' from public.vendors where id=pg_temp.fixture(10)),
  'Pending verification retains existing profile-edit access');

select pg_temp.actor(1,'aal2');
select public.admin_review_vendor(pg_temp.fixture(10),'start',null);
select public.admin_review_vendor_evidence_dated(pg_temp.fixture(10),
  (pg_temp.response('original')->>'id')::uuid,'reject_document','Original scan was unreadable',null);
select public.admin_review_vendor(pg_temp.fixture(10),'reject','Correct the business name and replace the unreadable scan.');

select pg_temp.actor(4);
with changed as (
  update public.vendors set business_name='Foreign attempted edit' where id=pg_temp.fixture(10) returning id
)
select pg_temp.check_correction(not exists(select from changed),'Foreign Vendor cannot edit the rejected application');
select pg_temp.deny($$select public.vendor_onboarding_status(pg_temp.fixture(10))$$);

select pg_temp.actor(6);
select pg_temp.check_correction(public.vendor_onboarding_status(pg_temp.fixture(13))->>'can_edit'='false',
  'Creator without membership can read rejected status but cannot edit');
select pg_temp.deny($$update public.vendors set business_name='Unlinked attempted edit' where id=pg_temp.fixture(13)$$);

select pg_temp.actor(5);
with changed as (
  update public.vendors set business_name='Suspended attempted edit' where id=pg_temp.fixture(12) returning id
)
select pg_temp.check_correction(not exists(select from changed)
  and public.vendor_onboarding_status(pg_temp.fixture(12))->>'can_edit'='false','Suspended Vendor cannot edit');

select pg_temp.actor(3);
select pg_temp.check_correction(public.vendor_onboarding_status(pg_temp.fixture(10))->>'can_edit'='true'
  and public.vendor_onboarding_status(pg_temp.fixture(10))->>'can_submit'='false',
  'An authorized member may correct the rejected profile; submission remains creator-only');
with changed as (
  update public.vendors set business_description='Updated by own member' where id=pg_temp.fixture(10) returning id
)
select pg_temp.check_correction(exists(select from changed),'An owning Vendor member can save a permitted profile field');
select pg_temp.deny($$select public.vendor_submit_onboarding(pg_temp.fixture(10),
  (public.vendor_onboarding_status(pg_temp.fixture(10))->>'updated_at')::timestamptz,pg_temp.fixture(93))$$);

select pg_temp.actor(2);
select pg_temp.deny($$update public.vendors set status='approved' where id=pg_temp.fixture(10)$$);
select pg_temp.deny($$update public.vendors set approved_at=now() where id=pg_temp.fixture(10)$$);
select pg_temp.deny($$update public.vendors set approved_by=pg_temp.fixture(2) where id=pg_temp.fixture(10)$$);
select pg_temp.deny($$update public.vendors set verification_remarks='Override' where id=pg_temp.fixture(10)$$);
select pg_temp.deny($$update public.vendors set reviewed_by=pg_temp.fixture(2) where id=pg_temp.fixture(10)$$);
select pg_temp.deny($$update public.vendors set onboarding_completed=true where id=pg_temp.fixture(10)$$);
select pg_temp.deny($$update public.vendors set created_by_user_id=pg_temp.fixture(3) where id=pg_temp.fixture(10)$$);
select pg_temp.deny($$select * from public.vendors where id=pg_temp.fixture(10)$$);
select pg_temp.deny($$select encrypted_account_number from public.vendor_bank_accounts$$);
select pg_temp.deny($$select storage_path from public.vendor_documents$$);
select pg_temp.deny($$select * from public.vendor_fulfilment_list()$$);

with changed as (
  update public.vendors set business_name='Corrected Business',store_name='Corrected Store',onboarding_step=7
  where id=pg_temp.fixture(10) returning business_name,status,onboarding_step,approved_at
)
select pg_temp.check_correction(exists(select from changed
  where business_name='Corrected Business' and status='rejected' and onboarding_step=7 and approved_at is null),
  'Rejected owner can edit only allowlisted profile columns while status and approval remain controlled');
select pg_temp.check_correction(public.vendor_onboarding_status(pg_temp.fixture(10))->>'remarks'=
  'Correct the business name and replace the unreadable scan.'
  and public.vendor_onboarding_status(pg_temp.fixture(10))->>'can_submit'='false',
  'Corrections retain the documented review reason and incomplete application blockers');
select pg_temp.deny($$select public.vendor_submit_onboarding(pg_temp.fixture(10),
  (public.vendor_onboarding_status(pg_temp.fixture(10))->>'updated_at')::timestamptz,pg_temp.fixture(94))$$,'23514');
insert into storage.objects(bucket_id,name,metadata)
values('isolated-059-docs',pg_temp.fixture(2)::text||'/registration-replacement.pdf','{"mimetype":"application/pdf","size":1300}');
insert into responses values('replacement',public.vendor_register_document(pg_temp.fixture(10),'registration_059',
  pg_temp.fixture(2)::text||'/registration-replacement.pdf',pg_temp.fixture(95),null,(pg_temp.response('original')->>'id')::uuid));
insert into responses values('ready',public.vendor_onboarding_status(pg_temp.fixture(10)));
select pg_temp.check_correction(pg_temp.response('ready')->>'can_submit'='true'
  and pg_temp.response('ready')->'submission_blockers'='[]',
  'Authoritative readiness clears after the replacement is registered');
select pg_temp.deny($$select public.vendor_submit_onboarding(pg_temp.fixture(10),
  (pg_temp.response('ready')->>'updated_at')::timestamptz-interval '1 second',pg_temp.fixture(96))$$,'40001');
insert into responses values('resubmitted',public.vendor_submit_onboarding(pg_temp.fixture(10),
  (pg_temp.response('ready')->>'updated_at')::timestamptz,pg_temp.fixture(97)));
select pg_temp.check_correction(pg_temp.response('resubmitted')->>'status'='pending_verification'
  and pg_temp.response('resubmitted')=public.vendor_submit_onboarding(pg_temp.fixture(10),
    (pg_temp.response('ready')->>'updated_at')::timestamptz,pg_temp.fixture(97)),
  'Rejected owner resubmits successfully and exact replay returns the saved result');
select pg_temp.deny($$select public.vendor_submit_onboarding(pg_temp.fixture(10),
  (pg_temp.response('ready')->>'updated_at')::timestamptz-interval '1 second',pg_temp.fixture(97))$$,'22023');
select pg_temp.deny($$select * from public.vendor_fulfilment_list()$$);

select pg_temp.actor(1,'aal1');
select pg_temp.deny($$select public.admin_vendor_list(review_queue=>true)$$);
select pg_temp.actor(1,'aal2');
insert into responses values('admin_profile',public.admin_vendor_profile(pg_temp.fixture(10)));
select pg_temp.check_correction(
  exists(select from jsonb_array_elements(public.admin_vendor_list(wanted_status=>'pending_verification',review_queue=>true)->'rows') r
    where r->>'id'=pg_temp.fixture(10)::text and r->>'business_name'='Corrected Business')
  and pg_temp.response('admin_profile')#>>'{account,store_name}'='Corrected Store'
  and exists(select from jsonb_array_elements(pg_temp.response('admin_profile')->'activity') a
    where a->>'action'='vendor.reject' and a->>'note'='Correct the business name and replace the unreadable scan.')
  and exists(select from jsonb_array_elements(pg_temp.response('admin_profile')->'activity') a
    where a->>'action'='vendor.onboarding_submitted')
  and exists(select from jsonb_array_elements(pg_temp.response('admin_profile')->'documents') d
    where d->>'id'=pg_temp.response('original')->>'id' and d->>'status'='rejected'
      and d->>'replaced_by'=pg_temp.response('replacement')->>'id')
  and exists(select from jsonb_array_elements(pg_temp.response('admin_profile')->'documents') d
    where d->>'id'=pg_temp.response('replacement')->>'id' and d->>'status'='pending' and (d->>'preview_available')::boolean),
  'Admin review queue and profile show the correction, retained rejection and available versioned evidence');

set local role service_role;
select pg_temp.check_correction(exists(select from public.vendor_verification_document_signing_location(
  (pg_temp.response('replacement')->>'id')::uuid,pg_temp.fixture(1),'aal2','admin') s where s.mime_type='application/pdf')
  and not exists(select from public.vendor_verification_document_signing_location(
    (pg_temp.response('replacement')->>'id')::uuid,pg_temp.fixture(1),'aal1','admin')),
  'Existing verification signer locator authorizes the replacement only for eligible Admin review');

set local role authenticated;
select public.admin_review_vendor(pg_temp.fixture(10),'start',null);
select pg_temp.deny($$select public.admin_review_vendor(pg_temp.fixture(10),'approve','Too early',true)$$,'P0001');
select public.admin_review_vendor_evidence_dated(pg_temp.fixture(10),(pg_temp.response('replacement')->>'id')::uuid,
  'verify_document','Replacement verified',null);
select public.admin_review_vendor_evidence_dated(pg_temp.fixture(10),pg_temp.fixture(20),'approve_category',null,null);
select public.admin_review_vendor(pg_temp.fixture(10),'approve','Verified the revised application',true);

select pg_temp.actor(2);
with changed as (
  update public.vendors set business_name='Approved attempted edit' where id=pg_temp.fixture(10) returning id
)
select pg_temp.check_correction(not exists(select from changed)
  and public.vendor_onboarding_status(pg_temp.fixture(10))->>'can_edit'='false'
  and public.vendor_operational_member(pg_temp.fixture(10))
  and (select count(*) from public.vendor_fulfilment_list())=0,
  'Approval restores operational access and keeps approved core profile fields read-only');

reset role;
select pg_temp.check_correction((select count(*) from public.audit_logs
  where table_name='vendors' and record_id=pg_temp.fixture(10)::text and action='vendor.onboarding_submitted')=2,
  'Initial submission and resubmission each wrote exactly one audit event');
rollback;
