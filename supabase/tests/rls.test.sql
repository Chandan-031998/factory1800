begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(17);

select lives_ok($$
  insert into auth.users(id,email,raw_app_meta_data,raw_user_meta_data)
  values
  ('10000000-0000-0000-0000-000000000001','customer1@example.test','{}','{}'),
  ('10000000-0000-0000-0000-000000000002','customer2@example.test','{}','{}'),
  ('10000000-0000-0000-0000-000000000004','admin@example.test','{}','{}')
$$, 'RLS fixture users can be provisioned');

insert into public.user_roles(user_id,role_id)
select '10000000-0000-0000-0000-000000000004',id from public.roles where code='admin' on conflict do nothing;
insert into public.categories(id,name,slug)
values('10000000-0000-0000-0000-000000000010','RLS fixture category','rls-fixture-category');
insert into public.products(id,category_id,name,slug,status,published_at) values
  ('10000000-0000-0000-0000-000000000011','10000000-0000-0000-0000-000000000010','RLS public','rls-public','published',now()),
  ('10000000-0000-0000-0000-000000000012','10000000-0000-0000-0000-000000000010','RLS draft','rls-draft','draft',null);
insert into public.product_variants(id,product_id,sku,selling_price_paise)
values('10000000-0000-0000-0000-000000000013','10000000-0000-0000-0000-000000000011','RLS-FIXTURE-VARIANT',10000);
set local "request.jwt.claims" = '{"sub":"10000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal1"}';
insert into public.orders(id,user_id,idempotency_key,subtotal_paise,total_paise,shipping_address)
values('10000000-0000-0000-0000-000000000014','10000000-0000-0000-0000-000000000001','rls-order',10000,10000,'{}');

set local role anon;
select is((select count(*)::int from public.products where slug in ('rls-public','rls-draft')),1,'anonymous can read only the published fixture');
select is((select count(*)::int from public.profiles),0,'anonymous cannot read profiles');
select throws_ok($$insert into public.products(category_id,name,slug) values(gen_random_uuid(),'Forbidden','forbidden')$$,
  '42501',null,'anonymous cannot create products');

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"10000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal1"}';
select is((select count(*)::int from public.profiles),1,'customer can read only their profile');
select lives_ok($$insert into public.addresses(user_id,recipient_name,line1,city,state,postal_code)
  values('10000000-0000-0000-0000-000000000001','Customer One','1 Test Road','Bengaluru','Karnataka','560001')$$,
  'customer can add their own address');
select throws_ok($$insert into public.addresses(user_id,recipient_name,line1,city,state,postal_code)
  values('10000000-0000-0000-0000-000000000002','Customer Two','2 Test Road','Bengaluru','Karnataka','560002')$$,
  '42501',null,'customer cannot add another customer address');
with changed as (
  update public.product_variants set selling_price_paise=1 where sku='RLS-FIXTURE-VARIANT' returning id
)
select is((select count(*)::int from changed),0,'RLS prevents a customer from updating prices');
select throws_ok($$insert into public.orders(user_id,idempotency_key,subtotal_paise,total_paise,shipping_address)
  values('10000000-0000-0000-0000-000000000001','customer-direct-order',0,0,'{}')$$,
  '42501',null,'customer cannot insert orders directly');
select ok(exists(select from public.orders where idempotency_key='rls-order'),'customer can read their own order');
select ok(not public.has_permission('catalog.manage'),'customer has no catalogue management permission');

set local "request.jwt.claims" = '{"sub":"10000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal1"}';
select is((select count(*)::int from public.addresses),0,'customer cannot read another customer address');
select ok(not exists(select from public.orders where idempotency_key='rls-order'),'customer cannot read another customer order');

set local "request.jwt.claims" = '{"sub":"10000000-0000-0000-0000-000000000004","role":"authenticated","aal":"aal1"}';
select ok(public.is_administrator() and public.has_permission('catalog.manage'),'current Admin role resolves server-side');
select throws_ok($$select public.admin_vendor_queue_count()$$,'42501',null,'shared Vendor Admin queue requires MFA');

set local "request.jwt.claims" = '{"sub":"10000000-0000-0000-0000-000000000004","role":"authenticated","aal":"aal2"}';
select lives_ok($$select public.admin_vendor_queue_count()$$,'Admin AAL2 can read Vendor review queue');
with changed as (
  update public.products set name='Updated RLS draft' where slug='rls-draft' returning id
)
select is((select count(*)::int from changed),1,'Admin can manage a draft catalogue product');
select * from finish();
rollback;
