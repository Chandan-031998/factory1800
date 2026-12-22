-- Reuse the locally verified LP1/dispatch fixtures and disposable fact18_manual_* database guard.
\ir core_manual_delivery.sql

create function pg_temp.assignment(n integer,parcel integer default 1) returns uuid language sql as $$
  select pg_temp.v('lp2-assignment-'||n||'-'||parcel)::uuid
$$;
update auth.users set email_confirmed_at=now() where id in(pg_temp.uid(10),pg_temp.uid(11));
insert into public.delivery_partners(id,name,contact_person,phone,office_address,city,state,pins,delivery_type,charge_paise,days_min,days_max)
values(pg_temp.uid(751),'LP2 alternate partner','Synthetic contact','9876543210','Fixture dispatch lane','Mysuru','Karnataka',
  array['570001'],'local_fleet',500,1,4);
insert into public.core_logistics_applications(user_id,email,partner_id,status,profile)
select u.id,u.email,case when u.id=pg_temp.uid(10) then pg_temp.v('partner')::uuid else pg_temp.uid(751) end,'approved','{}'
from auth.users u where u.id in(pg_temp.uid(10),pg_temp.uid(11));
update public.core_logistics_preferences set require_handover_evidence=false where singleton;
set role authenticated;
select pg_temp.actor(12);
select pg_temp.denied($$select public.core_logistics_portal_rollout(desired=>true)$$,'42501');
select pg_temp.actor(10,'aal2');
select pg_temp.denied($$select public.core_logistics_portal_rollout(pg_temp.v('partner')::uuid,true)$$,'42501');
select pg_temp.actor(12,'aal2');
select pg_temp.ok(public.core_logistics_portal_rollout(pg_temp.v('partner')::uuid) @>
  '{"pilot_enabled":false,"partner_enrolled":false,"partner_eligible":true}','an approved active partner can be enrolled in Admin');
select pg_temp.denied($$select public.core_logistics_portal_rollout(pg_temp.uid(999),true)$$,'PT409');
select pg_temp.ok(public.core_logistics_portal_rollout(pg_temp.v('partner')::uuid,true) @>
  '{"pilot_enabled":false,"partner_enrolled":true}','Admin can enroll a partner while the pilot stays off');
select public.core_logistics_portal_rollout(pg_temp.v('partner')::uuid,true);
select pg_temp.actor(10,'aal2');
select pg_temp.ok(not public.core_lp2_access(),'operational rollout defaults to disabled even for an approved and enrolled partner');
select pg_temp.denied($$select public.core_lp2_shipments()$$,'42501');
select pg_temp.actor(12,'aal2');
select pg_temp.ok(public.core_logistics_portal_rollout(desired=>true) @>
  '{"pilot_enabled":true}','Admin can enable the portal pilot');
select pg_temp.actor(11,'aal2');
select pg_temp.ok(not public.core_lp2_access(),'an approved partner cannot operate until enrolled');
select pg_temp.actor(12,'aal2');
select public.core_logistics_portal_rollout(pg_temp.uid(751),true);
select pg_temp.actor(10,'aal2');
select pg_temp.ok(public.core_lp2_access(),'enrolled partner with MFA sees operational pages');
select pg_temp.actor(10);
select pg_temp.denied($$select public.core_lp2_shipments()$$,'42501');
select pg_temp.actor(12,'aal2');
select public.core_logistics_config('coverage',jsonb_build_object('method_code','standard','partner_id',pg_temp.uid(751),
  'city','Mysuru','state','Karnataka','pin','570001','priority','backup','capability','local','prepaid',true,'active',true,'days_min',1,'days_max',4));
select pg_temp.actor(13,'aal2');
select pg_temp.denied($$select pg_temp.prepare(2,755,1)$$,'confirmed');
reset role;
set role service_role;
select public.cashfree_verify_order(pg_temp.merchant(2),pg_temp.remote(2,'PAID'),pg_temp.attempt(2,'lp2-verified-2','SUCCESS'));
reset role;
set role authenticated;
select pg_temp.actor(13,'aal2');
select pg_temp.denied($$select public.core_fulfilment_operation(pg_temp.order_id(2),pg_temp.uid(756),'assign_delivery_partner','{}')$$,'Active package required');
select pg_temp.prepare(2,760,1);
insert into context select 'shipment-2-1',public.core_fulfilment_operation(pg_temp.order_id(2),pg_temp.uid(764),'assign_delivery_partner',
  pg_temp.assign(2,1)||'{"pickup_location":"Mysuru dispatch","partner_instructions":"Use the collection entrance."}')->>'shipment_id';
insert into context select 'lp2-assignment-2-1',public.core_lp2_admin_history(pg_temp.shipment(2))#>>'{0,id}';
select pg_temp.ok((public.core_logistics_read('dispatch',assignment=>'new')->>'count')::int>=1,'Admin can filter parcels awaiting partner response');
select pg_temp.actor(11,'aal2');
select pg_temp.ok((public.core_lp2_shipments(target=>pg_temp.assignment(2))->>'count')::int=0,'another partner cannot read the assignment');
select pg_temp.denied($$select public.core_lp2_act(pg_temp.assignment(2),pg_temp.uid(770),'accept',0)$$,'PT404');
select pg_temp.actor(10,'aal2');
select pg_temp.ok((public.core_lp2_shipments(target=>pg_temp.assignment(2))#>>'{rows,0,instructions}')='Use the collection entrance.'
  and public.core_lp2_shipments(target=>pg_temp.assignment(2))#>'{rows,0,recipient}'='null'::jsonb,
  'assigned partner sees operational instructions without pre-handover contact information');
select pg_temp.denied($$select public.core_lp2_act(pg_temp.assignment(2),pg_temp.uid(771),'decline',0,'{"note":"no"}')$$,'decline reason');
select public.core_lp2_act(pg_temp.assignment(2),pg_temp.uid(771),'decline',0,'{"note":"Synthetic route unavailable"}');
select pg_temp.ok((public.core_lp2_shipments(queue=>'declined',target=>pg_temp.assignment(2))->>'count')::int=1,'declined assignment remains in its partner history');
select pg_temp.actor(13,'aal2');
select pg_temp.ok(public.core_lp2_admin_history(pg_temp.shipment(2))#>>'{0,decline_reason}'='Synthetic route unavailable',
  'Admin reads the decline reason from the same parcel');
select pg_temp.ok(public.core_fulfilment_operation(pg_temp.order_id(2),pg_temp.uid(772),'assign_delivery_partner',
  pg_temp.assign(2,1,pg_temp.uid(751))||'{"pickup_location":"Mysuru dispatch","note":"Reassign declined parcel"}')->>'shipment_id'=pg_temp.v('shipment-2-1'),
  'Admin reassigns the existing shipment and preserves its reference');
insert into context select 'lp2-assignment-2-2',public.core_lp2_admin_history(pg_temp.shipment(2))#>>'{0,id}';
select pg_temp.actor(10,'aal2');
select pg_temp.denied($$select public.core_lp2_act(pg_temp.assignment(2),pg_temp.uid(773),'accept',1)$$,'PT409');
select pg_temp.ok(public.core_lp2_shipments(target=>pg_temp.assignment(2))#>>'{rows,0,status}'='reassigned'
  and public.core_lp2_shipments(target=>pg_temp.assignment(2))#>'{rows,0,recipient}'='null'::jsonb,
  'old assignment remains as redacted history');
select pg_temp.actor(11,'aal2');
select public.core_lp2_act(pg_temp.assignment(2,2),pg_temp.uid(774),'accept',0);
select pg_temp.ok((public.core_lp2_act(pg_temp.assignment(2,2),pg_temp.uid(774),'accept',0)->>'revision')::int=1,
  'identical acceptance retry replays the original result');
select pg_temp.denied($$select public.core_lp2_act(pg_temp.assignment(2,2),pg_temp.uid(774),'decline',0)$$,'PT409');
select public.core_lp2_act(pg_temp.assignment(2,2),pg_temp.uid(775),'available',1,jsonb_build_object('pickup_at',now()+interval '3 hours'));
select public.core_lp2_act(pg_temp.assignment(2,2),pg_temp.uid(776),'delay',2,'{"note":"Synthetic traffic delay"}');
select pg_temp.denied($$select public.core_lp2_act(pg_temp.assignment(2,2),pg_temp.uid(777),'acknowledge',3)$$,'ready for handover');
select pg_temp.denied($$select public.core_lp2_act(pg_temp.assignment(2,2),pg_temp.uid(778),'in_transit',3)$$,'Physical handover');
select pg_temp.actor(13,'aal2');
select pg_temp.parcel_step(2,1,779,'ready_for_handover');
select pg_temp.actor(11,'aal2');
select public.core_lp2_act(pg_temp.assignment(2,2),pg_temp.uid(777),'acknowledge',3,'{"note":"Synthetic driver at counter"}');
select pg_temp.ok((public.core_lp2_act(pg_temp.assignment(2,2),pg_temp.uid(777),'acknowledge',3,'{"note":"Synthetic driver at counter"}')->>'revision')::int=4,
  'pickup acknowledgement is idempotent');
select pg_temp.denied($$select public.core_lp2_act(pg_temp.assignment(2,2),pg_temp.uid(780),'acknowledge',4)$$,'ready for handover');
reset role;
select pg_temp.ok(not exists(select from public.inventory_transactions where reference_id=pg_temp.packid(2) and transaction_type='sale'),
  'partner acknowledgement never commits inventory');
set role authenticated;
select pg_temp.actor(13,'aal2');
select pg_temp.parcel_step(2,1,781,'handed_over');
select pg_temp.parcel_step(2,1,781,'handed_over');
select pg_temp.actor(11,'aal2');
select pg_temp.ok(public.core_lp2_shipments(target=>pg_temp.assignment(2,2))#>>'{rows,0,recipient,line1}' is not null,
  'active accepted assignment exposes the delivery address after verified handover');
select pg_temp.denied($$select public.core_lp2_act(pg_temp.assignment(2,2),pg_temp.uid(782),'out_for_delivery',4)$$,'next valid');
select public.core_lp2_act(pg_temp.assignment(2,2),pg_temp.uid(783),'picked_up',4);
select public.core_lp2_act(pg_temp.assignment(2,2),pg_temp.uid(784),'in_transit',5);
select public.core_lp2_act(pg_temp.assignment(2,2),pg_temp.uid(785),'out_for_delivery',6);
select pg_temp.denied($$select public.core_lp2_act(pg_temp.assignment(2,2),pg_temp.uid(786),'delivered',7)$$,'Unknown assignment action');
select pg_temp.denied($$select public.core_fulfilment_operation(pg_temp.order_id(2),pg_temp.uid(786),'shipment_status','{}')$$,'42501');
select pg_temp.actor(2);
select pg_temp.ok(public.my_storefront_order_detail(pg_temp.order_id(2))#>>'{tracking,platform_packages,0,status}'='out_for_delivery'
  and public.my_storefront_order_detail(pg_temp.order_id(2))#>>'{tracking,platform_packages,0,latest_update_source}'='partner'
  and (public.my_storefront_order_detail(pg_temp.order_id(2))#>'{tracking,platform_packages,0,timeline}') @> '[{"status":"picked_up","source":"partner"}]'::jsonb,
  'buyer sees the synchronized parcel status and partner-attributed timeline');
select pg_temp.ok(public.my_storefront_order_detail(pg_temp.order_id(2))::text not like '%Synthetic driver at counter%',
  'pickup evidence stays private');
select pg_temp.actor(5);
select pg_temp.denied($$select public.my_storefront_order_detail(pg_temp.order_id(2))$$,'Order unavailable');
select pg_temp.actor(13,'aal2');
select pg_temp.ok(public.core_lp2_admin_history(pg_temp.shipment(2))#>>'{0,updates,0,action}'='out_for_delivery'
  and public.core_lp2_admin_history(pg_temp.shipment(2))#>>'{0,updates,0,actor}'=pg_temp.uid(11)::text
  and (public.core_logistics_read('all',milestone=>'out_for_delivery',assignment=>'acknowledged')->>'count')::int>=1,
  'Admin sees the partner milestone, actor and acknowledgement in the existing logistics workspace');
select pg_temp.parcel_step(2,1,787,'delivered');
select pg_temp.actor(11,'aal2');
select pg_temp.ok(public.core_lp2_shipments(queue=>'completed',target=>pg_temp.assignment(2,2))#>'{rows,0,recipient}'='null'::jsonb,
  'completion redacts recipient contact and address');
reset role;
select pg_temp.ok((select count(*)=1 from public.inventory_transactions where reference_id=pg_temp.packid(2) and transaction_type='sale'),
  'physical handover commits stock exactly once across partner and staff events');
update public.delivery_partners set active=false,suspended_at=now() where id=pg_temp.uid(751);
set role authenticated;
select pg_temp.actor(11,'aal2');
select pg_temp.denied($$select public.core_lp2_shipments()$$,'42501');
select pg_temp.denied($$select public.core_lp2_act(pg_temp.assignment(2,2),pg_temp.uid(785),'out_for_delivery',6)$$,'42501');
reset role;

-- Two partners can independently handle different parcels from one buyer order.
update public.delivery_partners set active=true,suspended_at=null where id=pg_temp.uid(751);
insert into auth.users(id,email) values(pg_temp.uid(16),'lp2-multi-buyer@example.test');
insert into public.carts(id,user_id) values(pg_temp.uid(691),pg_temp.uid(16));
insert into public.cart_items(cart_id,variant_id,quantity) values(pg_temp.uid(691),pg_temp.uid(51),2);
set role authenticated;
select pg_temp.actor(16);
insert into context select 'lp2-multi-quote',public.core_logistics_quote(null,'standard',null,pg_temp.address())::text;
insert into context select 'total-16',pg_temp.v('lp2-multi-quote')::jsonb->>'total_paise';
reset role;
set role service_role;
insert into context select 'order-16',public.cashfree_start_checkout(pg_temp.uid(16),'lp2-multi-16',
  jsonb_build_object('shipping_address',pg_temp.address(),'checkout_terms',pg_temp.v('lp2-multi-quote')::jsonb->'checkout_terms'));
select public.cashfree_verify_order(pg_temp.merchant(16),pg_temp.remote(16,'PAID'),pg_temp.attempt(16,'lp2-verified-16','SUCCESS'));
reset role;
set role authenticated;
select pg_temp.actor(13,'aal2');
select pg_temp.prepare(16,805,2);
insert into context select 'shipment-16-1',public.core_fulfilment_operation(pg_temp.order_id(16),pg_temp.uid(810),
  'assign_delivery_partner',pg_temp.assign(16,1)||'{"pickup_location":"Mysuru dispatch"}')->>'shipment_id';
insert into context select 'shipment-16-2',public.core_fulfilment_operation(pg_temp.order_id(16),pg_temp.uid(811),
  'assign_delivery_partner',pg_temp.assign(16,2,pg_temp.uid(751))||'{"pickup_location":"Mysuru dispatch"}')->>'shipment_id';
insert into context select 'lp2-assignment-16-1',public.core_lp2_admin_history(pg_temp.shipment(16,1))#>>'{0,id}';
insert into context select 'lp2-assignment-16-2',public.core_lp2_admin_history(pg_temp.shipment(16,2))#>>'{0,id}';
select pg_temp.actor(10,'aal2');
select pg_temp.ok((public.core_lp2_shipments(target=>pg_temp.assignment(16,1))->>'count')::int=1
  and (public.core_lp2_shipments(target=>pg_temp.assignment(16,2))->>'count')::int=0,
  'a partner sees only their own parcel when one order has multiple parcels');
select public.core_lp2_act(pg_temp.assignment(16,1),pg_temp.uid(812),'accept',0);
select pg_temp.actor(11,'aal2');
select pg_temp.ok(public.core_lp2_shipments(target=>pg_temp.assignment(16,2))#>>'{rows,0,response}'='new',
  'acceptance of one parcel leaves the other parcel awaiting response');
reset role;

-- Hold the Admin reassignment transaction open while the old partner's acceptance waits.
do $$
declare connection text:=format('host=%s port=%s dbname=%s',current_setting('unix_socket_directories'),current_setting('port'),current_database());
  accepting text:=format('select public.core_lp2_act(%L,%L,%L,0)',pg_temp.assignment(16,2),pg_temp.uid(820),'accept');
  reassigning text:=format('select public.core_fulfilment_operation(%L,%L,%L,%L)',pg_temp.order_id(16),pg_temp.uid(821),
    'assign_delivery_partner',pg_temp.assign(16,2)||'{"pickup_location":"Mysuru dispatch","note":"Synthetic route change"}');
  waiting boolean; applied jsonb;
begin
  perform dblink_connect('lp2_admin',connection);
  perform dblink_connect('lp2_partner',connection);
  perform dblink_exec('lp2_admin','set role authenticated');
  perform dblink_exec('lp2_partner','set role authenticated');
  perform dblink_exec('lp2_admin',format('set request.jwt.claims=%L',jsonb_build_object('sub',pg_temp.uid(13),'aal','aal2')));
  perform dblink_exec('lp2_partner',format('set request.jwt.claims=%L',jsonb_build_object('sub',pg_temp.uid(11),'aal','aal2')));
  perform dblink_exec('lp2_admin','begin');
  select answer into applied from dblink('lp2_admin',reassigning) as result(answer jsonb);
  perform pg_temp.ok(applied->>'shipment_id'=pg_temp.shipment(16,2)::text,'concurrent reassignment keeps the same shipment');
  perform dblink_send_query('lp2_partner',accepting);
  for n in 1..100 loop
    select exists(select 1 from pg_stat_activity where query=accepting and cardinality(pg_blocking_pids(pid))>0) into waiting;
    exit when waiting;
    perform pg_sleep(.02);
    perform pg_stat_clear_snapshot();
  end loop;
  raise notice '%',pg_temp.ok(waiting,'partner acceptance waits on the Admin order lock');
  perform dblink_exec('lp2_admin','commit');
  raise notice '%',pg_temp.denied($query$select * from dblink_get_result('lp2_partner') as result(answer jsonb)$query$,'PT409');
  perform dblink_disconnect('lp2_partner');
  perform dblink_disconnect('lp2_admin');
end $$;
set role authenticated;
select pg_temp.actor(13,'aal2');
select pg_temp.parcel_step(16,1,813,'ready_for_handover');
select pg_temp.parcel_step(16,1,814,'handed_over');
select pg_temp.actor(10,'aal2');
select public.core_lp2_act(pg_temp.assignment(16,1),pg_temp.uid(815),'in_transit',1);
select pg_temp.actor(16);
select pg_temp.ok(jsonb_array_length(public.my_storefront_order_detail(pg_temp.order_id(16))#>'{tracking,platform_packages}')=2
  and (public.my_storefront_order_detail(pg_temp.order_id(16))#>'{tracking,platform_packages}') @> '[{"status":"in_transit"}]'::jsonb,
  'customer tracking retains separate parcels during partial dispatch');
reset role;

set role service_role;
select public.cashfree_verify_order(pg_temp.merchant(3),pg_temp.remote(3,'PAID'),pg_temp.attempt(3,'lp2-verified-3','SUCCESS'));
reset role;
set role authenticated;
select pg_temp.actor(13,'aal2');
select pg_temp.prepare(3,830,1);
insert into context select 'shipment-3-1',public.core_fulfilment_operation(pg_temp.order_id(3),pg_temp.uid(834),
  'assign_delivery_partner',pg_temp.assign(3,1)||'{"pickup_location":"Mysuru dispatch"}')->>'shipment_id';
insert into context select 'lp2-assignment-3-1',public.core_lp2_admin_history(pg_temp.shipment(3))#>>'{0,id}';
select public.core_fulfilment_operation(pg_temp.order_id(3),pg_temp.uid(835),'void_package',
  jsonb_build_object('package_id',pg_temp.packid(3),'note','Synthetic unshipped parcel cancelled'));
select pg_temp.actor(10,'aal2');
select pg_temp.denied($$select public.core_lp2_act(pg_temp.assignment(3),pg_temp.uid(836),'accept',0)$$,'PT409');
select pg_temp.ok(public.core_lp2_shipments(queue=>'completed',target=>pg_temp.assignment(3))#>>'{rows,0,status}'='cancelled'
  and public.core_lp2_shipments(queue=>'completed',target=>pg_temp.assignment(3))#>'{rows,0,recipient}'='null'::jsonb,
  'voided parcels remain visible in redacted partner history and cannot be accepted');
reset role;
begin;
set local role authenticated;
select pg_temp.actor(12,'aal2');
select public.core_logistics_portal_rollout(pg_temp.v('partner')::uuid,false);
select pg_temp.actor(10,'aal2');
select pg_temp.ok(not public.core_lp2_access(),'removing enrollment revokes portal access');
select pg_temp.actor(11,'aal2');
select pg_temp.ok(public.core_lp2_access(),'removing enrollment does not revoke access for another partner');
select pg_temp.actor(12,'aal2');
select public.core_logistics_portal_rollout(desired=>false);
select pg_temp.actor(11,'aal2');
select pg_temp.ok(not public.core_lp2_access(),'disabling the pilot revokes access for enrolled partners');
reset role;
select pg_temp.ok((select count(*) = 2 from public.audit_logs where action = 'logistics_portal_enrollment'
  and record_id = pg_temp.v('partner')),'enrollment and removal are audited without duplicating retries');
rollback;
