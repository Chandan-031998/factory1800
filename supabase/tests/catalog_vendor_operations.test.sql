-- Run against an isolated instance with the Seller Central baseline and migrations through 048.
begin;

create function pg_temp.check_operation(ok boolean, description text)
returns text language plpgsql as $$
begin
  if ok is distinct from true then raise exception 'Failed: %',description; end if;
  return 'ok - '||description;
end
$$;

create function pg_temp.expect_denial(statement text, expected_state text, expected_message text default null)
returns void language plpgsql as $$
begin
  begin
    execute statement;
  exception when others then
    if sqlstate = expected_state and (expected_message is null or sqlerrm = expected_message) then return; end if;
    raise;
  end;
  raise exception 'Expected SQLSTATE %',expected_state;
end
$$;

insert into auth.users(id,email) values
 ('19000000-0000-4000-8000-000000000001','ops-admin@example.test'),
 ('19000000-0000-4000-8000-000000000002','ops-vendor-a@example.test'),
 ('19000000-0000-4000-8000-000000000003','ops-vendor-b@example.test'),
 ('19000000-0000-4000-8000-000000000004','ops-customer@example.test'),
 ('19000000-0000-4000-8000-000000000005','ops-customer-two@example.test');
insert into public.roles(code,name) values('admin','Administrator') on conflict(code) do nothing;
insert into public.user_roles(user_id,role_id)
  select '19000000-0000-4000-8000-000000000001',id from public.roles where code='admin'
  on conflict do nothing;
insert into public.categories(id,name,slug) values
 ('19200000-0000-4000-8000-000000000001','Ops test category','ops-test-category'),
 ('19200000-0000-4000-8000-000000000002','Ops restricted category','ops-restricted-category');
insert into public.vendors(id,created_by_user_id,business_name,store_name,status,onboarding_completed,business_type,business_email,business_phone) values
 ('19300000-0000-4000-8000-000000000001','19000000-0000-4000-8000-000000000002','Ops Vendor A','Ops Vendor A','approved',true,'artisan','a@example.test','1234567890'),
 ('19300000-0000-4000-8000-000000000002','19000000-0000-4000-8000-000000000003','Ops Vendor B','Ops Vendor B','approved',true,'artisan','b@example.test','1234567890');
insert into public.vendor_users(vendor_id,user_id,role) select id,created_by_user_id,'owner' from public.vendors where id::text like '19300000-%';
insert into public.vendor_addresses(vendor_id,address_type,address_line1,city,country,postal_code)
 select id,kind,'1 Fixture Road','Test city','IN','570001' from public.vendors cross join unnest(array['registered','pickup','return']) t(kind) where id::text like '19300000-%';
insert into public.vendor_bank_accounts(vendor_id,account_holder_name,bank_name,encrypted_account_number)
 select id,store_name,'Fixture bank','disposable fixture' from public.vendors where id::text like '19300000-%';
insert into public.vendor_agreements(vendor_id,agreement_version,accepted_by)
 select id,'fixture',created_by_user_id from public.vendors where id::text like '19300000-%';
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000001","aal":"aal2"}',true);
insert into storage.buckets(id,name,public) values('ops-isolated-vendor-docs','ops-isolated-vendor-docs',false);
insert into public.website_settings(key,value,is_public) values('vendor_document_bucket','"ops-isolated-vendor-docs"',false)
 on conflict(key) do update set value=excluded.value,is_public=false;
insert into storage.objects(bucket_id,name)
 select 'ops-isolated-vendor-docs',id||'/fixture-business.pdf' from public.vendors where id::text like '19300000-%';
insert into public.vendor_documents(vendor_id,document_type,storage_path,status,reviewed_at,reviewed_by)
 select id,'business',id||'/fixture-business.pdf','verified',now(),'19000000-0000-4000-8000-000000000001'
 from public.vendors where id::text like '19300000-%';
insert into public.vendor_categories(vendor_id,category_id)
 select id,'19200000-0000-4000-8000-000000000001' from public.vendors where id::text like '19300000-%';
update public.vendor_categories set approved_by='19000000-0000-4000-8000-000000000001',approved_at=now()
 where vendor_id::text like '19300000-%';
insert into public.products(id,category_id,name,slug,status,published_at)
 select ('19400000-0000-4000-8000-00000000000'||i)::uuid,
   (case when i=4 then '19200000-0000-4000-8000-000000000002' else '19200000-0000-4000-8000-000000000001' end)::uuid,
   'Ops Product '||i,'ops-product-'||i,'published',now() from generate_series(1,5) i;
insert into public.product_variants(id,product_id,sku,title,selling_price_paise)
 select ('19500000-0000-4000-8000-00000000000'||i)::uuid,('19400000-0000-4000-8000-00000000000'||i)::uuid,'OPS-'||i,'Default',20000 from generate_series(1,5) i;
insert into public.inventory(variant_id,quantity_on_hand)
 select id,10 from public.product_variants where id::text like '19500000-%' on conflict(variant_id) do update set quantity_on_hand=10;
insert into public.website_settings(key,value) values('cod_eligible','true') on conflict(key) do update set value=excluded.value;
insert into public.shipping_methods(code,name,charge_paise,is_active) values('ops-test','Fixture delivery',0,true) on conflict(code) do nothing;

set local role authenticated;
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000001","aal":"aal2"}',true);
select pg_temp.check_operation((select count(*)=0 from public.admin_catalog_vendor_choices(array['19400000-0000-4000-8000-000000000004'::uuid])), 'restricted category has no eligible vendor') as result;
select public.admin_save_catalog_assignments('19300000-0000-4000-8000-000000000001',
 '[{"product_id":"19400000-0000-4000-8000-000000000001","supply_price_paise":7000,"preparation_days":2},
   {"product_id":"19400000-0000-4000-8000-000000000002","supply_price_paise":8500,"preparation_days":4}]');
select public.admin_save_catalog_assignments('19300000-0000-4000-8000-000000000002',
 '[{"product_id":"19400000-0000-4000-8000-000000000003","supply_price_paise":9700,"preparation_days":3}]');
select pg_temp.check_operation((select count(*)=3 from public.catalog_vendor_assignments where product_id::text like '19400000-%'), 'single and multiple product assignment') as result;

select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000002","aal":"aal1"}',true);
select pg_temp.check_operation((select count(*)=2 from public.catalog_vendor_assignments where product_id::text like '19400000-%'),'assignments are isolated by vendor') as result;
select public.confirm_catalog_assignment(id,jsonb_build_array(jsonb_build_object('variant_id',
  ('19500000-0000-4000-8000-00000000000'||right(product_id::text,1))::uuid,'available',6)))
  from public.catalog_vendor_assignments where product_id::text like '19400000-%';
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000003","aal":"aal1"}',true);
select public.confirm_catalog_assignment(id,'[{"variant_id":"19500000-0000-4000-8000-000000000003","available":6}]')
  from public.catalog_vendor_assignments where product_id::text like '19400000-%';

reset role;
insert into public.carts(id,user_id) values
 ('19600000-0000-4000-8000-000000000001','19000000-0000-4000-8000-000000000004'),
 ('19600000-0000-4000-8000-000000000002','19000000-0000-4000-8000-000000000005');
insert into public.cart_items(cart_id,variant_id,quantity) values
 ('19600000-0000-4000-8000-000000000001','19500000-0000-4000-8000-000000000001',3),
 ('19600000-0000-4000-8000-000000000001','19500000-0000-4000-8000-000000000002',1),
 ('19600000-0000-4000-8000-000000000001','19500000-0000-4000-8000-000000000003',1),
 ('19600000-0000-4000-8000-000000000001','19500000-0000-4000-8000-000000000005',1),
 ('19600000-0000-4000-8000-000000000002','19500000-0000-4000-8000-000000000001',4);
create temp table ops_ids(key text primary key,id uuid not null);
grant all on ops_ids to authenticated;
grant select on ops_ids to service_role;
insert into ops_ids
 select case when product_id='19400000-0000-4000-8000-000000000001' then 'stock-a' else 'stock-b' end,id
 from public.catalog_vendor_assignments
 where product_id in ('19400000-0000-4000-8000-000000000001','19400000-0000-4000-8000-000000000003');
select pg_temp.check_operation(
  not has_function_privilege('anon','public.confirm_catalog_assignment(uuid,jsonb)','EXECUTE') and
  not has_function_privilege('authenticated','public.catalog_set_available_stock(uuid,integer,text)','EXECUTE'),
 'anonymous confirmation and direct vendor stock helper calls are denied') as result;
set local role authenticated;
select set_config('request.jwt.claims','{}',true);
select pg_temp.expect_denial($$select public.confirm_catalog_assignment(
 (select id from ops_ids where key='stock-a'),'[]')$$,'42501','Assignment unavailable');
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000002","aal":"aal1"}',true);
select pg_temp.expect_denial($$select public.confirm_catalog_assignment(
 (select id from ops_ids where key='stock-b'),'[{"variant_id":"19500000-0000-4000-8000-000000000003","available":0}]')$$,
 '42501','Assignment unavailable');
select pg_temp.expect_denial($$select public.confirm_catalog_assignment(
 (select id from ops_ids where key='stock-a'),'[{"variant_id":"19500000-0000-4000-8000-000000000003","available":0}]')$$,
 'P0001','Invalid assignment variant');
select pg_temp.expect_denial($$select public.confirm_catalog_assignment(
 (select id from ops_ids where key='stock-a'),'[{"variant_id":"19500000-0000-4000-8000-000000000001","available":1.5}]')$$,'22P02');
select pg_temp.expect_denial($$select public.confirm_catalog_assignment(
 (select id from ops_ids where key='stock-a'),'[{"variant_id":"19500000-0000-4000-8000-000000000001","available":10000001}]')$$,
 'P0001','Invalid available quantity');
reset role;
select pg_temp.check_operation((select count(*)=2 from public.inventory
  where variant_id in ('19500000-0000-4000-8000-000000000001','19500000-0000-4000-8000-000000000003')
    and quantity_on_hand=6 and quantity_reserved=0),
  'missing identity, foreign ownership and invalid quantities leave both vendors stock intact') as result;

set local role authenticated;
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000004","aal":"aal1"}',true);
insert into ops_ids values ('order',public.create_order(
  '{"recipient_name":"Fixture","line1":"Fixture","city":"Fixture","state":"Fixture","postal_code":"570001","country_code":"IN"}',
  'ops-key-first',p_delivery_method=>'ops-test'));
select pg_temp.check_operation((select id=public.create_order(
  '{"recipient_name":"Fixture","line1":"Fixture","city":"Fixture","state":"Fixture","postal_code":"570001","country_code":"IN"}',
  ' ops-key-first ',p_delivery_method=>'ops-test') from ops_ids where key='order'),'whitespace-normalized checkout retry') as result;
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000005","aal":"aal1"}',true);
do $$ begin
  perform public.create_order('{"recipient_name":"Fixture","line1":"Fixture","city":"Fixture","state":"Fixture","postal_code":"570001","country_code":"IN"}',
    'ops-key-oversell',p_delivery_method=>'ops-test');
  raise exception 'Expected oversell to be rejected';
exception when raise_exception then if sqlerrm<>'one_or_more_items_unavailable' then raise; end if; end $$;

reset role;
insert into ops_ids select case when vendor_id='19300000-0000-4000-8000-000000000001' then 'vendor-a' else 'vendor-b' end,id
  from public.vendor_orders where catalog_order_id=(select id from ops_ids where key='order');
select pg_temp.check_operation((select count(*)=2 from public.vendor_orders where catalog_order_id=(select id from ops_ids where key='order')),
 'one parent order creates exactly two vendor fulfilments') as result;
select pg_temp.check_operation((select count(*)=2 and sum(quantity)=4 and sum(vendor_earnings)=295 from public.vendor_order_items where vendor_order_id=(select id from ops_ids where key='vendor-a')),
 'same-vendor line grouping, quantities and supply snapshots') as result;
select pg_temp.check_operation((select quantity_reserved=3 and quantity_on_hand=6 from public.inventory where variant_id='19500000-0000-4000-8000-000000000001'),
 'stock reserved once') as result;

set local role authenticated;
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000002","aal":"aal1"}',true);
select pg_temp.check_operation((select count(*)=1 from public.vendor_orders where id in (select id from ops_ids where key like 'vendor-%')),
 'vendor order is isolated by vendor') as result;
do $$ begin
  perform public.catalog_vendor_status_change((select id from ops_ids where key='vendor-b'),'accepted');
  raise exception 'Expected cross-vendor transition to fail';
exception when insufficient_privilege then null; end $$;
savepoint vendor_stock_reservation_check;
select public.confirm_catalog_assignment(
  (select id from public.catalog_vendor_assignments where product_id='19400000-0000-4000-8000-000000000001' and ended_at is null),
  '[{"variant_id":"19500000-0000-4000-8000-000000000001","available":0}]');
reset role;
select pg_temp.check_operation((select quantity_reserved=3 and quantity_on_hand=3 from public.inventory
  where variant_id='19500000-0000-4000-8000-000000000001'),
  'vendor can zero saleable inventory without releasing reserved units') as result;
rollback to vendor_stock_reservation_check;

select public.catalog_vendor_status_change((select id from ops_ids where key='vendor-a'),'accepted');
select public.catalog_vendor_status_change((select id from ops_ids where key='vendor-a'),'processing');
select public.catalog_vendor_status_change((select id from ops_ids where key='vendor-a'),'ready_to_ship');
select public.catalog_vendor_status_change((select id from ops_ids where key='vendor-a'),'ready_to_ship');

select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000001","aal":"aal2"}',true);
select public.admin_catalog_vendor_logistics((select id from ops_ids where key='vendor-a'),'schedule',jsonb_build_object('scheduled_at',now()+interval '1 day','package_details','Two products, four units'));
select public.admin_catalog_vendor_logistics((select id from ops_ids where key='vendor-a'),'handover','{}');
select public.admin_catalog_vendor_logistics((select id from ops_ids where key='vendor-a'),'inspection',
  '{"result":"failed","condition":"Packaging damaged","rejection_reason":"Box damaged","replacement_instructions":"Replace box"}');
do $$ begin
  perform public.admin_catalog_vendor_logistics((select id from ops_ids where key='vendor-a'),'dispatch','{"courier":"Fixture","tracking_number":"TEST-1"}');
  raise exception 'Expected failed QC to block dispatch';
exception when raise_exception then if sqlerrm<>'Pass quality inspection and provide courier and tracking details' then raise; end if; end $$;
select public.admin_catalog_vendor_logistics((select id from ops_ids where key='vendor-a'),'inspection',
  '{"result":"passed","condition":"Good","product_verified":true,"quantity_verified":true,"variant_verified":true,"customization_verified":true,"packaging_verified":true}');
select public.admin_catalog_vendor_logistics((select id from ops_ids where key='vendor-a'),'dispatch',
  '{"courier":"Fixture","tracking_number":"TEST-1","tracking_url":"https://example.test/track"}');
select public.catalog_vendor_status_change((select id from ops_ids where key='vendor-a'),'delivered');

reset role;
select pg_temp.check_operation((select status='confirmed' from public.orders where id=(select id from ops_ids where key='order')),
 'one vendor delivery leaves the parent open') as result;
do $$ begin
  update public.orders set status='shipped' where id=(select id from ops_ids where key='order');
  raise exception 'Expected unfinished vendor to block parent shipping';
exception when raise_exception then if sqlerrm<>'All vendor fulfilments must dispatch before the parent order ships' then raise; end if; end $$;

set local role authenticated;
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000004","aal":"aal1"}',true);
select pg_temp.check_operation(jsonb_array_length(public.my_catalog_order_shipments((select id from ops_ids where key='order')))=1,
 'customer sees their dispatched parcel') as result;
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000005","aal":"aal1"}',true);
select pg_temp.check_operation(public.my_catalog_order_shipments((select id from ops_ids where key='order'))='[]'::jsonb,
 'customer cannot see another order’s parcels') as result;

select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000001","aal":"aal2"}',true);
select public.admin_save_catalog_assignments('19300000-0000-4000-8000-000000000002',
 jsonb_build_array(jsonb_build_object('product_id',product_id,'expected_assignment_id',id,'supply_price_paise',9900,'preparation_days',1)))
 from public.catalog_vendor_assignments where product_id='19400000-0000-4000-8000-000000000001' and ended_at is null;
reset role;
select pg_temp.check_operation((select supply_price_paise=7000 from public.vendor_order_items where vendor_order_id=(select id from ops_ids where key='vendor-a') and quantity=3),
 'reassignment preserves the confirmed vendor and price snapshot') as result;
select pg_temp.check_operation((select quantity_reserved=3 and quantity_on_hand=3 from public.inventory where variant_id='19500000-0000-4000-8000-000000000001'),
 'the replacement supplier must confirm stock') as result;


-- The second vendor completes independently before the parent ships.
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000003","aal":"aal1"}',true);
select public.catalog_vendor_status_change((select id from ops_ids where key='vendor-b'),'accepted');
select public.catalog_vendor_status_change((select id from ops_ids where key='vendor-b'),'processing');
select public.catalog_vendor_status_change((select id from ops_ids where key='vendor-b'),'ready_to_ship');
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000001","aal":"aal2"}',true);
select public.admin_catalog_vendor_logistics((select id from ops_ids where key='vendor-b'),'schedule',jsonb_build_object('scheduled_at',now()+interval '1 day','package_details','One product'));
select public.admin_catalog_vendor_logistics((select id from ops_ids where key='vendor-b'),'handover','{}');
select public.admin_catalog_vendor_logistics((select id from ops_ids where key='vendor-b'),'inspection',
  '{"result":"passed","condition":"Good","product_verified":true,"quantity_verified":true,"variant_verified":true,"customization_verified":true,"packaging_verified":true}');
select public.admin_catalog_vendor_logistics((select id from ops_ids where key='vendor-b'),'dispatch','{"courier":"Fixture","tracking_number":"TEST-2"}');
select public.catalog_vendor_status_change((select id from ops_ids where key='vendor-b'),'delivered');
select public.update_order_status((select id from ops_ids where key='order'),'processing');
select public.update_order_status((select id from ops_ids where key='order'),'packed');
select pg_temp.expect_denial(
  format('select public.update_order_status(%L::uuid,%L)',(select id from ops_ids where key='order'),'shipped'),
  'P0001','core_dispatch_evidence_required');
select public.upsert_shipment((select id from ops_ids where key='order'),'Fixture platform carrier',
  'TEST-PLATFORM',null,null,'shipped');
select public.update_order_status((select id from ops_ids where key='order'),'delivered');
select public.admin_record_catalog_cod_collection((select id from ops_ids where key='order'),'fixture-cod-1');
select public.admin_record_catalog_cod_collection((select id from ops_ids where key='order'),'fixture-cod-1');
select public.admin_save_catalog_order_expenses((select id from ops_ids where key='order'),'actual',
  '{"shipping":200,"marketing":100,"packaging":60,"processing":0,"internal_supply":400,"other":40}');
select pg_temp.check_operation((public.admin_catalog_contribution((now() at time zone 'Asia/Kolkata')::date,(now() at time zone 'Asia/Kolkata')::date,'actual')->>'contribution')::integer=80000,
 'contribution uses the captured supply price and the actual cost basis') as result;

reset role;
select pg_temp.check_operation((select count(*)=1 from public.payments where order_id=(select id from ops_ids where key='order')),
 'COD collection is idempotent') as result;
update public.vendor_orders set delivered_at=now()-interval '4 days' where catalog_order_id=(select id from ops_ids where key='order');
insert into public.website_settings(key,value) values('return_window_days','2') on conflict(key) do update set value=excluded.value;
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000001","aal":"aal2"}',true);
insert into ops_ids values ('settlement',public.admin_build_catalog_vendor_settlement(
  '19300000-0000-4000-8000-000000000001',(now() at time zone 'Asia/Kolkata')::date-4,(now() at time zone 'Asia/Kolkata')::date-4));
select pg_temp.check_operation((select id=public.admin_build_catalog_vendor_settlement(
  '19300000-0000-4000-8000-000000000001',(now() at time zone 'Asia/Kolkata')::date-4,(now() at time zone 'Asia/Kolkata')::date-4)
  from ops_ids where key='settlement'),'settlement retry returns the original statement') as result;
select public.admin_add_catalog_settlement_adjustment((select id from ops_ids where key='settlement'),'tax',-100,'Fixture approved tax adjustment','19900000-0000-4000-8000-000000000001');
select public.admin_add_catalog_settlement_adjustment((select id from ops_ids where key='settlement'),'tax',-100,'Fixture approved tax adjustment','19900000-0000-4000-8000-000000000001');
select pg_temp.check_operation((public.admin_catalog_settlement_statement((select id from ops_ids where key='settlement'))->>'payable')::numeric=294,
 'authorized adjustments apply once to agreed supply amounts') as result;
select public.admin_catalog_vendor_settlement_state((select id from ops_ids where key='settlement'),'processing');
select public.admin_catalog_vendor_settlement_state((select id from ops_ids where key='settlement'),'completed','TEST-BANK-01');

select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000004","aal":"aal1"}',true);
insert into ops_ids select 'return',(public.request_return((select id from ops_ids where key='order'),'return','Fixture return')).id;
select pg_temp.check_operation((select id=(public.request_return((select id from ops_ids where key='order'),'return','Fixture return retry')).id from ops_ids where key='return'),
 'customer return retry uses the open case') as result;
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000001","aal":"aal2"}',true);
select pg_temp.check_operation(jsonb_array_length(public.admin_catalog_return_cases((select id from ops_ids where key='return')))=3,
 'return creates vendor cases for delivered marketplace lines only') as result;
reset role;
insert into ops_ids
  select 'return-case-a',id from public.vendor_return_cases where catalog_return_request_id=(select id from ops_ids where key='return')
    and vendor_id='19300000-0000-4000-8000-000000000001' order by id limit 1;
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000003","aal":"aal1"}',true);
select pg_temp.expect_denial($$select public.catalog_vendor_return_response((select id from ops_ids where key='return-case-a'),'Another vendor')$$,
  '42501','Return case unavailable');
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000002","aal":"aal1"}',true);
select pg_temp.expect_denial($$select public.catalog_vendor_return_response((select id from ops_ids where key='return-case-a'),' ab ')$$,
  'P0001','Enter a response');
select pg_temp.expect_denial($$select public.catalog_vendor_return_response((select id from ops_ids where key='return-case-a'),repeat('a',2001))$$,
  'P0001','Enter a response');
select public.catalog_vendor_return_response((select id from ops_ids where key='return-case-a'),' abc ');
select public.catalog_vendor_return_response((select id from ops_ids where key='return-case-a'),repeat('a',2000));
select public.catalog_vendor_return_response((select id from ops_ids where key='return-case-a'),repeat('a',2000));
select pg_temp.check_operation((select status='vendor_review' and length(recommendation)=2000
  from public.vendor_return_cases where id=(select id from ops_ids where key='return-case-a')),
  'return response accepts trimmed 3 and 2000 characters and allows replacement') as result;
reset role;
select pg_temp.check_operation((select count(*)=2 from public.audit_logs where action='catalog.vendor_return_response'
  and record_id=(select id::text from ops_ids where key='return-case-a')),
  'identical return response retry adds no second audit record') as result;
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000001","aal":"aal2"}',true);
select public.review_return((select id from ops_ids where key='return'),'approved','Fixture approval');
select public.admin_catalog_return_pickup((select id from ops_ids where key='return'),'schedule','Fixture courier','REVERSE-1',now()+interval '1 day');
select public.admin_catalog_return_pickup((select id from ops_ids where key='return'),'picked_up');
select public.review_return((select id from ops_ids where key='return'),'received','Fixture item and quantity verified');
select public.admin_record_catalog_refund((select id from ops_ids where key='return'),1500,'FIXTURE-REFUND-1');
select public.admin_record_catalog_refund((select id from ops_ids where key='return'),1500,'FIXTURE-REFUND-1');
select public.review_return((select id from ops_ids where key='return'),'completed');
reset role;
select pg_temp.check_operation((select count(*)=1 from public.refunds where order_id=(select id from ops_ids where key='order')),
 'confirmed refund retry cannot over-refund') as result;
select pg_temp.check_operation((select reverse_tracking_reference='REVERSE-1' and reverse_picked_up_at is not null from public.return_requests where id=(select id from ops_ids where key='return')), 'reverse pickup records tracking and collection') as result;
select pg_temp.check_operation((select payable_amount=294 and status='completed' from public.vendor_settlements where id=(select id from ops_ids where key='settlement')),
 'customer refund does not rewrite an already paid vendor settlement') as result;

-- New confirmed availability routes future orders to the replacement vendor.
reset role;
update public.cart_items set quantity=1 where cart_id='19600000-0000-4000-8000-000000000002';
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000002","aal":"aal1"}',true);
select pg_temp.expect_denial($$select public.confirm_catalog_assignment(
 (select id from ops_ids where key='stock-a'),'[{"variant_id":"19500000-0000-4000-8000-000000000001","available":6}]')$$,
 '42501','Assignment unavailable');
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000003","aal":"aal1"}',true);
select public.confirm_catalog_assignment(id,'[{"variant_id":"19500000-0000-4000-8000-000000000001","available":5}]')
  from public.catalog_vendor_assignments where product_id='19400000-0000-4000-8000-000000000001' and ended_at is null;
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000005","aal":"aal1"}',true);
insert into ops_ids values ('replacement',public.create_order(
  '{"recipient_name":"Fixture","line1":"Fixture","city":"Fixture","state":"Fixture","postal_code":"570001","country_code":"IN"}',
  'ops-key-replacement',p_delivery_method=>'ops-test'));
reset role;
select pg_temp.check_operation((select count(*)=1 and bool_and(vendor_id='19300000-0000-4000-8000-000000000002') from public.vendor_orders
 where catalog_order_id=(select id from ops_ids where key='replacement')), 'single-item checkout routes to the new supplier') as result;
insert into public.carts(id,user_id) values ('19600000-0000-4000-8000-000000000003','19000000-0000-4000-8000-000000000005');
insert into public.cart_items(cart_id,variant_id,quantity) values
 ('19600000-0000-4000-8000-000000000003','19500000-0000-4000-8000-000000000001',1),
 ('19600000-0000-4000-8000-000000000003','19500000-0000-4000-8000-000000000003',1);
set local role authenticated;
insert into ops_ids values ('partial',public.create_order(
  '{"recipient_name":"Fixture","line1":"Fixture","city":"Fixture","state":"Fixture","postal_code":"570001","country_code":"IN"}',
  'ops-key-same-vendor',p_delivery_method=>'ops-test'));
reset role;
select pg_temp.check_operation((select count(*)=1 from public.vendor_orders where catalog_order_id=(select id from ops_ids where key='partial')),
 'two different products for the same vendor produce one fulfilment') as result;
insert into ops_ids select 'cancel-item',id from public.order_items
  where order_id=(select id from ops_ids where key='partial') and sku='OPS-3';
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000001","aal":"aal2"}',true);
select public.admin_cancel_catalog_order_line((select id from ops_ids where key='cancel-item'),'Fixture item cancellation');
select public.admin_cancel_catalog_order_line((select id from ops_ids where key='cancel-item'),'Fixture item cancellation retry');
reset role;
select pg_temp.check_operation((select o.total_paise=20000 and o.status='confirmed' from public.orders o where id=(select id from ops_ids where key='partial')),
 'partial cancellation updates only the affected line and COD total') as result;
select pg_temp.check_operation((select quantity_reserved=0 from public.inventory where variant_id='19500000-0000-4000-8000-000000000003'),
 'partial cancellation releases its reservation only once') as result;

-- This order is still awaiting acceptance. Move its open reservation to Vendor A as an audited exception.
set local role authenticated;
select public.admin_save_catalog_assignments('19300000-0000-4000-8000-000000000001',
  jsonb_build_array(jsonb_build_object('product_id',product_id,'expected_assignment_id',id,'supply_price_paise',10100,'preparation_days',2)))
  from public.catalog_vendor_assignments where product_id='19400000-0000-4000-8000-000000000001' and ended_at is null;
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000002","aal":"aal1"}',true);
select public.confirm_catalog_assignment(id,'[{"variant_id":"19500000-0000-4000-8000-000000000001","available":3}]')
  from public.catalog_vendor_assignments where product_id='19400000-0000-4000-8000-000000000001' and ended_at is null;
reset role;
insert into ops_ids select 'reassign-item',id from public.order_items where order_id=(select id from ops_ids where key='replacement');
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000001","aal":"aal2"}',true);
insert into ops_ids values('destination',public.admin_reassign_catalog_order_line((select id from ops_ids where key='reassign-item'),'Fixture authorized fulfilment exception'));
reset role;
select pg_temp.check_operation((select count(*)=1 and bool_and(i.supply_price_paise=10100 and w.vendor_id='19300000-0000-4000-8000-000000000001')
 from public.vendor_order_items i join public.vendor_orders w on w.id=i.vendor_order_id where i.catalog_order_item_id=(select id from ops_ids where key='reassign-item')),
 'operational reassignment moves only the selected item to a confirmed supplier') as result;
select pg_temp.check_operation((select count(*)=1 from public.audit_logs where action='catalog.order_line_reassigned' and
 old_data->>'supply_price_paise'='9900' and new_data->>'supply_price_paise'='10100'),
 'operational reassignment retains the previous vendor supply price in audit history') as result;

-- Exercise consolidated dispatch from two separately inspected pick-ups.
insert into public.carts(id,user_id) values ('19600000-0000-4000-8000-000000000004','19000000-0000-4000-8000-000000000005');
insert into public.cart_items(cart_id,variant_id,quantity) values
 ('19600000-0000-4000-8000-000000000004','19500000-0000-4000-8000-000000000001',1),
 ('19600000-0000-4000-8000-000000000004','19500000-0000-4000-8000-000000000003',1);
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000005","aal":"aal1"}',true);
insert into ops_ids values ('consolidated',public.create_order(
  '{"recipient_name":"Fixture","line1":"Fixture","city":"Fixture","state":"Fixture","postal_code":"570001","country_code":"IN"}',
  'ops-key-consolidated',p_delivery_method=>'ops-test'));
reset role;
insert into ops_ids select case when vendor_id='19300000-0000-4000-8000-000000000001' then 'parcel-a' else 'parcel-b' end,id
  from public.vendor_orders where catalog_order_id=(select id from ops_ids where key='consolidated');
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000001","aal":"aal2"}',true);
select public.catalog_vendor_status_change(id,'accepted') from ops_ids where key in ('parcel-a','parcel-b');
select public.catalog_vendor_status_change(id,'processing') from ops_ids where key in ('parcel-a','parcel-b');
select public.catalog_vendor_status_change(id,'ready_to_ship') from ops_ids where key in ('parcel-a','parcel-b');
select public.admin_catalog_vendor_logistics(id,'schedule',jsonb_build_object('scheduled_at',now()+interval '1 day','package_details','One product')) from ops_ids where key in ('parcel-a','parcel-b');
select public.admin_catalog_vendor_logistics(id,'handover','{}') from ops_ids where key in ('parcel-a','parcel-b');
select public.admin_catalog_vendor_logistics(id,'inspection',
  '{"result":"passed","condition":"Good","product_verified":true,"quantity_verified":true,"variant_verified":true,"customization_verified":true,"packaging_verified":true}')
  from ops_ids where key in ('parcel-a','parcel-b');
select public.admin_dispatch_consolidated_catalog_order((select id from ops_ids where key='consolidated'),
  array(select id from ops_ids where key in ('parcel-a','parcel-b')),'{"courier":"Fixture","tracking_number":"CONSOLIDATED-1"}');
reset role;
select pg_temp.check_operation((select count(*)=2 and bool_and(awb_number='CONSOLIDATED-1' and status='dispatched') from public.vendor_shipments
  where vendor_order_id in (select id from ops_ids where key in ('parcel-a','parcel-b'))),'consolidated dispatch validates both fulfilments and shares one tracking reference') as result;

insert into public.vendor_products(id,vendor_id,name,slug,sku,available_quantity)
values('19700000-0000-4000-8000-000000000001','19300000-0000-4000-8000-000000000001',
  'Seller stock fixture','seller-stock-fixture','SELLER-STOCK-1',4);
insert into ops_ids select 'active-assignment-a',id from public.catalog_vendor_assignments
  where vendor_id='19300000-0000-4000-8000-000000000001' and ended_at is null order by id limit 1;

set local role authenticated;
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000002","aal":"aal1"}',true);
select public.adjust_vendor_product_stock('19700000-0000-4000-8000-000000000001',-1,'Fixture correction');
select pg_temp.expect_denial($$select public.adjust_vendor_product_stock('19700000-0000-4000-8000-000000000001',-4,'Below zero')$$,
  'P0001','Stock cannot be negative');
select pg_temp.expect_denial($$select public.catalog_vendor_return_response((select id from ops_ids where key='return-case-a'),'After review')$$,
  'P0001','Return case has already been reviewed');
select pg_temp.check_operation(jsonb_array_length(public.catalog_assignment_products(
  array(select id from ops_ids where key='active-assignment-a')))=1,'approved owner can load assigned inventory') as result;
reset role;
select pg_temp.check_operation((select available_quantity=3 from public.vendor_products where id='19700000-0000-4000-8000-000000000001')
  and (select count(*)=1 from public.vendor_inventory_movements where product_id='19700000-0000-4000-8000-000000000001'),
  'seller listing adjustment is nonnegative and logged') as result;

insert into storage.objects(bucket_id,name,metadata) values
 ('return-attachments','19000000-0000-4000-8000-000000000001/fixture-supplier.pdf','{"mimetype":"application/pdf"}');
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000001","aal":"aal2"}',true);
select public.admin_record_catalog_vendor_invoice(
  (select id from ops_ids where key='parcel-a'),'SUPPLIER-FIXTURE',
  '19000000-0000-4000-8000-000000000001/fixture-supplier.pdf');
select set_config('request.jwt.claims','{"sub":"19000000-0000-4000-8000-000000000002","aal":"aal1"}',true);
select pg_temp.expect_denial($$select public.vendor_catalog_invoice_path(
  (select id from ops_ids where key='parcel-a'),'19000000-0000-4000-8000-000000000002')$$,'42501');
select pg_temp.check_operation(not exists (select from storage.objects where bucket_id='return-attachments'
  and name='19000000-0000-4000-8000-000000000001/fixture-supplier.pdf'),
  'seller cannot read archived PDF metadata directly through Storage RLS') as result;
reset role;
set local role service_role;
select pg_temp.check_operation(
  public.vendor_catalog_invoice_path((select id from ops_ids where key='parcel-a'),'19000000-0000-4000-8000-000000000002')
    ='19000000-0000-4000-8000-000000000001/fixture-supplier.pdf'
  and public.vendor_catalog_invoice_path((select id from ops_ids where key='parcel-a'),'19000000-0000-4000-8000-000000000003') is null
  and public.vendor_catalog_invoice_path((select id from ops_ids where key='parcel-a'),'19000000-0000-4000-8000-000000000001') is null
  and public.vendor_catalog_invoice_path((select id from ops_ids where key='parcel-a'),null) is null
  and public.vendor_catalog_invoice_path((select id from ops_ids where key='parcel-b'),'19000000-0000-4000-8000-000000000003') is null,
  'service resolves only an approved owning member linked to an archived invoice') as result;
reset role;

savepoint invoice_membership;
insert into public.vendor_users(vendor_id,user_id,role)
  values('19300000-0000-4000-8000-000000000001','19000000-0000-4000-8000-000000000004','member');
do $$
begin
  if public.vendor_catalog_invoice_path(
    (select id from ops_ids where key='parcel-a'),'19000000-0000-4000-8000-000000000004') is null then
    raise exception 'A non-owner approved member could not resolve its vendor invoice';
  end if;
end
$$;
rollback to invoice_membership;
select pg_temp.check_operation(public.vendor_catalog_invoice_path(
  (select id from ops_ids where key='parcel-a'),'19000000-0000-4000-8000-000000000004') is null,
  'invoice lookup requires current membership and accepts approved non-owner members') as result;

savepoint unavailable_invoice;
update storage.buckets set public=true where id='return-attachments';
do $$
begin
  if public.vendor_catalog_invoice_path(
    (select id from ops_ids where key='parcel-a'),'19000000-0000-4000-8000-000000000002') is not null then
    raise exception 'A public invoice bucket was accepted';
  end if;
end
$$;
rollback to unavailable_invoice;
update storage.objects set metadata='{"mimetype":"text/plain"}'
 where bucket_id='return-attachments' and name='19000000-0000-4000-8000-000000000001/fixture-supplier.pdf';
select pg_temp.check_operation(public.vendor_catalog_invoice_path(
  (select id from ops_ids where key='parcel-a'),'19000000-0000-4000-8000-000000000002') is null,
  'a public bucket or incorrect PDF metadata fails closed') as result;
delete from storage.objects where bucket_id='return-attachments'
 and name='19000000-0000-4000-8000-000000000001/fixture-supplier.pdf';
select pg_temp.check_operation(public.vendor_catalog_invoice_path(
  (select id from ops_ids where key='parcel-a'),'19000000-0000-4000-8000-000000000002') is null,
  'absent PDF fails closed') as result;
rollback to unavailable_invoice;

select pg_temp.check_operation(not has_function_privilege('anon','public.vendor_catalog_invoice_path(uuid,uuid)','EXECUTE')
  and has_column_privilege('authenticated','public.vendor_notifications','read_at','UPDATE')
  and not exists (select from pg_attribute where attrelid='public.vendor_notifications'::regclass
    and attnum>0 and not attisdropped and attname<>'read_at'
    and has_column_privilege('authenticated','public.vendor_notifications',attnum,'UPDATE')),
  'anonymous invoice lookup denied and read_at is the only writable notification column') as result;
insert into public.vendor_notifications(id,vendor_id,title,body,destination) values
 ('19710000-0000-4000-8000-000000000001','19300000-0000-4000-8000-000000000001','Own','Own fixture','/orders'),
 ('19710000-0000-4000-8000-000000000002','19300000-0000-4000-8000-000000000002','Foreign','Foreign fixture','/orders');
set local role authenticated;
with changed as (
  update public.vendor_notifications set read_at=now()
  where id in ('19710000-0000-4000-8000-000000000001','19710000-0000-4000-8000-000000000002') returning id
)
select pg_temp.check_operation(array_agg(id)=array['19710000-0000-4000-8000-000000000001'::uuid],
  'only own notification read state can be changed') as result from changed;
select pg_temp.check_operation(not exists (select from public.vendor_notifications
  where id='19710000-0000-4000-8000-000000000002'),'foreign notification is hidden') as result;
select pg_temp.expect_denial($$update public.vendor_notifications set title='Changed',body='Changed',destination='/returns'
  where id='19710000-0000-4000-8000-000000000001'$$,'42501');
reset role;

do $$
declare account_state text;
begin
  foreach account_state in array array['pending_verification','suspended','rejected']
  loop
    update public.vendors set status=account_state where id='19300000-0000-4000-8000-000000000001';
    execute 'set local role authenticated';
    perform pg_temp.check_operation(not exists(select from public.catalog_vendor_assignments
      where id=(select id from ops_ids where key='active-assignment-a'))
      and public.catalog_assignment_products(array(select id from ops_ids where key='active-assignment-a'))='[]'::jsonb,
      account_state||' vendor cannot read assignments through RLS or RPC');
    perform pg_temp.check_operation(not exists(select from public.vendor_orders where id=(select id from ops_ids where key='parcel-a'))
      and not exists(select from public.vendor_shipments where vendor_order_id=(select id from ops_ids where key='parcel-a'))
      and not exists(select from public.vendor_return_cases where id=(select id from ops_ids where key='return-case-a'))
      and not exists(select from public.vendor_settlements where id=(select id from ops_ids where key='settlement')),
      account_state||' vendor cannot read prior operational records');
    perform pg_temp.expect_denial($deny$select public.adjust_vendor_product_stock('19700000-0000-4000-8000-000000000001',1,'Unauthorized')$deny$,'42501');
    perform pg_temp.expect_denial($deny$select public.confirm_catalog_assignment((select id from ops_ids where key='active-assignment-a'),'[]')$deny$,'42501');
    perform pg_temp.expect_denial($deny$select public.catalog_vendor_status_change((select id from ops_ids where key='parcel-a'),'delivered')$deny$,'42501');
    perform pg_temp.expect_denial($deny$select public.catalog_vendor_return_response((select id from ops_ids where key='return-case-a'),'Unauthorized')$deny$,'42501');
    update public.vendor_products set available_quantity=99 where id='19700000-0000-4000-8000-000000000001';
    if found then raise exception 'Unapproved membership allowed direct seller stock mutation'; end if;
    perform pg_temp.expect_denial($deny$update public.vendor_orders set status='delivered' where id=(select id from ops_ids where key='parcel-a')$deny$,'42501');
    perform pg_temp.expect_denial($deny$update public.vendor_return_cases set recommendation='Direct mutation' where id=(select id from ops_ids where key='return-case-a')$deny$,'42501');
    perform pg_temp.check_operation(public.is_vendor_member('19300000-0000-4000-8000-000000000001'),
      account_state||' vendor retains membership for onboarding and support');
    perform pg_temp.check_operation(exists (select from public.vendor_notifications
      where id='19710000-0000-4000-8000-000000000001'),account_state||' vendor retains its own inbox');
    execute 'reset role';
    execute 'set local role service_role';
    perform pg_temp.check_operation(public.vendor_catalog_invoice_path(
      (select id from ops_ids where key='parcel-a'),'19000000-0000-4000-8000-000000000002') is null,
      account_state||' vendor cannot download a previously archived invoice');
    execute 'reset role';
  end loop;
end
$$;
select 'ok - pending, suspended and rejected sellers fail direct operational reads and writes' as result;

rollback;
