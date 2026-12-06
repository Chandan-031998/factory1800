begin;
create extension if not exists pgtap with schema extensions;
select plan(15);

select lives_ok($$
  insert into auth.users(instance_id,id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
  values
  ('00000000-0000-0000-0000-000000000000','10000000-0000-0000-0000-000000000001','authenticated','authenticated','customer1@example.test','',now(),'{}','{}',now(),now()),
  ('00000000-0000-0000-0000-000000000000','10000000-0000-0000-0000-000000000002','authenticated','authenticated','customer2@example.test','',now(),'{}','{}',now(),now()),
  ('00000000-0000-0000-0000-000000000000','10000000-0000-0000-0000-000000000003','authenticated','authenticated','staff@example.test','',now(),'{}','{}',now(),now()),
  ('00000000-0000-0000-0000-000000000000','10000000-0000-0000-0000-000000000004','authenticated','authenticated','admin@example.test','',now(),'{}','{}',now(),now())
$$, 'RLS test users can be provisioned');

insert into public.user_roles(user_id,role_id)
select '10000000-0000-0000-0000-000000000003',id from public.roles where code='catalog_manager' on conflict do nothing;
insert into public.user_roles(user_id,role_id)
select '10000000-0000-0000-0000-000000000004',id from public.roles where code='administrator' on conflict do nothing;

set local role anon;
select ok((select count(*) > 0 from public.products), 'anonymous users can read published products');
select is((select count(*)::integer from public.profiles), 0, 'anonymous users cannot read profiles');
select throws_ok($$insert into public.products(category_id,name,slug) values(gen_random_uuid(),'Forbidden','forbidden')$$, '42501', null, 'anonymous users cannot create products');

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"10000000-0000-0000-0000-000000000001","role":"authenticated"}';
select is((select count(*)::integer from public.profiles), 1, 'customers can read only their own profile');
select lives_ok($$insert into public.addresses(user_id,recipient_name,line1,city,state,postal_code) values('10000000-0000-0000-0000-000000000001','Customer One','1 Test Road','Bengaluru','Karnataka','560001')$$, 'customers can add their own address');
select throws_ok($$insert into public.addresses(user_id,recipient_name,line1,city,state,postal_code) values('10000000-0000-0000-0000-000000000002','Customer Two','2 Test Road','Bengaluru','Karnataka','560002')$$, '42501', null, 'customers cannot add another user address');
select throws_ok($$update public.product_variants set selling_price_paise=1$$, '42501', null, 'customers cannot modify prices');
select throws_ok($$insert into public.orders(user_id,idempotency_key,subtotal_paise,total_paise,shipping_address) values('10000000-0000-0000-0000-000000000001','customer-direct-order',0,0,'{}')$$, '42501', null, 'customers cannot insert orders directly');

set local "request.jwt.claims" = '{"sub":"10000000-0000-0000-0000-000000000002","role":"authenticated"}';
select is((select count(*)::integer from public.addresses), 0, 'customers cannot read another customer address');

set local "request.jwt.claims" = '{"sub":"10000000-0000-0000-0000-000000000003","role":"authenticated"}';
select ok(public.has_permission('catalog.manage'), 'catalog staff permission resolves server-side');
select lives_ok($$update public.products set updated_at=now() where external_id='F18-001'$$, 'catalog staff can manage products');
select is((select count(*)::integer from public.orders), 0, 'catalog-only staff cannot read customer orders');

set local "request.jwt.claims" = '{"sub":"10000000-0000-0000-0000-000000000004","role":"authenticated"}';
select ok(public.is_administrator(), 'administrator role resolves server-side');
select ok((select count(*) >= 55 from public.products), 'administrators can read the complete catalogue');

select * from finish();
rollback;
