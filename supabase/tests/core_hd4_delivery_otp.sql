\ir core_hd3_rider_workspace.sql

-- Local-only verified checkout and handover fixtures. Never print a generated OTP.
begin;
select pg_temp.ok((select not automatic_confirmation from public.core_hd4_settings),'automatic OTP confirmation defaults off');
select pg_temp.ok(not has_table_privilege('authenticated','public.core_hd4_challenges','select')
  and not has_table_privilege('service_role','public.core_hd4_settings','select')
  and not has_function_privilege('authenticated','public.core_hd4_digest(uuid,text)','execute')
  and not has_function_privilege('anon','public.core_hd4_issue(uuid,uuid)','execute'),
  'application roles cannot read OTP secrets or access verification helpers');
update public.core_hd2_rider_limits set max_active=20 where partner_id=pg_temp.uid(1110);
insert into auth.users(id,email,email_confirmed_at) values(pg_temp.uid(1400),'hd4-fixture@example.test',now());
insert into public.carts(id,user_id) values(pg_temp.uid(1401),pg_temp.uid(1400));
insert into public.cart_items(cart_id,variant_id,quantity) values(pg_temp.uid(1401),pg_temp.uid(51),3);
select pg_temp.actor(1400);
insert into context select 'hd4-quote',public.core_logistics_quote(null,'standard',null,pg_temp.address())::text;
set local role service_role;
insert into context select 'order-1400',public.cashfree_start_checkout(pg_temp.uid(1400),'hd4-fixture',
  jsonb_build_object('shipping_address',pg_temp.address(),'checkout_terms',pg_temp.v('hd4-quote')::jsonb->'checkout_terms'));
insert into context values('total-1400',pg_temp.v('hd4-quote')::jsonb->>'total_paise');
select public.cashfree_verify_order(pg_temp.merchant(1400),pg_temp.remote(1400,'PAID'),pg_temp.attempt(1400,'hd4-fixture-paid','SUCCESS'));
reset role;
set local role authenticated;
select pg_temp.actor(13,'aal2');
select pg_temp.prepare(1400,1410,3);
do $$
begin
  for part in 1..3 loop
    insert into context select 'shipment-1400-'||part,
      public.core_fulfilment_operation(pg_temp.order_id(1400),pg_temp.uid(1420+part),'assign_delivery_partner',
        pg_temp.assign(1400,part,pg_temp.uid(1110))||'{"pickup_location":"Mysuru dispatch"}')->>'shipment_id';
    insert into context select 'lp2-assignment-1400-'||part,
      public.core_lp2_admin_history(pg_temp.shipment(1400,part))#>>'{0,id}';
  end loop;
end
$$;
select pg_temp.actor(1400);
select pg_temp.ok(public.core_hd4_customer_parcels(pg_temp.order_id(1400))='[]'::jsonb,'codes are hidden before physical handover');
select pg_temp.denied($$select public.core_hd4_issue(pg_temp.order_id(1400),pg_temp.shipment(1400,1))$$,'PT404');

do $$
begin
  for part in 1..3 loop
    perform pg_temp.actor(1100,'aal2');
    perform public.core_lp2_act(pg_temp.assignment(1400,part),pg_temp.uid(1430+part),'accept',0);
    perform pg_temp.actor(13,'aal2');
    perform pg_temp.parcel_step(1400,part,1440+part,'ready_for_handover');
    perform pg_temp.parcel_step(1400,part,1450+part,'handed_over');
    perform pg_temp.actor(1100,'aal2');
    perform public.core_lp2_act(pg_temp.assignment(1400,part),pg_temp.uid(1460+part),'in_transit',1);
    perform public.core_lp2_act(pg_temp.assignment(1400,part),pg_temp.uid(1470+part),'out_for_delivery',2);
  end loop;
end
$$;
reset role;

select pg_temp.ok((select count(*)=3 from public.inventory_transactions where transaction_type='sale'
  and reference_id in(pg_temp.packid(1400,1),pg_temp.packid(1400,2),pg_temp.packid(1400,3))),
  'physical handover made one inventory commitment per parcel');
set local role authenticated;
select pg_temp.actor(1100,'aal2');
select pg_temp.denied($$select public.core_hd4_issue(pg_temp.order_id(1400),pg_temp.shipment(1400,1))$$,'PT404');
select pg_temp.actor(11,'aal2');
select pg_temp.denied($$select public.core_hd4_verify(pg_temp.assignment(1400,1),pg_temp.uid(1490),'000000')$$,'PT404');
select pg_temp.actor(1401);
select pg_temp.ok(public.core_hd4_customer_parcels(pg_temp.order_id(1400))='[]'::jsonb,'another account cannot see order OTP metadata');
select pg_temp.denied($$select public.core_hd4_issue(pg_temp.order_id(1400),pg_temp.shipment(1400,1))$$,'PT404');
select pg_temp.actor(1400);
select pg_temp.ok(jsonb_array_length(public.core_hd4_customer_parcels(pg_temp.order_id(1400)))=3
  and not jsonb_path_exists(public.core_hd4_customer_parcels(pg_temp.order_id(1400)),'$[*].code'),
  'customer sees three eligible parcel references without any readable codes in the list');
insert into context select 'first-code',public.core_hd4_issue(pg_temp.order_id(1400),pg_temp.shipment(1400,1))->>'code';
select pg_temp.ok(pg_temp.v('first-code') ~ '^[0-9]{6}$','customer issues a six-digit code');
select pg_temp.denied($$select public.core_hd4_issue(pg_temp.order_id(1400),pg_temp.shipment(1400,1))$$,'PT429');
reset role;
update public.core_hd4_challenges set issued_at=now()-interval '11 minutes',expires_at=now()-interval '1 minute'
where shipment_id=pg_temp.shipment(1400,1);

set local role authenticated;
select pg_temp.actor(1100,'aal2');
select pg_temp.ok(public.core_hd4_verify(pg_temp.assignment(1400,1),pg_temp.uid(1491),pg_temp.v('first-code'))->>'status'='expired',
  'expired code cannot confirm delivery');
select pg_temp.actor(1400);
insert into context select 'second-code',public.core_hd4_issue(pg_temp.order_id(1400),pg_temp.shipment(1400,1))->>'code';
select pg_temp.ok(pg_temp.v('second-code')<>pg_temp.v('first-code'),'regeneration never reissues the prior parcel code');
select pg_temp.actor(1100);
select pg_temp.denied($$select public.core_hd4_verify(pg_temp.assignment(1400,1),pg_temp.uid(1492),pg_temp.v('second-code'))$$,'42501');
select pg_temp.actor(1100,'aal2');
select pg_temp.ok(public.core_hd4_verify(pg_temp.assignment(1400,1),pg_temp.uid(1492),pg_temp.v('first-code'))->>'status'='invalid',
  'regenerating invalidates the prior code');
select pg_temp.ok(public.core_hd4_verify(pg_temp.assignment(1400,1),pg_temp.uid(1492),pg_temp.v('first-code'))->>'status'='invalid',
  'retry of a failed operation returns the original outcome');
select pg_temp.denied($$select public.core_hd4_verify(pg_temp.assignment(1400,1),pg_temp.uid(1492),pg_temp.v('second-code'))$$,'PT409');
reset role;
select pg_temp.ok((select failures=1 from public.core_hd4_challenges where shipment_id=pg_temp.shipment(1400,1) and invalidated_at is null),
  'retrying an invalid submission consumes one attempt');
set local role authenticated;
select pg_temp.actor(1100,'aal2');
do $$
begin
  for attempt in 1..3 loop
    perform pg_temp.ok(public.core_hd4_verify(pg_temp.assignment(1400,1),pg_temp.uid(1492+attempt),pg_temp.v('first-code'))
      ->>'status'='invalid','incorrect OTP recorded');
  end loop;
end
$$;
select pg_temp.ok(public.core_hd4_verify(pg_temp.assignment(1400,1),pg_temp.uid(1496),pg_temp.v('first-code'))->>'status'='locked'
  and public.core_hd4_verify(pg_temp.assignment(1400,1),pg_temp.uid(1497),pg_temp.v('second-code'))->>'status'='locked',
  'attempt exhaustion blocks even a correct code');
reset role;
update public.core_hd4_challenges set issued_at=now()-interval '2 minutes'
where shipment_id=pg_temp.shipment(1400,1) and invalidated_at is null;

set local role authenticated;
select pg_temp.actor(1400);
insert into context select 'review-code',public.core_hd4_issue(pg_temp.order_id(1400),pg_temp.shipment(1400,1))->>'code';
select pg_temp.actor(1100,'aal2');
select pg_temp.ok(public.core_hd4_verify(pg_temp.assignment(1400,1),pg_temp.uid(1500),pg_temp.v('review-code'))->>'status'='review_pending',
  'valid OTP submits proof for staff review by default');
select pg_temp.ok(public.core_hd4_verify(pg_temp.assignment(1400,1),pg_temp.uid(1500),pg_temp.v('review-code'))->>'status'='review_pending'
  and public.core_hd4_verify(pg_temp.assignment(1400,1),pg_temp.uid(1501),pg_temp.v('review-code'))->>'status'='already_used',
  'verified operation is idempotent and a new operation cannot replay its code');
select pg_temp.denied($$select pg_temp.parcel_step(1400,1,1502,'delivered')$$,'42501');
reset role;
select pg_temp.ok((select manual_status='out_for_delivery' from public.shipments where id=pg_temp.shipment(1400,1)),
  'successful OTP alone does not mark default review parcels delivered');
select pg_temp.ok(not exists(select from public.core_lp3_events where operation=pg_temp.uid(1500)
  and (request<>'{}'::jsonb or new_state->'details' ? 'code')),
  'LP3 evidence history never stores the code or verifier');
set local role authenticated;
select pg_temp.actor(13,'aal2');
select public.core_lp3_action(pg_temp.lp3_case('proof',pg_temp.shipment(1400,1)),'proof',pg_temp.uid(1503),'approve',1,
  '{"note":"Reviewed synthetic OTP evidence"}');
reset role;
select pg_temp.ok((select manual_status='delivered' from public.shipments where id=pg_temp.shipment(1400,1))
  and (select manual_status='out_for_delivery' from public.shipments where id=pg_temp.shipment(1400,2))
  and (select status<>'delivered' from public.orders where id=pg_temp.order_id(1400)),
  'staff approval confirms one parcel while the remaining parcels stay open');

-- For the isolated rollout branch only, enable automatic confirmation.
update public.core_hd4_settings set automatic_confirmation=true;
set local role authenticated;
select pg_temp.actor(1400);
insert into context select 'auto-code',public.core_hd4_issue(pg_temp.order_id(1400),pg_temp.shipment(1400,2))->>'code';
reset role;
commit;

-- Commit only synthetic data so independent sessions can contend on the same parcel.
do $$
declare connection text:=format('host=%s port=%s dbname=%s',current_setting('unix_socket_directories'),
  current_setting('port'),current_database());
  winner jsonb; outcome jsonb; peer text; payload jsonb:=jsonb_build_object('sub',pg_temp.uid(1100),'aal','aal2');
begin
  foreach peer in array array['hd4_first','hd4_second'] loop
    perform dblink_connect(peer,connection);
    perform dblink_exec(peer,format('set request.jwt.claim.sub = %L',pg_temp.uid(1100)));
    perform dblink_exec(peer,format('set request.jwt.claims = %L',payload));
    perform dblink_exec(peer,'set role authenticated');
  end loop;
  perform dblink_exec('hd4_first','begin');
  select v into winner from dblink('hd4_first',format('select public.core_hd4_verify(%L,%L,%L)',
    pg_temp.assignment(1400,2),pg_temp.uid(1504),pg_temp.v('auto-code'))) as t(v jsonb);
  perform dblink_send_query('hd4_second',format('select public.core_hd4_verify(%L,%L,%L)',
    pg_temp.assignment(1400,2),pg_temp.uid(1509),pg_temp.v('auto-code')));
  perform pg_sleep(.12);
  perform pg_temp.ok(dblink_is_busy('hd4_second')=1,'parallel code verification waits for the parcel order lock');
  perform dblink_exec('hd4_first','commit');
  select v into outcome from dblink_get_result('hd4_second') as t(v jsonb);
  perform dblink_disconnect('hd4_first');
  perform dblink_disconnect('hd4_second');
  perform pg_temp.ok(winner->>'status'='delivered' and outcome->>'status'='already_used',
    'concurrent confirmation yields one accepted operation and one replay rejection');
end
$$;
begin;
select pg_temp.ok((select count(*)=1 from public.core_fulfilment_events where order_id=pg_temp.order_id(1400)
  and details->>'package_id'=pg_temp.packid(1400,2)::text and details->>'status'='delivered'),
  'the canonical delivery transition occurs once for concurrent verification');
select pg_temp.ok((select manual_status='delivered' from public.shipments where id=pg_temp.shipment(1400,2))
  and (select milestone='delivered' from public.core_manual_shipment_details where shipment_id=pg_temp.shipment(1400,2)),
  'automatic transition updates both canonical and logistics milestones');

set local role authenticated;
select pg_temp.actor(1400);
insert into context select 'interrupted-code',public.core_hd4_issue(pg_temp.order_id(1400),pg_temp.shipment(1400,3))->>'code';
select pg_temp.actor(13,'aal2');
select pg_temp.parcel_step(1400,3,1510,'delivery_delayed');
select pg_temp.parcel_step(1400,3,1511,'out_for_delivery');
select pg_temp.actor(1100,'aal2');
select pg_temp.ok(public.core_hd4_verify(pg_temp.assignment(1400,3),pg_temp.uid(1512),pg_temp.v('interrupted-code'))
  ->>'status'='unavailable','leaving and re-entering out for delivery invalidates the earlier code');
reset role;
update public.core_hd4_challenges set issued_at=now()-interval '2 minutes'
where shipment_id=pg_temp.shipment(1400,3) and invalidated_at is not null;

update public.core_logistics_preferences set require_delivery_evidence=true where singleton;
set local role authenticated;
select pg_temp.actor(1400);
insert into context select 'photo-code',public.core_hd4_issue(pg_temp.order_id(1400),pg_temp.shipment(1400,3))->>'code';
select pg_temp.actor(1100,'aal2');
select pg_temp.ok(public.core_hd4_verify(pg_temp.assignment(1400,3),pg_temp.uid(1505),pg_temp.v('photo-code'))->>'status'='photo_required',
  'existing mandatory photo policy takes precedence over automatic confirmation');
insert into storage.objects(bucket_id,name,metadata)
values('logistics-evidence',pg_temp.evidence('proof',pg_temp.assignment(1400,3),1506,1100),'{"mimetype":"image/jpeg","size":50}');
select public.core_lp3_action(pg_temp.assignment(1400,3),'proof',pg_temp.uid(1506),'submit',0,
  pg_temp.proof(pg_temp.assignment(1400,3),1506)||jsonb_build_object('evidence_path',
    pg_temp.evidence('proof',pg_temp.assignment(1400,3),1506,1100)));
select pg_temp.actor(13,'aal2');
select public.core_lp3_action(pg_temp.lp3_case('proof',pg_temp.shipment(1400,3)),'proof',pg_temp.uid(1507),'approve',1,
  '{"note":"Checked the synthetic photo evidence"}');
reset role;
select pg_temp.ok((select count(*)=3 from public.inventory_transactions where transaction_type='sale'
  and reference_id in(pg_temp.packid(1400,1),pg_temp.packid(1400,2),pg_temp.packid(1400,3)))
  and (select status='delivered' and payment_status='paid' from public.orders where id=pg_temp.order_id(1400)),
  'all parcels complete without a second inventory commitment or changed payment verification');
rollback;
