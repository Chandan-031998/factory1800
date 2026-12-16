-- Isolated Studio settings, customer price acceptance and pre-agreed supplier selection.
begin;

create function pg_temp.config_fixture(n int) returns uuid language sql immutable
as $$ select ('d4500000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid $$;
create function pg_temp.config_assert(ok boolean, description text) returns text language plpgsql
as $$ begin if ok is distinct from true then raise exception '%',description; end if; return 'ok - '||description; end $$;

insert into auth.users(id,email) select pg_temp.config_fixture(n),'fixed-'||n||'@example.test' from generate_series(1,3) n;
insert into public.roles(code,name) values('admin','Admin') on conflict(code) do nothing;
insert into public.user_roles(user_id,role_id) select pg_temp.config_fixture(1),id from public.roles where code='admin';
insert into public.categories(id,name,slug) values(pg_temp.config_fixture(10),'Fixed price fixture','fixed-price-fixture');
insert into public.customisation_categories(id,slug,label,catalogue_category_id)
  values(pg_temp.config_fixture(11),'fixed-studio-category','Fixture Studio',pg_temp.config_fixture(10));
insert into public.products(id,name,slug,category_id,status,published_at)
  values(pg_temp.config_fixture(12),'Fixed-price product','fixed-price-item',pg_temp.config_fixture(10),'published',now());
insert into public.product_customisation_settings(product_id,category_id,production_days,fixed_customer_price_paise)
  values(pg_temp.config_fixture(12),pg_temp.config_fixture(11),5,34900);
insert into public.customisation_requests(id,customer_id,reference,status,category_id,product_id,customisation_type,quantity,submitted_at,product_name,contact_name)
  values(pg_temp.config_fixture(20),pg_temp.config_fixture(2),'F18-CUS-999945','under_review',pg_temp.config_fixture(11),
    pg_temp.config_fixture(12),'existing',1,now(),'Fixed-price product','Fixture buyer');
insert into public.vendors(id,created_by_user_id,store_name,business_name,business_type,business_email,business_phone,status)
  values(pg_temp.config_fixture(30),pg_temp.config_fixture(3),'Fixture maker','Fixture maker','artisan','maker@example.test','1234567890','approved');
insert into public.vendor_users(vendor_id,user_id,role) values(pg_temp.config_fixture(30),pg_temp.config_fixture(3),'owner');
create temp table fixed_records(name text primary key,id uuid not null);
grant all on fixed_records to authenticated;

set local role authenticated;
select set_config('request.jwt.claims','{"sub":"d4500000-0000-4000-8000-000000000003","aal":"aal1"}',true);
select public.studio_capability_save(pg_temp.config_fixture(30),jsonb_build_object('profile','Fixture maker',
  'categories',jsonb_build_array(pg_temp.config_fixture(11)),'capabilities',jsonb_build_array('Tailoring'),
  'minimum_quantity',1,'production_days',5,'monthly_capacity',20,'available',true));

select set_config('request.jwt.claims','{"sub":"d4500000-0000-4000-8000-000000000001","aal":"aal2"}',true);
select pg_temp.config_assert((public.admin_studio_configured_price(pg_temp.config_fixture(20))->>'unit_price_paise')::integer=34900,
  'Admin reads the configured customer price') as result;
do $$ begin
  perform public.admin_send_studio_configured_price(pg_temp.config_fixture(20),10);
  raise exception 'Expected stale price rejection';
exception when sqlstate '22023' then null; end $$;
insert into fixed_records values('price',public.admin_send_studio_configured_price(pg_temp.config_fixture(20),34900));
select pg_temp.config_assert((select id=public.admin_send_studio_configured_price(pg_temp.config_fixture(20),34900) from fixed_records where name='price'),
  'Sending the configured price twice produces one price record') as result;
select public.studio_capability_review(pg_temp.config_fixture(30),true,'Verified fixture');
insert into fixed_records values('maker',(public.studio_assignment_action(pg_temp.config_fixture(20),'assign',
  jsonb_build_object('vendor_id',pg_temp.config_fixture(30),'deadline',current_date+7,'note','Fixture specifications')) ->>'id')::uuid);

select set_config('request.jwt.claims','{"sub":"d4500000-0000-4000-8000-000000000003","aal":"aal1"}',true);
select public.studio_assignment_action(pg_temp.config_fixture(20),'accept',jsonb_build_object('assignment_id',(select id from fixed_records where name='maker')));
select set_config('request.jwt.claims','{"sub":"d4500000-0000-4000-8000-000000000001","aal":"aal2"}',true);
select public.admin_select_studio_agreed_supplier(pg_temp.config_fixture(20),(select id from fixed_records where name='maker'),21000,5,'Fixture supply agreement');
select public.admin_select_studio_agreed_supplier(pg_temp.config_fixture(20),(select id from fixed_records where name='maker'),21000,5,'Fixture supply agreement');
reset role;
select pg_temp.config_assert((select count(*)=1 and bool_and(total_paise=21000) from public.customisation_vendor_quotations
  where assignment_id=(select id from fixed_records where name='maker')),
  'Accepted vendor can be selected at an agreed supply price without vendor bidding') as result;

set local role authenticated;
select set_config('request.jwt.claims','{"sub":"d4500000-0000-4000-8000-000000000002","aal":"aal1"}',true);
select public.customisation_workflow_action(pg_temp.config_fixture(20),'accept_quote',jsonb_build_object('id',(select id from fixed_records where name='price')));
reset role;
select pg_temp.config_assert((select pricing_basis='configured' and subtotal_paise=34900 and status='accepted' from public.customisation_quotations
  where id=(select id from fixed_records where name='price')),
  'Customer accepts the preserved price separately from supplier cost') as result;
select pg_temp.config_assert((select count(*) from public.notifications
  where user_id=pg_temp.config_fixture(1) and type='studio.quotation_accepted'
    and data->>'customisation_request_id'=pg_temp.config_fixture(20)::text)=1,
  'Configured quotation acceptance notifies the current admin role once') as result;
select pg_temp.config_assert(not exists (select from public.customisation_production_orders where request_id=pg_temp.config_fixture(20)),
  'Configured price acceptance still requires design approval and verified payment') as result;

set local role authenticated;
select set_config('request.jwt.claims','{"sub":"d4500000-0000-4000-8000-000000000003","aal":"aal1"}',true);
select pg_temp.config_assert((
  select assignment->>'status'='selected'
    and assignment->>'latest_quote_id'=assignment#>>'{quotes,0,id}'
    and assignment#>>'{quotes,0,items,manufacturing}'='21000'
    and assignment#>>'{quotes,0,items,material}'='0'
    and assignment#>>'{quotes,0,items,customisation}'='0'
    and assignment->'production'='null'::jsonb
  from jsonb_array_elements(public.studio_vendor_portal(pg_temp.config_fixture(30))->'assignments') assignment
  where assignment->>'id'=(select id::text from fixed_records where name='maker')),
  'Vendor sees the pre-agreed supply quote in version history before production release') as result;
reset role;

rollback;
