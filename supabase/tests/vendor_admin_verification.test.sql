-- Run against an isolated copy with Seller Central tables and migrations 023–027.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public,extensions;
select plan(10);

insert into auth.users(id,aud,role,email,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values
  ('a1000000-0000-4000-8000-000000000001','authenticated','authenticated','vendor-rls-admin@example.test','{}','{}',now(),now()),
  ('a1000000-0000-4000-8000-000000000002','authenticated','authenticated','vendor-rls-owner@example.test','{}','{}',now(),now());

insert into public.user_roles(user_id,role_id)
select 'a1000000-0000-4000-8000-000000000001',id from public.roles where code='admin'
on conflict do nothing;

insert into public.vendors(id,created_by_user_id,store_name,business_name,status,onboarding_completed)
values ('a1000000-0000-4000-8000-000000000011','a1000000-0000-4000-8000-000000000002',
  'Isolated Vendor Test','Isolated Review Test','pending_verification',true);

insert into public.vendor_users(vendor_id,user_id,role)
values ('a1000000-0000-4000-8000-000000000011','a1000000-0000-4000-8000-000000000002','owner');

set local role anon;
select throws_ok($$select public.admin_vendor_queue_count()$$,'42501',null,'Anonymous users cannot open the review queue');

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"a1000000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal2"}';
select throws_ok($$select public.admin_vendor_queue_count()$$,'42501',null,'Seller MFA does not give admin access');
select throws_ok($$
  update public.vendors set approved_by='a1000000-0000-4000-8000-000000000002'
  where id='a1000000-0000-4000-8000-000000000011'
$$,'42501',null,'Sellers cannot set approval metadata');
select throws_ok($$
  insert into public.vendor_documents(vendor_id,document_type,status,storage_path)
  values ('a1000000-0000-4000-8000-000000000011','identity','verified','fixture/test.pdf')
$$,'42501',null,'Sellers cannot impersonate document review');

set local "request.jwt.claims" = '{"sub":"a1000000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal1"}';
select throws_ok($$select public.admin_vendor_queue_count()$$,'42501',null,'An administrator needs MFA');

set local "request.jwt.claims" = '{"sub":"a1000000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select lives_ok($$select public.admin_vendor_queue_count()$$,'An administrator can read the review queue');
select lives_ok($$
  select public.admin_review_vendor('a1000000-0000-4000-8000-000000000011','start',null)
$$,'An authorised administrator can start review');
select throws_like($$
  select public.admin_review_vendor('a1000000-0000-4000-8000-000000000011','approve','Test approval',true)
$$,'%Upload business verification documents%','Incomplete evidence blocks approval');
select lives_ok($$
  select public.admin_review_vendor('a1000000-0000-4000-8000-000000000011','corrections','Submit verification documents')
$$,'An administrator can request corrections');

set local "request.jwt.claims" = '{"sub":"a1000000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal2"}';
select is((select status from public.vendors where id='a1000000-0000-4000-8000-000000000011'),'draft','Seller sees the correction transition');

select * from finish();
rollback;
