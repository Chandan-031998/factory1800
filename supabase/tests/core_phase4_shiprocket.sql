-- Use a fresh isolated database and a local Unix socket.
\if :{?HOST}
\else
  do $$ begin raise exception 'Pass a local Unix socket'; end $$;
  \quit
\endif
select inet_server_addr() is null and left(:'HOST',1)='/' and current_database() like 'fact18_phase4_%' as disposable \gset
\if :disposable
\else
  do $$ begin raise exception 'Disposable local fact18_phase4_* database required'; end $$;
  \quit
\endif
create extension if not exists dblink with schema extensions;
set search_path=public,extensions;
create function pg_temp.uid(n integer) returns uuid language sql as $$select ('3c000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid$$;
create function pg_temp.actor(n integer,assurance text default 'aal1') returns text language sql as $$
  select set_config('request.jwt.claim.sub',pg_temp.uid(n)::text,false);
  select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.uid(n),'aal',assurance)::text,false)
$$;
create function pg_temp.ok(condition boolean,description text) returns text language plpgsql as $$
begin if condition is distinct from true then raise exception 'Failed: %',description; end if; return 'ok - '||description; end $$;
create function pg_temp.denied(statement text,expected text) returns text language plpgsql as $$
begin
  begin execute statement; exception when others then if sqlstate=expected or position(expected in sqlerrm)>0 then return 'ok - '||sqlerrm; end if; raise; end;
  raise exception 'Expected % for %',expected,statement;
end $$;
create temporary table context(k text primary key,v text);
grant all on context to authenticated,service_role;
create function pg_temp.v(k0 text) returns text language sql as $$select v from pg_temp.context where k=k0$$;
create function pg_temp.order_id(n integer) returns uuid language sql as $$select pg_temp.v('order-'||n)::uuid$$;
create function pg_temp.merchant(n integer) returns text language sql as $$select 'F18_'||replace(pg_temp.order_id(n)::text,'-','')$$;
create function pg_temp.address() returns jsonb language sql as $$
  select '{"recipient_name":"Synthetic Buyer","line1":"1 Fixture lane","city":"Mysuru","state":"Karnataka","postal_code":"570001","country_code":"IN","phone":"9876543210"}'::jsonb
$$;
create function pg_temp.remote(n integer,state text) returns jsonb language sql as $$
  select jsonb_build_object('merchant_id',pg_temp.merchant(n),'provider_id','REMOTE-'||n,'environment','sandbox','status',state,
    'amount_paise',pg_temp.v('total-'||n)::integer,'currency','INR')
$$;
create function pg_temp.attempt(n integer,ref text,phase text,amount integer default null,currency text default 'INR') returns jsonb language sql as $$
  select jsonb_build_array(jsonb_build_object('id',ref,'merchant_id',pg_temp.merchant(n),'status',phase,
    'amount_paise',coalesce(amount,pg_temp.v('total-'||n)::integer),'currency',currency,'captured',phase='SUCCESS'))
$$;

begin;
insert into auth.users(id,email) select pg_temp.uid(n),'cf-fixture-'||n||'@example.test' from generate_series(1,15) n;
insert into public.user_roles(user_id,role_id)
  select pg_temp.uid(n),r.id from (values(12,'admin'),(13,'warehouse_staff'),(14,'reporting_staff')) s(n,code)
  join public.roles r on r.code::text=s.code;
insert into public.categories(id,name,slug) values(pg_temp.uid(40),'Synthetic catalogue','phase3-fixture');
insert into public.products(id,category_id,name,slug,status,published_at)
  select pg_temp.uid(n),pg_temp.uid(40),'Synthetic item '||n,'phase3-fixture-'||n,'published',now() from generate_series(41,42) n;
insert into public.product_variants(id,product_id,sku,selling_price_paise)
  select pg_temp.uid(n+10),pg_temp.uid(n),'PHASE3-'||n,10000 from generate_series(41,42) n;
insert into public.inventory(variant_id,quantity_on_hand) values(pg_temp.uid(51),40),(pg_temp.uid(52),20);
insert into public.carts(id,user_id) select pg_temp.uid(n+60),pg_temp.uid(n) from generate_series(1,10) n;
insert into public.cart_items(cart_id,variant_id,quantity)
  select pg_temp.uid(n+60),pg_temp.uid(case when n=10 then 52 else 51 end),case when n in (1,11) then 2 else 1 end from generate_series(1,10) n;
insert into public.core_fulfilment_products(product_id) values(pg_temp.uid(41));
insert into public.core_shipping_pins(method_code,pin,cod_enabled) values('standard','570001',true);
insert into public.coupons(code,discount_type,discount_value,starts_at,ends_at,total_usage_limit,per_user_limit)
values('CFTEST','fixed',125,now()-interval '1 day',now()+interval '1 day',1,1);
commit;
select pg_temp.ok((select not enabled and not refund_enabled from public.cashfree_settings),'Cashfree disabled by default');

set role authenticated;
select pg_temp.actor(1);
select pg_temp.denied($$select public.cashfree_start_checkout(pg_temp.uid(1),'key-fixture','{}')$$,'42501');
select pg_temp.denied($$select public.create_order(pg_temp.address(),'browser-no-provider',p_payment_method=>'cashfree')$$,'online_payment_not_configured');
select pg_temp.denied($$select public.cashfree_verify_order('unknown','{}','[]')$$,'42501');
reset role;
update public.cashfree_settings set enabled=true,refund_enabled=true;

-- Build accepted quotes in buyer scope, then open the order as the trusted verified-user Edge role.
do $$
declare n integer; quote jsonb; made uuid; input jsonb; repeating uuid;
begin
  for n in 1..10 loop
    perform pg_temp.actor(n);
    set local role authenticated;
    quote:=public.calculate_cart(case when n=2 then 'CFTEST' end);
    reset role;
    input:=jsonb_build_object('shipping_address',pg_temp.address(),'checkout_terms',quote->'checkout_terms',
      'coupon_code',case when n=2 then 'CFTEST' end);
    set local role service_role;
    if n=10 then
      perform pg_temp.denied(format('select public.cashfree_start_checkout(%L,%L,%L)',pg_temp.uid(n),'unapproved-10',input),'outside the platform');
    else
      made:=public.cashfree_start_checkout(pg_temp.uid(n),'fixture-online-'||n,input);
      repeating:=public.cashfree_start_checkout(pg_temp.uid(n),'fixture-online-'||n,input);
      perform pg_temp.ok(made=repeating,'same checkout idempotency identity');
      insert into context values('order-'||n,made),('total-'||n,quote->>'total_paise');
    end if;
    reset role;
  end loop;
end $$;


select pg_temp.ok((select not enabled and not booking and not reverse_enabled and not cod_reconciliation from public.shiprocket_settings),
  'carrier capabilities default off');
set role authenticated;
select pg_temp.actor(13,'aal2');
select pg_temp.denied($$select public.shiprocket_settings('{}')$$,'42501');
select pg_temp.denied($$select public.shiprocket_claim(pg_temp.order_id(1),pg_temp.uid(500),pg_temp.uid(13),'create')$$,'42501');
select pg_temp.actor(12,'aal2');
select public.core_shipping_settings(jsonb_build_object('kind','pilot','enabled',true,'cod_enabled',true,
  'products',jsonb_build_array(pg_temp.uid(41),pg_temp.uid(42))));
select public.shiprocket_settings('{"enabled":true,"booking":true,"cod":true,"pickup_name":"Fixture Warehouse",
  "pickup_pin":"570001","methods":["standard"],"couriers":[43],"mode":"advisory","estimated_grams":400,"reverse_enabled":true,"cod_reconciliation":true}');
select pg_temp.actor(10);
insert into context values('order-10',public.create_order(pg_temp.address(),'carrier-single-cod'));
reset role;
insert into public.carts(id,user_id) values(pg_temp.uid(71),pg_temp.uid(11));
insert into public.cart_items(cart_id,variant_id,quantity) values(pg_temp.uid(71),pg_temp.uid(52),2);
set role authenticated;
select pg_temp.actor(11);
insert into context values('order-11',public.create_order(pg_temp.address(),'carrier-multi-cod'));
reset role;

set role service_role;
select pg_temp.denied($$select public.shiprocket_package(pg_temp.order_id(2),pg_temp.uid(500))$$,'ineligible');
select public.cashfree_verify_order(pg_temp.merchant(1),pg_temp.remote(1,'PAID'),pg_temp.attempt(1,'carrier-paid-1','SUCCESS'));
select public.cashfree_verify_order(pg_temp.merchant(6),pg_temp.remote(6,'PAID'),pg_temp.attempt(6,'carrier-paid-6','SUCCESS'));
reset role;

create function pg_temp.prepare(n integer, serial integer, count integer) returns void language plpgsql as $$
declare line uuid; sku text; units integer;
begin
  select oi.id,oi.sku,oi.quantity into line,sku,units from public.order_items oi where order_id=pg_temp.order_id(n);
  insert into context values('line-'||n,line);
  perform public.core_fulfilment_operation(pg_temp.order_id(n),pg_temp.uid(serial),'start','{}');
  perform public.core_fulfilment_operation(pg_temp.order_id(n),pg_temp.uid(serial+1),'pick',jsonb_build_object('item_id',line,'quantity',units,'sku',sku));
  perform public.core_fulfilment_operation(pg_temp.order_id(n),pg_temp.uid(serial+2),'inspect',jsonb_build_object('item_id',line,'status','passed',
    'checks','{"product":true,"variant":true,"quantity":true,"colour":true,"condition":true,"damage":true,"packaging":true,"size":"not_applicable"}'::jsonb));
  for part in 1..count loop
    insert into context select 'package-'||n||'-'||part,
      public.core_fulfilment_operation(pg_temp.order_id(n),pg_temp.uid(serial+2+part),'pack',
        jsonb_build_object('package_type','Box','grams',400,'length_mm',250,'width_mm',200,'height_mm',50,
          'items',jsonb_build_object(line,units/count)))->>'package_id';
  end loop;
end $$;
create function pg_temp.packid(n integer,p integer default 1) returns uuid language sql as $$select pg_temp.v('package-'||n||'-'||p)::uuid$$;
create function pg_temp.shipment(n integer,p integer default 1) returns uuid language sql as $$select pg_temp.v('shipment-'||n||'-'||p)::uuid$$;
create function pg_temp.lineid(n integer) returns uuid language sql as $$select pg_temp.v('line-'||n)::uuid$$;
create function pg_temp.quote() returns jsonb language sql as $$select '{"courier_id":43,"rate_paise":5500,"cod_paise":2000}'::jsonb$$;

set role authenticated;
select pg_temp.actor(13,'aal2');
select pg_temp.prepare(1,510,2);
select pg_temp.prepare(6,520,1);
select pg_temp.prepare(10,530,1);
select pg_temp.prepare(11,540,2);
reset role;

set role service_role;
select pg_temp.ok((public.shiprocket_package(pg_temp.order_id(10),pg_temp.packid(10))->>'cod')::boolean,'eligible single parcel COD');
select pg_temp.denied($$select public.shiprocket_package(pg_temp.order_id(11),pg_temp.packid(11))$$,'Multi-package COD');
select pg_temp.ok((select sum((p->>'net_paise')::int+(p->>'shipping_paise')::int)=pg_temp.v('total-1')::integer
 from (values(public.shiprocket_package(pg_temp.order_id(1),pg_temp.packid(1,1))),
  (public.shiprocket_package(pg_temp.order_id(1),pg_temp.packid(1,2)))) as parts(p)),'prepaid parcel allocations equal the accepted order');
reset role;
update public.core_packages set grams=31000 where id=pg_temp.packid(6);
set role service_role;
select pg_temp.denied($$select public.shiprocket_package(pg_temp.order_id(6),pg_temp.packid(6))$$,'Measured package');
reset role;
update public.core_packages set grams=400 where id=pg_temp.packid(6);
update public.core_fulfilment_lines set qc='failed' where item_id=pg_temp.lineid(6);
set role service_role;
select pg_temp.denied($$select public.shiprocket_package(pg_temp.order_id(6),pg_temp.packid(6))$$,'Passed inspection');
reset role;
update public.core_fulfilment_lines set qc='passed' where item_id=pg_temp.lineid(6);

do $$
declare link text:=format('host=%s port=%s dbname=%s',current_setting('unix_socket_directories'),current_setting('port'),current_database());
  statement text:=format('select public.shiprocket_claim(%L,%L,%L,%L,%L)',pg_temp.order_id(1),pg_temp.packid(1),pg_temp.uid(13),'create',pg_temp.quote());
  claimed jsonb; racing jsonb; waits boolean;
begin
  perform dblink_connect('claim',link);
  perform dblink_connect('racer',link);
  perform dblink_exec('claim','set role service_role');
  perform dblink_exec('racer','set role service_role');
  perform dblink_exec('claim','begin');
  select answer into claimed from dblink('claim',statement) as x(answer jsonb);
  perform dblink_send_query('racer',statement);
  for attempt in 1..100 loop
    select exists(select 1 from pg_stat_activity where query=statement and cardinality(pg_blocking_pids(pid))>0) into waits;
    exit when waits;
    perform pg_sleep(.02);
    perform pg_stat_clear_snapshot();
  end loop;
  perform pg_temp.ok(waits,'competing carrier booking must wait on the order lock');
  perform dblink_exec('claim','commit');
  select answer into racing from dblink_get_result('racer') as x(answer jsonb);
  perform pg_temp.ok((claimed->>'send')::boolean and not (racing->>'send')::boolean
    and claimed->>'merchant_reference'=racing->>'merchant_reference','only one carrier creation request can be sent');
  insert into context values('shipment-1-1',claimed->>'shipment_id');
  perform dblink_disconnect('claim');
  perform dblink_disconnect('racer');
end $$;

set role service_role;
select public.shiprocket_complete(pg_temp.shipment(1),'create','{"order_id":"7101","shipment_id":"8101"}');
insert into context select 'shipment-1-2',public.shiprocket_claim(pg_temp.order_id(1),pg_temp.packid(1,2),pg_temp.uid(13),'create',pg_temp.quote())->>'shipment_id';
select public.shiprocket_complete(pg_temp.shipment(1,2),'create','{"order_id":"7102","shipment_id":"8102"}');
select pg_temp.denied($$select public.shiprocket_claim(pg_temp.order_id(1),pg_temp.packid(1),pg_temp.uid(13),'pickup')$$,'Assign an AWB');
select public.shiprocket_claim(pg_temp.order_id(1),pg_temp.packid(1),pg_temp.uid(13),'awb');
select public.shiprocket_complete(pg_temp.shipment(1),'awb','{"awb":"FIXTURE-101","courier_id":"43","courier":"Carrier Fixture"}');
select public.shiprocket_claim(pg_temp.order_id(1),pg_temp.packid(1),pg_temp.uid(13),'label');
select public.shiprocket_complete(pg_temp.shipment(1),'label','{"url":"https://s3-ap-southeast-1.amazonaws.com/private/label.pdf"}');
select public.shiprocket_claim(pg_temp.order_id(1),pg_temp.packid(1),pg_temp.uid(13),'pickup');
select public.shiprocket_complete(pg_temp.shipment(1),'pickup','{"pickup_reference":"FIXTURE-PICKUP"}');
select public.shiprocket_claim(pg_temp.order_id(1),pg_temp.packid(1),pg_temp.uid(13),'manifest');
select public.shiprocket_complete(pg_temp.shipment(1),'manifest','{"url":"https://s3-ap-southeast-1.amazonaws.com/private/manifest.pdf"}');
select pg_temp.ok(public.shiprocket_tracking('FIXTURE-101','too-early','8101',now(),42)='review','carrier pickup cannot itself commit stock');
reset role;
select pg_temp.ok(not exists(select 1 from public.inventory_transactions where reference_id=pg_temp.packid(1) and transaction_type='sale'),
  'AWB, documents, pickup and early scan leave stock reserved');

set role authenticated;
select pg_temp.actor(12,'aal2');
select pg_temp.denied($$select public.cashfree_reserve_refund(pg_temp.order_id(1),null,pg_temp.uid(550),pg_temp.v('total-1')::integer)$$,'Confirm carrier cancellation');
select pg_temp.actor(13,'aal2');
select pg_temp.denied($$select public.core_fulfilment_operation(pg_temp.order_id(1),pg_temp.uid(550),'void_package',jsonb_build_object(
  'package_id',pg_temp.packid(1),'note','Fixture void with booking'))$$,'Resolve the carrier');
select public.core_fulfilment_operation(pg_temp.order_id(1),pg_temp.uid(551),'shipment_status',
  jsonb_build_object('package_id',pg_temp.packid(1),'status','ready_for_handover'));
select public.core_fulfilment_operation(pg_temp.order_id(1),pg_temp.uid(552),'shipment_status',
  jsonb_build_object('package_id',pg_temp.packid(1),'status','handed_over','note','Warehouse signed manifest'));
select public.core_fulfilment_operation(pg_temp.order_id(1),pg_temp.uid(552),'shipment_status',
  jsonb_build_object('package_id',pg_temp.packid(1),'status','handed_over','note','Warehouse signed manifest'));
reset role;
select pg_temp.ok((select count(*)=1 from public.inventory_transactions where reference_id=pg_temp.packid(1) and transaction_type='sale')
  and (select status='packed' from public.orders where id=pg_temp.order_id(1)),'one physical handover commits once and leaves the second parcel pending');
set role service_role;
select pg_temp.denied($$select public.shiprocket_claim(pg_temp.order_id(1),pg_temp.packid(1),pg_temp.uid(13),'cancel')$$,'pre-handover');
select pg_temp.ok(public.shiprocket_tracking('FIXTURE-101','in-transit','8101',now(),18)='verified','matched carrier transit');
select pg_temp.ok(public.shiprocket_tracking('FIXTURE-101','wrong-shipment','999',now(),7)='mismatch','mismatched shipment cannot advance');
select pg_temp.ok(public.shiprocket_tracking('FIXTURE-101','ndr','8101',now(),21)='verified','delivery exception exposed');
select pg_temp.ok(public.shiprocket_claim_ndr(pg_temp.shipment(1),pg_temp.uid(13),'ndr_return','Authorized return instruction'),'NDR action can be claimed');
select pg_temp.ok(not public.shiprocket_claim_ndr(pg_temp.shipment(1),pg_temp.uid(13),'ndr_return','Authorized return instruction'),'NDR mutation is replay-safe');
select public.shiprocket_tracking('FIXTURE-101','rto','8101',now(),10);
select pg_temp.ok(public.shiprocket_tracking('FIXTURE-101','stale','8101',now()-interval '1 day',18)='stale','RTO milestone cannot regress');
reset role;
select pg_temp.ok(not exists(select 1 from public.inventory_transactions where reference_id=pg_temp.packid(1) and transaction_type='return'),
  'carrier RTO never restocks by itself');
set role authenticated;
select pg_temp.actor(13,'aal2');
select public.shiprocket_inspect_rto(pg_temp.packid(1),pg_temp.lineid(1),'{"received":true,"saleable":1,"damaged":0,"quarantine":0,"missing":0,"evidence":"Fixture warehouse received and inspected"}');
select public.shiprocket_inspect_rto(pg_temp.packid(1),pg_temp.lineid(1),'{"received":true,"saleable":1,"damaged":0,"quarantine":0,"missing":0,"evidence":"Fixture warehouse received and inspected"}');
select pg_temp.actor(1);
select pg_temp.ok((public.shiprocket_customer_tracking(pg_temp.order_id(1))->(pg_temp.shipment(1)::text)->>'status')='returned_to_origin',
  'owner sees verified RTO status');
select pg_temp.actor(2);
select pg_temp.ok(public.shiprocket_customer_tracking(pg_temp.order_id(1))='{}','cross-buyer carrier tracking is private');
select pg_temp.denied($$select label_url from public.core_shipment_provider_records$$,'42501');
reset role;
select pg_temp.ok((select count(*)=1 from public.inventory_transactions where reference_id=pg_temp.packid(1) and transaction_type='return'),
  'physical inspection credits saleable RTO stock exactly once');

set role service_role;
select public.shiprocket_claim(pg_temp.order_id(1),pg_temp.packid(1,2),pg_temp.uid(13),'cancel');
select public.shiprocket_complete(pg_temp.shipment(1,2),'cancel','{}');
reset role;
select pg_temp.ok((select booking_state='cancellation_pending' from public.core_shipment_provider_records where shipment_id=pg_temp.shipment(1,2)),
  'cancellation acceptance remains pending');
set role service_role;
select public.shiprocket_confirm_cancellation(pg_temp.shipment(1,2),'8102');
reset role;
select pg_temp.ok((select manual_status='cancelled' from public.shipments where id=pg_temp.shipment(1,2)) and
  (select inventory_released_at is null from public.orders where id=pg_temp.order_id(1)),'confirmed parcel cancellation does not release order stock');

-- COD remittance records never change the payment ledger.
set role service_role;
insert into context select 'shipment-10-1',public.shiprocket_claim(pg_temp.order_id(10),pg_temp.packid(10),pg_temp.uid(13),'create',pg_temp.quote())->>'shipment_id';
select public.shiprocket_complete(pg_temp.shipment(10),'create','{"order_id":"7110","shipment_id":"8110"}');
select public.shiprocket_claim(pg_temp.order_id(10),pg_temp.packid(10),pg_temp.uid(13),'awb');
select public.shiprocket_complete(pg_temp.shipment(10),'awb','{"awb":"FIXTURE-COD","courier_id":"43","courier":"Carrier Fixture"}');
select pg_temp.ok(public.shiprocket_remittance(pg_temp.uid(12),jsonb_build_object('awb','FIXTURE-COD','reference','BANK-EXAMPLE-01',
  'collected',10000,'remitted',9800,'charges',200,'date',current_date))->>'status'='matched','AWB-level remittance matched to expected COD');
select pg_temp.ok(public.shiprocket_remittance(pg_temp.uid(12),jsonb_build_object('awb','UNKNOWN-AWB','reference','BANK-EXAMPLE-02',
  'collected',10000,'remitted',9800,'charges',200,'date',current_date))->>'status'='unmatched_awb','unmatched remittance enters review');
select public.shiprocket_remittance(pg_temp.uid(12),jsonb_build_object('awb','FIXTURE-COD','reference','BANK-EXAMPLE-01',
  'collected',10000,'remitted',9800,'charges',200,'date',current_date));
reset role;
select pg_temp.ok((select count(*)=1 from public.shiprocket_cod_remittances where awb='FIXTURE-COD') and not exists(
  select 1 from public.payments where order_id=pg_temp.order_id(10)),'duplicate remittance is idempotent and creates no COD receipt');

set role authenticated;
select pg_temp.actor(13,'aal2');
select public.core_fulfilment_operation(pg_temp.order_id(6),pg_temp.uid(561),'create_shipment',
  jsonb_build_object('package_id',pg_temp.packid(6),'courier','Manual Fixture','tracking','FIXTURE-MANUAL','pickup_location','Fixture Warehouse'));
select public.core_fulfilment_operation(pg_temp.order_id(6),pg_temp.uid(562),'shipment_status',
  jsonb_build_object('package_id',pg_temp.packid(6),'status','ready_for_handover'));
select public.core_fulfilment_operation(pg_temp.order_id(6),pg_temp.uid(563),'shipment_status',
  jsonb_build_object('package_id',pg_temp.packid(6),'status','handed_over','note','Signed manual manifest'));
select public.core_fulfilment_operation(pg_temp.order_id(6),pg_temp.uid(564),'shipment_status',
  jsonb_build_object('package_id',pg_temp.packid(6),'status','delivered'));
select pg_temp.actor(6);
insert into context select 'reverse-case',(public.core_request_item_return(pg_temp.order_id(6),'Fixture reverse',null,'{}',
  jsonb_build_object(pg_temp.lineid(6),1))).id;
select pg_temp.actor(12,'aal2');
select public.review_return(pg_temp.v('reverse-case')::uuid,'approved','Approved one fixture unit');
reset role;
set role service_role;
select pg_temp.ok((public.shiprocket_reverse_claim(pg_temp.v('reverse-case')::uuid,pg_temp.uid(12),
  '{"grams":500,"length":200,"width":150,"height":60}')->>'send')::boolean,'approved return reserves reverse identity');
select pg_temp.ok(not (public.shiprocket_reverse_claim(pg_temp.v('reverse-case')::uuid,pg_temp.uid(12),
  '{"grams":500,"length":200,"width":150,"height":60}')->>'send')::boolean,'duplicate reverse pickup is gated');
select public.shiprocket_reverse_update(pg_temp.v('reverse-case')::uuid,'{"order_id":"7201","shipment_id":"8201","awb":"FIXTURE-REVERSE","status":7}');
reset role;
select pg_temp.ok((select status='approved' from public.return_requests where id=pg_temp.v('reverse-case')::uuid)
  and not exists(select 1 from public.refunds where order_id=pg_temp.order_id(6)),
  'reverse carrier delivery cannot receive a return or trigger a refund');
