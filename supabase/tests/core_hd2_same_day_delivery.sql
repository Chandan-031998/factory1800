-- Includes HD1, LP2–LP4, canonical order and inventory regression suites.
\ir core_hd1_managed_riders.sql

-- Persist only disposable test data so the two independent checkout sessions see it.
begin;
insert into auth.users(id,email,email_confirmed_at)
select pg_temp.uid(n),'hd2-fixture-'||n||'@example.test',now() from generate_series(1100,1105) n;
insert into public.delivery_partners(id,name,contact_person,phone,email,office_address,city,state,pins,delivery_type,
  charge_paise,days_min,days_max,active,partner_kind)
values(pg_temp.uid(1110),'HD2 synthetic rider','Synthetic rider','9876543210','hd2-fixture-1100@example.test','Synthetic lane',
  'Mysuru','Karnataka',array['570001'],'local_fleet',0,1,1,true,'managed_individual_rider');
insert into public.core_logistics_applications(user_id,email,partner_id,status,profile)
values(pg_temp.uid(1100),'hd2-fixture-1100@example.test',pg_temp.uid(1110),'approved','{}');
insert into public.core_hd1_cities(id,name,state) values(pg_temp.uid(1111),'Mysuru','Karnataka');
insert into public.core_hd1_zones(id,city_id,name,pins) values(pg_temp.uid(1112),pg_temp.uid(1111),'HD2 city centre',array['570001']);
insert into public.core_hd1_hubs(id,zone_id,name,address,opens_at,closes_at)
values(pg_temp.uid(1113),pg_temp.uid(1112),'Mysuru dispatch','Synthetic pickup hub','00:00','23:59');
insert into public.core_hd1_riders(partner_id,user_id,vehicle_type,zone_id,hub_id,available)
values(pg_temp.uid(1110),pg_temp.uid(1100),'bicycle',pg_temp.uid(1112),pg_temp.uid(1113),true);
insert into public.core_lp2_enrolled_partners(partner_id) values(pg_temp.uid(1110));
update public.core_lp2_settings set enabled=true where singleton;
update public.cashfree_settings set enabled=true where singleton;
insert into public.products(id,category_id,name,slug,status,published_at)
values(pg_temp.uid(1115),pg_temp.uid(40),'Synthetic second local item','hd2-synthetic-second','published',now());
insert into public.core_fulfilment_products(product_id) values(pg_temp.uid(1115));
insert into public.product_variants(id,product_id,sku,selling_price_paise) values(pg_temp.uid(1114),pg_temp.uid(1115),'HD2-SECOND-SKU',10000);
update public.inventory set quantity_on_hand=quantity_reserved+40 where variant_id=pg_temp.uid(51);
insert into public.inventory(variant_id,quantity_on_hand) values(pg_temp.uid(1114),40);
insert into public.carts(id,user_id) select pg_temp.uid(n+20),pg_temp.uid(n) from generate_series(1101,1105) n;
insert into public.cart_items(cart_id,variant_id,quantity)
values (pg_temp.uid(1121),pg_temp.uid(51),1),(pg_temp.uid(1122),pg_temp.uid(1114),1),
  (pg_temp.uid(1123),pg_temp.uid(51),2),(pg_temp.uid(1124),pg_temp.uid(51),1),(pg_temp.uid(1125),pg_temp.uid(51),50);

set local role authenticated;
select pg_temp.actor(13,'aal2');
select pg_temp.denied($$select public.core_hd2_admin()$$,'42501');
select pg_temp.actor(12,'aal2');
select public.core_logistics_config('coverage',jsonb_build_object('method_code','standard','partner_id',pg_temp.uid(1110),
  'city','Mysuru','state','Karnataka','pin','570001','priority','primary','capability','local','prepaid',true,'active',true,'days_min',1,'days_max',1));
select public.core_hd2_admin('origin',jsonb_build_object('sku','PHASE3-41','hub_id',pg_temp.uid(1113),'preparation_minutes',5,'enabled',true));
select public.core_hd2_admin('origin',jsonb_build_object('sku','HD2-SECOND-SKU','hub_id',pg_temp.uid(1113),'preparation_minutes',5,'enabled',true));
select public.core_hd2_admin('limit',jsonb_build_object('id',pg_temp.uid(1110),'max_active',2));
insert into context select 'hd2-lane',public.core_hd2_admin('lane',jsonb_build_object(
  'hub_id',pg_temp.uid(1113),'method_code','standard','cutoff','22:00','window_start','22:45','window_end','23:58',
  'enabled',true,'next_day',true,'capacity',1,'charge_paise',3500,'free_threshold_paise',20000,'rider_fee_paise',5000))->>'id';
select pg_temp.actor(1101);
select pg_temp.denied($$select * from public.core_hd2_reservations$$,'42501');
select pg_temp.ok(public.core_hd2_checkout_offer(null,'standard',null,pg_temp.address()||'{"postal_code":"560001"}') is null,
  'unsupported PIN receives no local window');
select pg_temp.ok(public.core_hd2_checkout_offer(null,'standard',null,pg_temp.address()||'{"city":"Bengaluru"}') is null,
  'incorrect city receives no local window');
select pg_temp.actor(1105);
select pg_temp.ok(public.core_hd2_checkout_offer(null,'standard',null,pg_temp.address()) is null,'stock shortage suppresses a local delivery offer');
reset role;
select pg_temp.ok((select starts_at::date='2026-12-24'::date from public.core_hd2_candidate(
  jsonb_build_array(jsonb_build_object('variant_id',pg_temp.uid(51),'quantity',1)), 'standard', pg_temp.address(),
  '2026-12-23 22:01+05:30')), 'expired cutoff offers the approved next local date');
update public.core_hd2_lanes set next_day=false;
select pg_temp.ok(not exists(select from public.core_hd2_candidate(
  jsonb_build_array(jsonb_build_object('variant_id',pg_temp.uid(51),'quantity',1)), 'standard', pg_temp.address(),
  '2026-12-23 22:01+05:30')), 'expired cutoff returns no window without an approved alternative');
update public.core_hd2_lanes set next_day=true;
update public.core_hd2_variant_origins set preparation_minutes=1440 where variant_id=pg_temp.uid(51);
select pg_temp.ok(not exists(select from public.core_hd2_candidate(
  jsonb_build_array(jsonb_build_object('variant_id',pg_temp.uid(51),'quantity',1)), 'standard', pg_temp.address(),
  '2026-12-23 20:30+05:30',pg_temp.v('hd2-lane')::uuid,'2026-12-23 22:45+05:30')),
  'preparation and payment hold must both fit before the delivery window');
update public.core_hd2_variant_origins set preparation_minutes=5 where variant_id=pg_temp.uid(51);
update public.core_hd2_variant_origins set enabled=false where variant_id=pg_temp.uid(1114);
set local role authenticated;
select pg_temp.actor(1102);
select pg_temp.ok(public.core_hd2_checkout_offer(null,'standard',null,pg_temp.address()) is null,
  'unconfirmed local-origin stock cannot be offered');
reset role;
update public.core_hd2_variant_origins set enabled=true where variant_id=pg_temp.uid(1114);
update public.core_hd1_riders set available=false where partner_id=pg_temp.uid(1110);
set local role authenticated;
select pg_temp.actor(1101);
select pg_temp.ok(public.core_hd2_checkout_offer(null,'standard',null,pg_temp.address()) is null,'no available rider suppresses the offer');
reset role;
update public.core_hd1_riders set available=true where partner_id=pg_temp.uid(1110);
set local role authenticated;
select pg_temp.actor(1101);
insert into context select 'hd2-quote-a',public.core_hd2_checkout_offer(null,'standard',null,pg_temp.address())::text;
select pg_temp.ok((pg_temp.v('hd2-quote-a')::jsonb->>'shipping_paise')::int=3500,'local quote uses the configured delivery charge');
select pg_temp.actor(1102);
insert into context select 'hd2-quote-b',public.core_hd2_checkout_offer(null,'standard',null,pg_temp.address())::text;
commit;

-- Each buyer uses a distinct SKU, so the checkout race is decided by capacity,
-- not by two requests contending for the same inventory row.
do $$
declare connection text:=format('host=%s port=%s dbname=%s',current_setting('unix_socket_directories'),current_setting('port'),current_database());
  buyer_a text:=format('select public.cashfree_start_checkout(%L,%L,%L)',pg_temp.uid(1101),'hd2-fixture-race-a',
    jsonb_build_object('shipping_address',pg_temp.address(),'checkout_terms',pg_temp.v('hd2-quote-a')::jsonb->'checkout_terms'));
  buyer_b text:=format('select public.cashfree_start_checkout(%L,%L,%L)',pg_temp.uid(1102),'hd2-fixture-race-b',
    jsonb_build_object('shipping_address',pg_temp.address(),'checkout_terms',pg_temp.v('hd2-quote-b')::jsonb->'checkout_terms'));
  accepted uuid;
  failed boolean:=false;
begin
  perform dblink_connect('hd2_a',connection);
  perform dblink_connect('hd2_b',connection);
  perform dblink_exec('hd2_a','begin');
  select id into strict accepted from dblink('hd2_a',buyer_a) as t(id uuid);
  perform dblink_send_query('hd2_b',buyer_b);
  perform pg_sleep(0.12);
  if dblink_is_busy('hd2_b')<>1 then raise exception 'Competing checkout did not wait for capacity'; end if;
  perform dblink_exec('hd2_a','commit');
  begin
    perform id from dblink_get_result('hd2_b') as t(id uuid);
  exception when others then
    if sqlerrm not like '%delivery window is no longer available%' then raise; end if;
    failed:=true;
  end;
  perform dblink_disconnect('hd2_a');
  perform dblink_disconnect('hd2_b');
  perform pg_temp.ok(failed,'competing checkout is rejected after the first commitment');
  insert into context values('order-1101',accepted::text);
end
$$;
select pg_temp.ok((select count(*)=1 from public.core_hd2_reservations where released_at is null),
  'two simultaneous checkouts cannot reserve the last slot');
select pg_temp.ok(not exists(select from public.orders where user_id=pg_temp.uid(1102)) and
  (select quantity_reserved=0 from public.inventory where variant_id=pg_temp.uid(1114)),
  'the rejected transaction creates no order and reserves no stock');
set role service_role;
select pg_temp.ok(public.cashfree_start_checkout(pg_temp.uid(1101),'hd2-fixture-race-a',
  jsonb_build_object('shipping_address',pg_temp.address(),'checkout_terms',pg_temp.v('hd2-quote-a')::jsonb->'checkout_terms'))=pg_temp.order_id(1101),
  'same request key returns the same reservation while the window is full');
reset role;
update public.orders set expires_at=now()-interval '1 minute' where id=pg_temp.order_id(1101);
set role service_role;
select pg_temp.ok(public.cashfree_note_missing_provider(pg_temp.merchant(1101))='expired','canonical unpaid expiry releases the hold');
reset role;
select pg_temp.ok((select released_at is not null from public.core_hd2_reservations where order_id=pg_temp.order_id(1101)),
  'payment expiry releases delivery capacity without deleting the promise');
set role authenticated;
select pg_temp.actor(1103);
insert into context select 'hd2-quote-c',public.core_hd2_checkout_offer(null,'standard',null,pg_temp.address())::text;
select pg_temp.ok((pg_temp.v('hd2-quote-c')::jsonb->>'shipping_paise')::int=0,'free threshold applies to the recalculated basket');
reset role;
set role service_role;
insert into context select 'order-1103',public.cashfree_start_checkout(pg_temp.uid(1103),'hd2-fixture-multi',
  jsonb_build_object('shipping_address',pg_temp.address(),'checkout_terms',pg_temp.v('hd2-quote-c')::jsonb->'checkout_terms'));
insert into context values('total-1103',pg_temp.v('hd2-quote-c')::jsonb->>'total_paise');
select public.cashfree_verify_order(pg_temp.merchant(1103),pg_temp.remote(1103,'PAID'),pg_temp.attempt(1103,'hd2-local-paid','SUCCESS'));
reset role;
update public.core_hd2_lanes set rider_fee_paise=9000 where id=pg_temp.v('hd2-lane')::uuid;
select pg_temp.ok((select rider_fee_paise=5000 from public.core_hd2_reservations where order_id=pg_temp.order_id(1103)),
  'configuration edits preserve the promised order fee');
set role authenticated;
select pg_temp.actor(1103);
select pg_temp.ok(public.my_storefront_order_detail(pg_temp.order_id(1103))#>>'{tracking,delivery_promise,starts_at}'
  =pg_temp.v('hd2-quote-c')::jsonb#>>'{delivery_promise,starts_at}','owner tracking exposes the immutable accepted window');
select pg_temp.actor(1104);
select pg_temp.denied($$select public.my_storefront_order_detail(pg_temp.order_id(1103))$$,'Order unavailable');
select pg_temp.actor(13,'aal2');
select pg_temp.prepare(1103,1190,2);
select pg_temp.denied($$select public.core_fulfilment_operation(pg_temp.order_id(1103),pg_temp.uid(1195),'assign_delivery_partner',
  pg_temp.assign(1103,1,pg_temp.uid(751))||'{"pickup_location":"Mysuru dispatch"}')$$,'PT409');
insert into context select 'shipment-1103-1',public.core_fulfilment_operation(pg_temp.order_id(1103),pg_temp.uid(1196),'assign_delivery_partner',
  pg_temp.assign(1103,1,pg_temp.uid(1110))||'{"pickup_location":"Mysuru dispatch"}')->>'shipment_id';
insert into context select 'shipment-1103-2',public.core_fulfilment_operation(pg_temp.order_id(1103),pg_temp.uid(1197),'assign_delivery_partner',
  pg_temp.assign(1103,2,pg_temp.uid(1110))||'{"pickup_location":"Mysuru dispatch"}')->>'shipment_id';
reset role;
select pg_temp.ok(public.core_hd2_rider_load(pg_temp.uid(1110))=1,'two parcels for a promised order consume one rider job');
set role authenticated;
select pg_temp.actor(12,'aal2');
select public.core_hd2_admin('limit',jsonb_build_object('id',pg_temp.uid(1110),'max_active',1));
select pg_temp.actor(13,'aal2');
select pg_temp.denied($$select public.core_fulfilment_operation(pg_temp.order_id(19),pg_temp.uid(1198),'assign_delivery_partner',
  pg_temp.assign(19,1,pg_temp.uid(1110))||'{"pickup_location":"Mysuru dispatch","note":"Synthetic rider overload attempt"}')$$,
  'Rider has reached the active job limit');

create function pg_temp.hd2_complete(parcel integer,serial integer) returns void language plpgsql as $$
begin
  perform pg_temp.actor(13,'aal2');
  insert into context select 'lp2-assignment-1103-'||parcel,
    public.core_lp2_admin_history(pg_temp.shipment(1103,parcel))#>>'{0,id}';
  perform pg_temp.actor(1100,'aal2');
  perform public.core_lp2_act(pg_temp.assignment(1103,parcel),pg_temp.uid(serial),'accept',0);
  perform pg_temp.actor(13,'aal2');
  perform pg_temp.parcel_step(1103,parcel,serial+1,'ready_for_handover');
  perform pg_temp.parcel_step(1103,parcel,serial+2,'handed_over');
  perform pg_temp.actor(1100,'aal2');
  perform public.core_lp2_act(pg_temp.assignment(1103,parcel),pg_temp.uid(serial+3),'in_transit',1);
  perform public.core_lp2_act(pg_temp.assignment(1103,parcel),pg_temp.uid(serial+4),'out_for_delivery',2);
  insert into storage.objects(bucket_id,name,metadata)
  values('logistics-evidence',pg_temp.evidence('proof',pg_temp.assignment(1103,parcel),serial+5,1100),'{"mimetype":"image/jpeg","size":50}');
  perform public.core_lp3_action(pg_temp.assignment(1103,parcel),'proof',pg_temp.uid(serial+6),'submit',0,
    pg_temp.proof(pg_temp.assignment(1103,parcel),serial+5)||jsonb_build_object(
      'evidence_path',pg_temp.evidence('proof',pg_temp.assignment(1103,parcel),serial+5,1100)));
  perform pg_temp.actor(13,'aal2');
  perform public.core_lp3_action(pg_temp.lp3_case('proof',pg_temp.shipment(1103,parcel)),
    'proof',pg_temp.uid(serial+7),'approve',1,'{"note":"Confirmed synthetic delivery"}');
end
$$;
select pg_temp.hd2_complete(1,1200);
reset role;
select pg_temp.ok((select released_at is null from public.core_hd2_reservations where order_id=pg_temp.order_id(1103)),
  'one parcel completion does not release the order job');
select pg_temp.ok((select charge_paise=0 from public.core_manual_shipment_details where shipment_id=pg_temp.shipment(1103,1)),
  'the rider fee does not accrue on partial delivery');
set role authenticated;
select pg_temp.hd2_complete(2,1210);
reset role;
select pg_temp.ok((select sum(charge_paise)=5000 from public.core_manual_shipment_details
  where shipment_id in(pg_temp.shipment(1103,1),pg_temp.shipment(1103,2))), 'two parcels earn the reserved fee only once');
select pg_temp.ok(public.core_hd2_rider_load(pg_temp.uid(1110))=0 and
  (select released_at is not null from public.core_hd2_reservations where order_id=pg_temp.order_id(1103)),
  'complete fulfilment releases the order job without changing historical promise');

set role authenticated;
select pg_temp.actor(1104);
insert into context select 'hd2-quote-d',public.core_hd2_checkout_offer(null,'standard',null,pg_temp.address())::text;
reset role;
set role service_role;
insert into context select 'order-1104',public.cashfree_start_checkout(pg_temp.uid(1104),'hd2-fixture-cancel',
  jsonb_build_object('shipping_address',pg_temp.address(),'checkout_terms',pg_temp.v('hd2-quote-d')::jsonb->'checkout_terms'));
insert into context values('total-1104',pg_temp.v('hd2-quote-d')::jsonb->>'total_paise');
select public.cashfree_verify_order(pg_temp.merchant(1104),pg_temp.remote(1104,'PAID'),pg_temp.attempt(1104,'hd2-local-cancel','SUCCESS'));
reset role;
set role authenticated;
select pg_temp.actor(12,'aal2');
insert into context select 'hd2-refund',public.cashfree_reserve_refund(pg_temp.order_id(1104),null,pg_temp.uid(1220),pg_temp.v('total-1104')::integer);
reset role;
set role service_role;
select public.cashfree_verify_refund(pg_temp.v('hd2-refund')::uuid,
  pg_temp.refund(pg_temp.v('hd2-refund')::uuid,1104,'SUCCESS',pg_temp.v('total-1104')::integer,'hd2-local-cancel'));
reset role;
select pg_temp.ok((select r.released_at is not null and o.inventory_released_at is not null
  from public.core_hd2_reservations r join public.orders o on o.id=r.order_id
  where r.order_id=pg_temp.order_id(1104)), 'verified cancellation releases both inventory and the delivery reservation');

set role authenticated;
select pg_temp.actor(1102);
insert into context select 'hd2-quote-final',public.core_hd2_checkout_offer(null,'standard',null,pg_temp.address())::text;
reset role;
do $$
declare connection text:=format('host=%s port=%s dbname=%s',current_setting('unix_socket_directories'),current_setting('port'),current_database());
  checkout text:=format('select public.cashfree_start_checkout(%L,%L,%L)',pg_temp.uid(1102),'hd2-fixture-race-staff',
    jsonb_build_object('shipping_address',pg_temp.address(),'checkout_terms',pg_temp.v('hd2-quote-final')::jsonb->'checkout_terms'));
  assignment text:=format('select public.core_fulfilment_operation(%L,%L,%L,%L)',pg_temp.order_id(19),pg_temp.uid(1230),
    'assign_delivery_partner',pg_temp.assign(19,1,pg_temp.uid(1110))||
      '{"pickup_location":"Mysuru dispatch","note":"Synthetic concurrent staff assignment"}');
  failed boolean:=false;
begin
  perform dblink_connect('hd2_checkout',connection);
  perform dblink_connect('hd2_staff',connection);
  perform dblink_exec('hd2_checkout','begin');
  perform id from dblink('hd2_checkout',checkout) as t(id uuid);
  perform dblink_exec('hd2_staff',format('set request.jwt.claim.sub = %L',pg_temp.uid(13)));
  perform dblink_exec('hd2_staff',format('set request.jwt.claims = %L',jsonb_build_object('sub',pg_temp.uid(13),'aal','aal2')));
  perform dblink_exec('hd2_staff','set role authenticated');
  perform dblink_send_query('hd2_staff',assignment);
  perform pg_sleep(0.12);
  if dblink_is_busy('hd2_staff')<>1 then raise exception 'Staff assignment did not wait for the capacity decision'; end if;
  perform dblink_exec('hd2_checkout','commit');
  begin
    perform result from dblink_get_result('hd2_staff') as t(result jsonb);
  exception when others then
    if sqlerrm not like '%Rider has reached the active job limit%' then raise; end if;
    failed:=true;
  end;
  perform dblink_disconnect('hd2_checkout');
  perform dblink_disconnect('hd2_staff');
  perform pg_temp.ok(failed,'parallel staff assignment cannot overbook the rider reserved during checkout');
end
$$;
select pg_temp.ok(public.core_hd2_rider_load(pg_temp.uid(1110))=1,'the concurrent checkout and staff assignment consume at most one job');
