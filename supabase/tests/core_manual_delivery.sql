-- Use a fresh isolated database and a local Unix socket.
\if :{?HOST}
\else
  do $$ begin raise exception 'Pass a local Unix socket'; end $$;
  \quit
\endif
select inet_server_addr() is null and left(:'HOST',1)='/' and current_database() like 'fact18_manual_%' as disposable \gset
\if :disposable
\else
  do $$ begin raise exception 'Disposable local fact18_manual_* database required'; end $$;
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
create function pg_temp.refund(r uuid,n integer,state text,amount integer,payment text) returns jsonb language sql as $$
  select jsonb_build_object('merchant_id',pg_temp.merchant(n),'refund_id','R'||replace(r::text,'-',''),
    'provider_reference','CF-'||r,'status',state,'amount_paise',amount,'currency','INR','payment_id',payment)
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
insert into public.inventory(variant_id,quantity_on_hand) values(pg_temp.uid(51),40),(pg_temp.uid(52),2);
insert into public.carts(id,user_id) select pg_temp.uid(n+60),pg_temp.uid(n) from generate_series(1,10) n;
insert into public.cart_items(cart_id,variant_id,quantity)
  select pg_temp.uid(n+60),pg_temp.uid(case when n=10 then 52 else 51 end),case n when 1 then 2 when 7 then 3 else 1 end from generate_series(1,10) n;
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

select pg_temp.ok(not public.core_storefront_cod_enabled(),'launch COD defaults disabled');
select pg_temp.ok((select not enabled and not booking and not reverse_enabled and not cod_reconciliation from public.shiprocket_settings),
  'retirement disables provider configuration');
select pg_temp.ok(not has_function_privilege('service_role','public.shiprocket_claim(uuid,uuid,uuid,text,jsonb)','EXECUTE')
  and not has_function_privilege('authenticated','public.shiprocket_settings(jsonb)','EXECUTE')
  and not has_table_privilege('service_role','public.shiprocket_inbox','INSERT'),'provider entry points cannot be used by application roles');
set role authenticated;
select pg_temp.actor(12);
select pg_temp.denied($$select public.core_delivery_partner_admin()$$,'42501');
select pg_temp.actor(13,'aal2');
select pg_temp.denied($$select public.core_delivery_partner_admin()$$,'42501');
select pg_temp.actor(12,'aal2');
insert into context select 'partner',public.core_delivery_partner_admin('{"name":"Mysuru local","contact_person":"Fixture staff",
  "phone":"+919876543210","email":"partner@example.test","office_address":"Fixture counter 1","city":"Mysuru","state":"Karnataka",
  "pins":["570001","570002"],"delivery_type":"local_courier","charge_paise":4000,"days_min":1,"days_max":3,
  "remarks":"Private: partner evidence"}')->>'id';
insert into context select 'foreign-partner',public.core_delivery_partner_admin('{"name":"Bengaluru local","contact_person":"Fixture staff",
  "phone":"9876543210","office_address":"Fixture counter 2","city":"Bengaluru","state":"Karnataka",
  "pins":["560001"],"delivery_type":"local_fleet","charge_paise":2000,"days_min":1,"days_max":2}')->>'id';
select public.core_shipping_settings('{"kind":"method","code":"standard","is_active":true,"charge_paise":275,
  "free_threshold_paise":20000,"estimated_days_min":1,"estimated_days_max":3,"pins":[{"pin":"570001","cod_enabled":true}]}');
select pg_temp.ok((select estimated_days_max=3 and charge_paise=275 and free_threshold_paise=20000
  from public.shipping_methods where code='standard'),'shipping method config stores ETA, charge and free threshold together');
select pg_temp.ok((public.core_delivery_partner_admin(null,'570002','active',1)->>'count')::int=1,'Admin can find a partner by assigned PIN');
select pg_temp.actor(3);
select pg_temp.ok(public.core_delivery_checkout('standard',' MYSURU ','karnataka','570001','cashfree'),
  'checkout matches city state and method PIN without case sensitivity');
select pg_temp.ok(not public.core_delivery_checkout('standard','Mysuru','Karnataka','570002','cashfree'),
  'partner PIN alone does not create a selectable method');
select pg_temp.ok(not public.core_delivery_checkout('standard','Bengaluru','Karnataka','570001','cashfree'),
  'wrong city cannot borrow another city PIN');
select pg_temp.denied($$select * from public.delivery_partners$$,'42501');
reset role;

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
    if n=3 then
      perform pg_temp.denied(format('select public.cashfree_start_checkout(%L,%L,%L)',pg_temp.uid(n),'unsupported-city',
        jsonb_set(input,'{shipping_address,city}','"Bengaluru"')),'PT422');
    end if;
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

create function pg_temp.assign(n integer, part integer, partner uuid default pg_temp.v('partner')::uuid) returns jsonb
language sql as $$
  select jsonb_build_object('package_id',pg_temp.packid(n,part),'partner_id',partner,'pickup_location','Fixture dispatch counter',
     'charge_paise',4400,'note','Warehouse private note','public_update','Your parcel is ready to leave.')
$$;
create function pg_temp.parcel_step(n integer,part integer,operation integer,phase text,message text default null) returns jsonb
language sql as $$
  select public.core_fulfilment_operation(pg_temp.order_id(n),pg_temp.uid(operation),'shipment_status',
    jsonb_build_object('package_id',pg_temp.packid(n,part),'status',phase,'note','Fixture physical evidence','public_update',message))
$$;

set role authenticated;
select pg_temp.actor(13,'aal2');
select pg_temp.denied($$select public.core_fulfilment_operation(pg_temp.order_id(1),pg_temp.uid(500),'start','{}')$$,'confirmed');
reset role;
set role service_role;
select public.cashfree_verify_order(pg_temp.merchant(1),pg_temp.remote(1,'PAID'),pg_temp.attempt(1,'manual-paid-1','SUCCESS'));
select public.cashfree_verify_order(pg_temp.merchant(5),pg_temp.remote(5,'PAID'),pg_temp.attempt(5,'manual-paid-5','SUCCESS'));
select public.cashfree_verify_order(pg_temp.merchant(6),pg_temp.remote(6,'PAID'),pg_temp.attempt(6,'manual-paid-6','SUCCESS'));
select public.cashfree_verify_order(pg_temp.merchant(7),pg_temp.remote(7,'PAID'),pg_temp.attempt(7,'manual-paid-7','SUCCESS'));
reset role;
select pg_temp.ok((select status='confirmed' and payment_status='paid' from public.orders where id=pg_temp.order_id(1)),
  'backend Cashfree evidence confirms the order');

set role authenticated;
select pg_temp.actor(13,'aal2');
select pg_temp.prepare(1,510,2);
select pg_temp.prepare(6,520,1);
select pg_temp.prepare(7,530,1);
select pg_temp.ok((public.core_fulfilment_state(pg_temp.order_id(1))->>'stage')='packed','warehouse sees verified packed order');
select pg_temp.denied($$select public.core_fulfilment_operation(pg_temp.order_id(1),pg_temp.uid(540),'create_shipment',
  jsonb_build_object('package_id',pg_temp.packid(1),'courier','Inline name','tracking','INLINE-REF','pickup_location','Fixture counter'))$$,
  'Assign an eligible local delivery partner');
select pg_temp.denied($$select public.core_fulfilment_operation(pg_temp.order_id(1),pg_temp.uid(540),'assign_delivery_partner',
  pg_temp.assign(1,1,pg_temp.v('foreign-partner')::uuid))$$,'covering this city');
insert into context select 'shipment-1-1',public.core_fulfilment_operation(pg_temp.order_id(1),pg_temp.uid(541),'assign_delivery_partner',
  pg_temp.assign(1,1))->>'shipment_id';
select pg_temp.ok(public.core_fulfilment_operation(pg_temp.order_id(1),pg_temp.uid(541),'assign_delivery_partner',
  pg_temp.assign(1,1))->>'shipment_id'=pg_temp.v('shipment-1-1'),'assignment retry keeps one internal shipment');
insert into context select 'shipment-1-2',public.core_fulfilment_operation(pg_temp.order_id(1),pg_temp.uid(542),'assign_delivery_partner',
  pg_temp.assign(1,2)||'{"partner_reference":"LOCAL-SECOND"}')->>'shipment_id';
insert into context select 'shipment-7-1',public.core_fulfilment_operation(pg_temp.order_id(7),pg_temp.uid(543),'assign_delivery_partner',
  pg_temp.assign(7,1))->>'shipment_id';
select pg_temp.denied($$select pg_temp.parcel_step(1,1,549,'delivered')$$,'Invalid manual shipment transition');
select pg_temp.parcel_step(1,1,550,'ready_for_handover');
select pg_temp.parcel_step(1,2,552,'ready_for_handover');
select pg_temp.parcel_step(7,1,554,'ready_for_handover');
reset role;

do $$
declare connection text:=format('host=%s port=%s dbname=%s',current_setting('unix_socket_directories'),current_setting('port'),current_database());
  req text:=format('select public.core_fulfilment_operation(%L,%L,%L,%L)',pg_temp.order_id(1),pg_temp.uid(551),'shipment_status',
    jsonb_build_object('package_id',pg_temp.packid(1),'status','handed_over','note','Fixture physical evidence','public_update',null));
  first jsonb; second jsonb; waiting boolean;
begin
  perform dblink_connect('handover',connection);
  perform dblink_connect('retry',connection);
  perform dblink_exec('handover','set role authenticated');
  perform dblink_exec('retry','set role authenticated');
  perform dblink_exec('handover',format('set request.jwt.claims=%L',jsonb_build_object('sub',pg_temp.uid(13),'aal','aal2')));
  perform dblink_exec('retry',format('set request.jwt.claims=%L',jsonb_build_object('sub',pg_temp.uid(13),'aal','aal2')));
  perform dblink_exec('handover','begin');
  select answer into first from dblink('handover',req) as x(answer jsonb);
  perform dblink_send_query('retry',req);
  for n in 1..100 loop
    select exists(select 1 from pg_stat_activity where query=req and cardinality(pg_blocking_pids(pid))>0) into waiting;
    exit when waiting;
    perform pg_sleep(.02);
    perform pg_stat_clear_snapshot();
  end loop;
  perform pg_temp.ok(waiting,'handover retries wait on the same order lock');
  perform dblink_exec('handover','commit');
  select answer into second from dblink_get_result('retry') as x(answer jsonb);
  perform pg_temp.ok(first=second,'handover retries return the original operation');
  perform dblink_disconnect('handover');
  perform dblink_disconnect('retry');
end $$;
select pg_temp.ok((select count(*)=1 from public.inventory_transactions where reference_id=pg_temp.packid(1) and transaction_type='sale')
  and (select count(*)=0 from public.inventory_transactions where reference_id=pg_temp.packid(1,2) and transaction_type='sale'),
  'first handover commits exactly once and leaves the second parcel held');

set role authenticated;
select pg_temp.actor(13,'aal2');
select pg_temp.parcel_step(1,1,564,'in_transit','Your parcel is in transit.');
select pg_temp.parcel_step(1,1,555,'delivery_delayed','Delivery will continue tomorrow.');
select pg_temp.parcel_step(1,1,556,'delivery_failed','We will contact you about the parcel.');
select pg_temp.parcel_step(1,1,557,'out_for_delivery','Your parcel is with the delivery partner.');
select pg_temp.parcel_step(1,2,558,'handed_over');
select pg_temp.parcel_step(1,1,559,'delivered','Parcel delivered.');
select pg_temp.parcel_step(1,2,560,'delivered');
select pg_temp.parcel_step(7,1,561,'handed_over');
select pg_temp.parcel_step(7,1,562,'delivery_failed');
select pg_temp.parcel_step(7,1,563,'returned_to_warehouse');
reset role;
select pg_temp.ok((select status='delivered' and payment_status='paid' and shipping_paise>=0
  from public.orders where id=pg_temp.order_id(1)),'parent advances only after parcel handovers and delivery');
select pg_temp.ok((select count(*)=0 from public.inventory_transactions where reference_id=pg_temp.packid(7) and transaction_type='return'),
  'return status alone does not credit stock');
select pg_temp.ok((select count(distinct tracking_number)=2 and bool_and(tracking_number like 'F18-D-%')
    from public.shipments where order_id=pg_temp.order_id(1)), 'each parcel has a unique Factory1800 tracking reference');

set role authenticated;
select pg_temp.actor(13,'aal2');
select public.core_inspect_returned_parcel(pg_temp.packid(7),pg_temp.lineid(7),
  '{"received":true,"saleable":1,"damaged":1,"quarantine":1,"missing":0,"evidence":"Physical receipt and inspection verified"}');
select public.core_inspect_returned_parcel(pg_temp.packid(7),pg_temp.lineid(7),
  '{"received":true,"saleable":1,"damaged":1,"quarantine":1,"missing":0,"evidence":"Physical receipt and inspection verified"}');
select pg_temp.actor(1);
with packages as (select parcel from jsonb_array_elements(
  public.my_storefront_order_detail(pg_temp.order_id(1))#>'{tracking,platform_packages}') parcel)
select pg_temp.ok(exists(select 1 from packages where parcel->>'id'=pg_temp.v('shipment-1-1')
  and parcel->>'latest_update'='Parcel delivered.' and parcel->>'courier'='Mysuru local'
  and not (parcel ? 'internal_remarks' or parcel ? 'charge_paise'))
  and exists(select 1 from packages where parcel->>'id'=pg_temp.v('shipment-1-2') and parcel->>'partner_reference'='LOCAL-SECOND'),
  'owner tracking is updated with only customer-safe evidence');
select pg_temp.actor(2);
select pg_temp.denied($$select public.my_storefront_order_detail(pg_temp.order_id(1))$$,'Order unavailable');
select pg_temp.denied($$select * from public.core_manual_shipment_details$$,'42501');
select pg_temp.denied($$select pg_temp.parcel_step(1,1,567,'delivered')$$,'42501');
select pg_temp.actor(1);
insert into context select 'return',(public.core_request_item_return(pg_temp.order_id(1),'Fixture item return',null,'{}',
  jsonb_build_object(pg_temp.lineid(1),1))).id;
select pg_temp.actor(12,'aal2');
select public.review_return(pg_temp.v('return')::uuid,'approved','Approved one returned item');
select pg_temp.ok(jsonb_array_length(public.core_delivery_return_options(pg_temp.v('return')::uuid))=1,'eligible delivered parcel suggests assigned partner');
select public.core_schedule_local_return(pg_temp.v('return')::uuid,pg_temp.v('partner')::uuid,'',now()+interval '1 day');
select public.admin_catalog_return_pickup(pg_temp.v('return')::uuid,'picked_up');
reset role;
select pg_temp.ok((select reverse_carrier='Mysuru local' and reverse_tracking_reference like 'F18-R-%' and reverse_picked_up_at is not null
  from public.return_requests where id=pg_temp.v('return')::uuid),'staff schedule a manual return using the assigned partner and internal reference');
select pg_temp.ok((select count(*)=1 and sum(quantity_delta)=1 from public.inventory_transactions
  where reference_id=pg_temp.packid(7) and transaction_type='return')
  and exists(select from public.core_parcel_return_inspections where package_id=pg_temp.packid(7)
    and saleable=1 and damaged=1 and quarantine=1), 'only the inspected saleable unit is credited once');

set role authenticated;
select pg_temp.actor(12,'aal2');
with saved as (select (row->>'updated_at') updated from jsonb_array_elements(
  public.core_delivery_partner_admin(null,'Mysuru local','all',1)->'rows') row)
select public.core_delivery_partner_admin(jsonb_build_object('id',pg_temp.v('partner'),'updated_at',updated,'action','deactivate')) from saved;
select pg_temp.ok(not public.core_delivery_checkout('standard','Mysuru','Karnataka','570001','cashfree'),'deactivation blocks new checkout coverage');
reset role;
select pg_temp.ok((select count(*)=2 and bool_and(provider='Mysuru local') from public.shipments where order_id=pg_temp.order_id(1)),
  'deactivation preserves existing parcel snapshots');

insert into public.shipments(order_id,package_id,provider,tracking_number,status,manual_status)
values(pg_temp.order_id(6),pg_temp.packid(6),'Historical Carrier','HISTORICAL-REF','processing','created');
insert into public.core_shipment_provider_records(shipment_id,provider_code,provider_shipment_reference,booking_state)
select id,'shiprocket','test-historical-booking','creating' from public.shipments where package_id=pg_temp.packid(6);
set role authenticated;
select pg_temp.actor(12,'aal2');
select pg_temp.ok((public.core_historical_delivery_holds()->>'forward')::int=1,'unresolved historical booking remains visible to review');
select pg_temp.denied($$select public.cashfree_reserve_refund(pg_temp.order_id(6),null,pg_temp.uid(580),pg_temp.v('total-6')::integer)$$,
  'Confirm carrier cancellation');
insert into context select 'cancel-refund',public.cashfree_reserve_refund(pg_temp.order_id(5),null,pg_temp.uid(581),pg_temp.v('total-5')::integer);
reset role;
set role service_role;
select public.cashfree_verify_refund(pg_temp.v('cancel-refund')::uuid,
  pg_temp.refund(pg_temp.v('cancel-refund')::uuid,5,'SUCCESS',pg_temp.v('total-5')::integer,'manual-paid-5'));
reset role;
select pg_temp.ok((select status='cancelled' and payment_status='refunded' from public.orders where id=pg_temp.order_id(5)),
  'ordinary unshipped Cashfree refund retains existing completion logic');

select to_regprocedure('public.core_preserve_voided_parcel_tracking()') is not null as preserve_tracking \gset
\if :preserve_tracking
-- A cancelled retired booking with recorded evidence can be voided, keeping its original tracking identifier.
update public.core_shipment_provider_records set booking_state='cancelled',provider_status='cancelled'
  where provider_shipment_reference='test-historical-booking';
update public.shipments set manual_status='cancelled' where package_id=pg_temp.packid(6);
set role authenticated;
select pg_temp.actor(13,'aal2');
select public.core_fulfilment_operation(pg_temp.order_id(6),pg_temp.uid(610),'void_package',
  jsonb_build_object('package_id',pg_temp.packid(6),'note','Fixture cancellation already reconciled'));
reset role;
select pg_temp.ok((select tracking_number='HISTORICAL-REF' and manual_status='cancelled'
  from public.shipments where package_id=pg_temp.packid(6)), 'voiding a reconciled legacy booking keeps its historical tracking number');

update public.delivery_partners set active=true where id=pg_temp.v('partner')::uuid;
set role service_role;
select public.cashfree_verify_order(pg_temp.merchant(9),pg_temp.remote(9,'PAID'),pg_temp.attempt(9,'manual-paid-9','SUCCESS'));
reset role;
set role authenticated;
select pg_temp.actor(13,'aal2');
select pg_temp.prepare(9,620,1);
select public.core_fulfilment_operation(pg_temp.order_id(9),pg_temp.uid(630),'assign_delivery_partner',pg_temp.assign(9,1));
select public.core_fulfilment_operation(pg_temp.order_id(9),pg_temp.uid(631),'void_package',
  jsonb_build_object('package_id',pg_temp.packid(9),'note','Fixture parcel repacked before collection'));
reset role;
select pg_temp.ok((select tracking_number like 'F18-D-%' and manual_status='cancelled'
  from public.shipments where package_id=pg_temp.packid(9)), 'voiding a local parcel preserves its Factory1800 reference');
\endif
