-- Disposable database only. All synthetic records roll back.
begin;

create function pg_temp.fixture(n integer) returns uuid language sql immutable
as $$ select ('a6000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid $$;
create function pg_temp.check_setting(pass boolean,label text) returns text language plpgsql as $$
begin if pass is distinct from true then raise exception '%',label; end if; return 'ok - '||label; end $$;
create function pg_temp.deny(statement text) returns void language plpgsql as $$
begin
  begin execute statement;
  exception when insufficient_privilege then return;
  end;
  raise exception 'Expected SQLSTATE 42501';
end
$$;
create function pg_temp.actor(n integer,aal text default 'aal1') returns text language sql as $$
  select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.fixture(n),'role','authenticated','aal',aal)::text,true)
$$;

insert into auth.users(id,email)
select pg_temp.fixture(n),'test-060-'||n||'@example.test' from generate_series(1,9) n;
insert into public.user_roles(user_id,role_id)
select pg_temp.fixture(n),r.id from public.roles r cross join (values (1),(2)) identities(n) where r.code='admin';
insert into public.vendors(id,created_by_user_id,business_name,store_name,status)
select pg_temp.fixture(10+n),pg_temp.fixture(n),'Settings business '||n,'Settings store '||n,status
from (values (2,'approved'),(4,'approved'),(5,'pending_verification'),(6,'rejected'),(7,'suspended'),(8,'under_review')) v(n,status);
insert into public.vendor_users(vendor_id,user_id,role)
select pg_temp.fixture(10+n),pg_temp.fixture(n),'owner' from generate_series(4,8) n;
insert into public.vendor_users(vendor_id,user_id,role)
values(pg_temp.fixture(12),pg_temp.fixture(2),'owner'),(pg_temp.fixture(12),pg_temp.fixture(3),'member');
insert into public.vendor_addresses(id,vendor_id,address_type,address_line1,city,country,postal_code)
select pg_temp.fixture(100+n),pg_temp.fixture(10+n),'pickup','Original road','Mysuru','IN','570001'
from generate_series(2,8) n where n<>3;
insert into public.vendor_bank_accounts(id,vendor_id,account_holder_name,bank_name,encrypted_account_number,
  masked_account_number,verification_document_path,status)
values(pg_temp.fixture(91),pg_temp.fixture(12),'Fixture holder','Fixture bank','ciphertext-sentinel','987654321234',
  'private-path-sentinel','verified'),
 (pg_temp.fixture(92),pg_temp.fixture(14),'Foreign holder','Other bank','foreign-ciphertext',null,null,'pending');

set local role authenticated;
select pg_temp.actor(2);
insert into public.vendor_addresses(id,vendor_id,address_type,address_line1,city,country,postal_code)
values(pg_temp.fixture(113),pg_temp.fixture(12),'registered','Registry Road','Mysuru','IN','570001'),
  (pg_temp.fixture(114),pg_temp.fixture(12),'return','Return Road','Mysuru','IN','570001');
select pg_temp.check_setting((select count(*) from public.vendor_addresses where vendor_id=pg_temp.fixture(12))=3,
  'Approved Vendor owner can add registered and return addresses to its existing pickup address');
with changed as (
  update public.vendors set business_name='Forbidden core change' where id=pg_temp.fixture(12) returning id
)
select pg_temp.check_setting(not exists(select from changed)
  and public.vendor_onboarding_status(pg_temp.fixture(12))->>'can_edit'='false',
  'Approved core profile continues to be read-only');

select pg_temp.actor(3);
with changed as (
  update public.vendor_addresses set contact_name='Fixture pickup contact',contact_number='1234567890',landmark='Warehouse gate'
  where id=pg_temp.fixture(102) and vendor_id=pg_temp.fixture(12) returning id
)
select pg_temp.check_setting(exists(select from changed)
  and (select count(*) from public.vendor_users)=1
  and exists(select from public.vendor_users where user_id=pg_temp.fixture(3) and role='member'),
  'An owning member can maintain the address by UUID and can only read its own membership');
select pg_temp.deny($$update public.vendor_users set role='owner' where vendor_id=pg_temp.fixture(12)$$);
select pg_temp.deny($$delete from public.vendor_users where vendor_id=pg_temp.fixture(12)$$);
select pg_temp.deny($$insert into public.vendor_users(vendor_id,user_id,role)
  values(pg_temp.fixture(12),pg_temp.fixture(9),'member')$$);
select pg_temp.deny($$update public.vendor_addresses set vendor_id=pg_temp.fixture(14) where id=pg_temp.fixture(102)$$);
select pg_temp.deny($$select * from public.vendor_save_bank_account(pg_temp.fixture(12),pg_temp.fixture(91),null,
  'Unauthorized member','Fixture bank','122333444')$$);
select pg_temp.deny($$select public.admin_vendor_profile(pg_temp.fixture(12))$$);
select pg_temp.check_setting(exists(select from public.vendor_bank_accounts_status(pg_temp.fixture(12)) b
  where b.masked_account_number='••••1234' and b.status='verified'
    and not (to_jsonb(b) ?| array['encrypted_account_number','verification_document_path'])),
  'The existing Seller bank status gives the owning member only masked details');
select pg_temp.deny($$select encrypted_account_number from public.vendor_bank_accounts$$);

select pg_temp.actor(4);
with changed as (
  update public.vendor_addresses set contact_name='Unauthorized contact' where id=pg_temp.fixture(102) returning id
)
select pg_temp.check_setting(not exists(select from changed)
  and not exists(select from public.vendor_addresses where id=pg_temp.fixture(102)),
  'Foreign Vendor cannot read or update the address');
select pg_temp.deny($$select * from public.vendor_bank_accounts_status(pg_temp.fixture(12))$$);

select pg_temp.actor(5);
with changed as (
  update public.vendor_addresses set contact_name='Pending contact' where id=pg_temp.fixture(105) returning id
)
select pg_temp.check_setting(exists(select from changed),'Pending applicant can maintain its address');
select pg_temp.actor(6);
with changed as (
  update public.vendor_addresses set contact_name='Rejected contact' where id=pg_temp.fixture(106) returning id
)
select pg_temp.check_setting(exists(select from changed),'Rejected applicant can correct its address');
select pg_temp.actor(7);
select pg_temp.deny($$update public.vendor_addresses set contact_name='Blocked' where id=pg_temp.fixture(107)$$);
select pg_temp.actor(8);
select pg_temp.deny($$delete from public.vendor_addresses where id=pg_temp.fixture(108)$$);
select pg_temp.check_setting(exists(select from public.vendor_addresses where id=pg_temp.fixture(108)),
  'Suspended and under-review address writes are denied while own read remains available');

select pg_temp.actor(1);
select pg_temp.deny($$select public.admin_vendor_profile(pg_temp.fixture(12))$$);
select pg_temp.actor(1,'aal2');
with profile as (select public.admin_vendor_profile(pg_temp.fixture(12)) data)
select pg_temp.check_setting(
  (data#>>'{bank_accounts,0,status}')='verified' and (data#>>'{bank_accounts,0,masked_account_number}')='••••1234'
  and data::text not like '%ciphertext-sentinel%' and data::text not like '%private-path-sentinel%'
  and not (data->'bank_accounts'->0 ?| array['encrypted_account_number','verification_document_path','ifsc_code','revision'])
  and jsonb_array_length(data->'memberships')=2 and (data#>>'{memberships,0,is_account_creator}')::boolean
  and (data#>>'{memberships,1,role}')='member'
  and not (data->'memberships'->0 ?| array['email','phone'])
  and (select array_agg(row->>'address_type' order by row->>'address_type') from jsonb_array_elements(data->'addresses') row)
    =array['pickup','registered','return']
  and exists(select from jsonb_array_elements(data->'addresses') row where row->>'address_type'='pickup'
     and row->>'contact_name'='Fixture pickup contact' and row->>'contact_number'='1234567890'),
  'Independent AAL2 Admin profile includes three operating addresses, contact details, bank mask/status and scoped membership')
from profile;
select pg_temp.check_setting(public.admin_vendor_profile(pg_temp.fixture(14))#>>'{bank_accounts,0,status}'='pending'
  and public.admin_vendor_profile(pg_temp.fixture(14))#>'{bank_accounts,0,masked_account_number}'='null',
  'A missing bank mask remains unknown while the stored status is displayed');

select pg_temp.actor(2,'aal2');
with profile as (select public.admin_vendor_profile(pg_temp.fixture(12)) data)
select pg_temp.check_setting(
  (data#>>'{account,store_name}')='Settings store 2' and data->'memberships'='null'
  and data#>'{bank_accounts,0,status}'='null' and data#>'{bank_accounts,0,masked_account_number}'='null',
  'A dual-role Admin cannot use the Admin projection to review its own bank verification or roster')
from profile;
select pg_temp.deny($$select public.admin_review_vendor(pg_temp.fixture(12),'suspend','Self-review attempt')$$);

select pg_temp.actor(2);
with removed as (
  delete from public.vendor_addresses where id=pg_temp.fixture(114) and vendor_id=pg_temp.fixture(12) returning id
)
select pg_temp.check_setting((select count(*) from removed)=1,'Approved owner can delete the intended address by UUID');
select pg_temp.check_setting((select count(*) from public.vendor_addresses where vendor_id=pg_temp.fixture(12))=2
  and exists(select from public.vendor_addresses where id=pg_temp.fixture(102)),
  'Targeted deletion leaves the registered and pickup addresses intact');

rollback;
