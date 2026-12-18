-- Run with psql -X -v ON_ERROR_STOP=1 over a Unix socket against a disposable
-- database with the Seller baseline and migrations through 047. Drop it after the
-- test. Fixtures must commit before the independent dblink sessions can see them.
\if :{?HOST}
\else
  do $$ begin raise exception 'Pass an explicit local Unix socket directory with psql -h'; end $$;
  \quit
\endif
select pg_catalog.inet_server_addr() is null and left(:'HOST', 1) = '/' as local_socket \gset
\if :local_socket
\else
  do $$ begin raise exception 'Run on a disposable database over a local Unix socket'; end $$;
  \quit
\endif

create extension if not exists dblink with schema extensions;
set search_path = public, extensions;

begin;
insert into auth.users(id,email) values
 ('19800000-0000-4000-8000-000000000001','stock-vendor@example.test'),
 ('19800000-0000-4000-8000-000000000002','stock-buyer-a@example.test'),
 ('19800000-0000-4000-8000-000000000003','stock-buyer-b@example.test'),
 ('19800000-0000-4000-8000-000000000004','stock-reviewer@example.test');
insert into public.roles(code,name) values('admin','Administrator') on conflict(code) do nothing;
insert into public.user_roles(user_id,role_id)
 select '19800000-0000-4000-8000-000000000004',id from public.roles where code='admin';
insert into public.categories(id,name,slug)
 values('19810000-0000-4000-8000-000000000001','Stock race category','stock-race-category');
insert into public.vendors(id,created_by_user_id,business_name,store_name,status,onboarding_completed,business_type,business_email,business_phone)
 values('19820000-0000-4000-8000-000000000001','19800000-0000-4000-8000-000000000001',
        'Stock Fixture','Stock Fixture','approved',true,'artisan','stock-vendor@example.test','1234567890');
insert into public.vendor_users(vendor_id,user_id,role)
 values('19820000-0000-4000-8000-000000000001','19800000-0000-4000-8000-000000000001','owner');
insert into public.vendor_addresses(vendor_id,address_type,address_line1,city,country,postal_code)
 select '19820000-0000-4000-8000-000000000001',kind,'1 Fixture Road','Test city','IN','570001'
 from unnest(array['registered','pickup','return']) as t(kind);
insert into public.vendor_bank_accounts(vendor_id,account_holder_name,bank_name,encrypted_account_number)
 values('19820000-0000-4000-8000-000000000001','Fixture','Fixture bank','disposable fixture');
insert into public.vendor_agreements(vendor_id,agreement_version,accepted_by)
 values('19820000-0000-4000-8000-000000000001','fixture','19800000-0000-4000-8000-000000000001');
select set_config('request.jwt.claims','{"sub":"19800000-0000-4000-8000-000000000004","aal":"aal2"}',true);
insert into storage.buckets(id,name,public) values('ops-isolated-vendor-docs','ops-isolated-vendor-docs',false);
insert into public.website_settings(key,value,is_public) values
 ('vendor_document_bucket','"ops-isolated-vendor-docs"',false),('cod_eligible','true',false)
 on conflict(key) do update set value=excluded.value,is_public=excluded.is_public;
insert into storage.objects(bucket_id,name)
 values('ops-isolated-vendor-docs','19820000-0000-4000-8000-000000000001/fixture-business.pdf');
insert into public.vendor_documents(vendor_id,document_type,storage_path,status,reviewed_at,reviewed_by)
 values('19820000-0000-4000-8000-000000000001','business','19820000-0000-4000-8000-000000000001/fixture-business.pdf',
        'verified',now(),'19800000-0000-4000-8000-000000000004');
insert into public.vendor_categories(vendor_id,category_id)
 values('19820000-0000-4000-8000-000000000001','19810000-0000-4000-8000-000000000001');
update public.vendor_categories set approved_by='19800000-0000-4000-8000-000000000004',approved_at=now()
 where vendor_id='19820000-0000-4000-8000-000000000001' and category_id='19810000-0000-4000-8000-000000000001';
insert into public.products(id,category_id,name,slug,status,published_at)
 values('19830000-0000-4000-8000-000000000001','19810000-0000-4000-8000-000000000001','Stock Fixture','stock-race-fixture','published',now());
insert into public.product_variants(id,product_id,sku,title,selling_price_paise)
 values('19840000-0000-4000-8000-000000000001','19830000-0000-4000-8000-000000000001','STOCK-RACE','Default',20000);
insert into public.shipping_methods(code,name,charge_paise,is_active) values('stock-race','Fixture delivery',0,true);
insert into public.carts(id,user_id) values
 ('19850000-0000-4000-8000-000000000001','19800000-0000-4000-8000-000000000002'),
 ('19850000-0000-4000-8000-000000000002','19800000-0000-4000-8000-000000000003');
insert into public.cart_items(cart_id,variant_id,quantity) values
 ('19850000-0000-4000-8000-000000000001','19840000-0000-4000-8000-000000000001',3),
 ('19850000-0000-4000-8000-000000000002','19840000-0000-4000-8000-000000000001',4);
insert into public.catalog_vendor_assignments(id,product_id,vendor_id,supply_price_paise,preparation_days)
 values('19860000-0000-4000-8000-000000000001','19830000-0000-4000-8000-000000000001',
        '19820000-0000-4000-8000-000000000001',7000,2);
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"19800000-0000-4000-8000-000000000001","aal":"aal1"}',true);
select public.confirm_catalog_assignment('19860000-0000-4000-8000-000000000001',
 '[{"variant_id":"19840000-0000-4000-8000-000000000001","available":6}]');
commit;

select dblink_connect('buyer',format('host=%L port=%L dbname=%L user=%L', :'HOST', :'PORT', :'DBNAME', :'USER'));
select dblink_connect('vendor',format('host=%L port=%L dbname=%L user=%L', :'HOST', :'PORT', :'DBNAME', :'USER'));

create function pg_temp.begin_as(connection text, user_id uuid) returns integer language plpgsql as $$
declare backend integer;
begin
  perform dblink_exec(connection,'begin; set local role authenticated; set local statement_timeout = ''15s''');
  perform dblink_exec(connection,format('set local request.jwt.claims = %L',
    jsonb_build_object('sub',user_id,'aal','aal1')));
  select pid into strict backend from dblink(connection,'select pg_backend_pid()') as remote(pid integer);
  return backend;
end
$$;

create function pg_temp.expect_blocked(waiter integer, blocker integer) returns void language plpgsql as $$
declare deadline timestamptz := clock_timestamp() + interval '5 seconds';
begin
  while not blocker = any(pg_blocking_pids(waiter)) loop
    if clock_timestamp() >= deadline then raise exception 'Expected backend % to wait on %',waiter,blocker; end if;
    perform pg_sleep(0.02);
  end loop;
end
$$;

do $$
declare
  buyer integer;
  vendor integer;
  initial_confirmation timestamptz;
  checkout text := $query$select public.create_order(
    '{"recipient_name":"Fixture","line1":"Fixture","city":"Fixture","state":"Fixture","postal_code":"570001","country_code":"IN"}',
    %L,p_delivery_method=>'stock-race')$query$;
  adjustment text := $query$select public.confirm_catalog_assignment('19860000-0000-4000-8000-000000000001',
    '[{"variant_id":"19840000-0000-4000-8000-000000000001","available":%s,"selling_price_paise":1,"supply_price_paise":1}]')$query$;
begin
  select confirmed_at into strict initial_confirmation from public.catalog_vendor_assignments
    where id='19860000-0000-4000-8000-000000000001';
  -- Checkout owns the inventory lock first. The vendor must use the new reservation.
  buyer := pg_temp.begin_as('buyer','19800000-0000-4000-8000-000000000002');
  vendor := pg_temp.begin_as('vendor','19800000-0000-4000-8000-000000000001');
  perform id from dblink('buyer',format(checkout,'stock-race-checkout-first')) as result(id uuid);
  if dblink_send_query('vendor',format(adjustment,4)) <> 1 then raise exception 'Could not start stock update'; end if;
  perform pg_temp.expect_blocked(vendor,buyer);
  perform dblink_exec('buyer','commit');
  perform * from dblink_get_result('vendor') as result(value text);
  perform * from dblink_get_result('vendor') as result(value text);
  perform dblink_exec('vendor','commit');
  if not exists (select from public.inventory where variant_id='19840000-0000-4000-8000-000000000001'
    and quantity_on_hand=7 and quantity_reserved=3) then raise exception 'Checkout-first reservation was not preserved'; end if;
  raise notice 'ok - checkout first: on-hand 7, reserved 3, available 4';

  -- The vendor now cuts availability to two while a second buyer attempts to buy four.
  vendor := pg_temp.begin_as('vendor','19800000-0000-4000-8000-000000000001');
  buyer := pg_temp.begin_as('buyer','19800000-0000-4000-8000-000000000003');
  perform * from dblink('vendor',format(adjustment,2)) as result(value text);
  if dblink_send_query('buyer',format(checkout,'stock-race-stock-first')) <> 1 then raise exception 'Could not start checkout'; end if;
  perform pg_temp.expect_blocked(buyer,vendor);
  perform dblink_exec('vendor','commit');
  begin
    perform * from dblink_get_result('buyer') as result(id uuid);
    raise exception 'Checkout oversold';
  exception when raise_exception then
    if sqlerrm <> 'one_or_more_items_unavailable' then raise; end if;
  end;
  perform * from dblink_get_result('buyer') as result(id uuid);
  perform dblink_exec('buyer','rollback');

  -- Saving the same saleable quantity again should produce no adjustment.
  vendor := pg_temp.begin_as('vendor','19800000-0000-4000-8000-000000000001');
  perform * from dblink('vendor',format(adjustment,2)) as result(value text);
  perform dblink_exec('vendor','commit');

  if not exists (select from public.inventory where variant_id='19840000-0000-4000-8000-000000000001'
    and quantity_on_hand=5 and quantity_reserved=3) or
    exists (select from public.orders where idempotency_key='stock-race-stock-first') then
    raise exception 'Rejected checkout changed stock or produced an order';
  end if;
  if (select array_agg(quantity_delta order by quantity_delta) from public.inventory_transactions
      where variant_id='19840000-0000-4000-8000-000000000001'
      and transaction_type='adjustment' and reference_type='vendor_assignment'
      and note='Vendor confirmed available stock'
      and created_by='19800000-0000-4000-8000-000000000001') is distinct from array[-2,1,6] or
    (select count(*) from public.inventory_transactions where variant_id='19840000-0000-4000-8000-000000000001'
      and transaction_type='reservation' and quantity_delta=3) <> 1 then
    raise exception 'Unexpected adjustment or reservation history';
  end if;
  if not exists (select from public.catalog_vendor_assignments a join public.product_variants v on v.product_id=a.product_id
    where a.id='19860000-0000-4000-8000-000000000001' and a.confirmed_at=initial_confirmation
    and a.supply_price_paise=7000 and a.proposed_price_paise is null and v.selling_price_paise=20000) then
    raise exception 'Stock update changed confirmation or prices';
  end if;
  raise notice 'ok - stock update first: checkout denied, on-hand 5, reserved 3, available 2; audit, repeat save and prices verified';
end
$$;
select to_regprocedure('public.adjust_assigned_catalogue_stock(uuid,uuid,integer,integer,text,uuid)') is not null as phase_two \gset
\if :phase_two
-- Start a new cart for the first buyer. The second customer's failed checkout kept its original cart.
insert into public.carts(id,user_id)
values('19850000-0000-4000-8000-000000000003','19800000-0000-4000-8000-000000000002');
insert into public.cart_items(cart_id,variant_id,quantity)
values('19850000-0000-4000-8000-000000000003','19840000-0000-4000-8000-000000000001',1);
do $$
declare
  buyer integer;
  vendor integer;
  checkout text := $query$select public.create_order(
    '{"recipient_name":"Fixture","line1":"Fixture","city":"Fixture","state":"Fixture","postal_code":"570001","country_code":"IN"}',
    %L,p_delivery_method=>'stock-race')$query$;
  adjustment text := $query$select public.adjust_assigned_catalogue_stock('19860000-0000-4000-8000-000000000001',
    '19840000-0000-4000-8000-000000000001',%s,%s,'Concurrent supplier recount',%L)$query$;
begin
  buyer := pg_temp.begin_as('buyer','19800000-0000-4000-8000-000000000002');
  vendor := pg_temp.begin_as('vendor','19800000-0000-4000-8000-000000000001');
  perform id from dblink('buyer',format(checkout,'phase2-checkout-first')) as result(id uuid);
  if dblink_send_query('vendor',format(adjustment,3,2,'19870000-0000-4000-8000-000000000001'))<>1 then
    raise exception 'Could not start stock adjustment';
  end if;
  perform pg_temp.expect_blocked(vendor,buyer);
  perform dblink_exec('buyer','commit');
  begin
    perform * from dblink_get_result('vendor') as result(value jsonb);
    raise exception 'Expected stale availability denial';
  exception when serialization_failure then null;
  end;
  perform * from dblink_get_result('vendor') as result(value jsonb);
  perform dblink_exec('vendor','rollback');
  if not exists(select from public.inventory where variant_id='19840000-0000-4000-8000-000000000001'
    and quantity_on_hand=5 and quantity_reserved=4) then raise exception 'Stale adjustment altered reserved stock'; end if;
  raise notice 'ok - Phase 2 checkout-first reservation makes the competing stale adjustment fail';

  vendor := pg_temp.begin_as('vendor','19800000-0000-4000-8000-000000000001');
  buyer := pg_temp.begin_as('buyer','19800000-0000-4000-8000-000000000003');
  perform value from dblink('vendor',format(adjustment,1,1,'19870000-0000-4000-8000-000000000002')) as result(value jsonb);
  if dblink_send_query('buyer',format(checkout,'phase2-stock-first'))<>1 then raise exception 'Could not start checkout'; end if;
  perform pg_temp.expect_blocked(buyer,vendor);
  perform dblink_exec('vendor','commit');
  begin
    perform * from dblink_get_result('buyer') as result(id uuid);
    raise exception 'Expected checkout to reject quantity above adjusted availability';
  exception when raise_exception then
    if sqlerrm<>'one_or_more_items_unavailable' then raise; end if;
  end;
  perform * from dblink_get_result('buyer') as result(id uuid);
  perform dblink_exec('buyer','rollback');
  if not exists(select from public.inventory where variant_id='19840000-0000-4000-8000-000000000001'
    and quantity_on_hand=6 and quantity_reserved=4) then raise exception 'Unexpected stock after competing checkout'; end if;
  raise notice 'ok - Phase 2 stock-first makes checkout enforce the adjusted availability without changing reservations';
end
$$;
\endif
select dblink_disconnect('buyer');
select dblink_disconnect('vendor');
