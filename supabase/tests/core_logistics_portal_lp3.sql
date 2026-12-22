\ir core_logistics_portal_lp2.sql

create function pg_temp.lp3_order(n integer,units integer) returns void language plpgsql as $$
declare quote jsonb;
begin
  insert into auth.users(id,email) values(pg_temp.uid(n),'lp3-buyer-'||n||'@example.test');
  insert into public.carts(id,user_id) values(pg_temp.uid(n+860),pg_temp.uid(n));
  insert into public.cart_items(cart_id,variant_id,quantity) values(pg_temp.uid(n+860),pg_temp.uid(51),units);
  perform pg_temp.actor(n);
  set local role authenticated;
  quote:=public.core_logistics_quote(null,'standard',null,pg_temp.address());
  reset role;
  insert into context values('total-'||n,quote->>'total_paise');
  set local role service_role;
  insert into context select 'order-'||n,public.cashfree_start_checkout(pg_temp.uid(n),'lp3-fixture-'||n,
    jsonb_build_object('shipping_address',pg_temp.address(),'checkout_terms',quote->'checkout_terms'));
  perform public.cashfree_verify_order(pg_temp.merchant(n),pg_temp.remote(n,'PAID'),pg_temp.attempt(n,'lp3-paid-'||n,'SUCCESS'));
  reset role;
end
$$;
create function pg_temp.lp3_dispatch(n integer,part integer,serial integer) returns void language plpgsql as $$
begin
  perform pg_temp.actor(13,'aal2');
  insert into context select 'shipment-'||n||'-'||part,public.core_fulfilment_operation(pg_temp.order_id(n),pg_temp.uid(serial),
    'assign_delivery_partner',pg_temp.assign(n,part)||'{"pickup_location":"Mysuru dispatch"}')->>'shipment_id';
  insert into context select 'lp2-assignment-'||n||'-'||part,public.core_lp2_admin_history(pg_temp.shipment(n,part))#>>'{0,id}';
  perform pg_temp.actor(10,'aal2');
  perform public.core_lp2_act(pg_temp.assignment(n,part),pg_temp.uid(serial+1),'accept',0);
  perform pg_temp.actor(13,'aal2');
  perform pg_temp.parcel_step(n,part,serial+2,'ready_for_handover');
  perform pg_temp.parcel_step(n,part,serial+3,'handed_over');
  perform pg_temp.actor(10,'aal2');
  perform public.core_lp2_act(pg_temp.assignment(n,part),pg_temp.uid(serial+4),'in_transit',1);
  perform public.core_lp2_act(pg_temp.assignment(n,part),pg_temp.uid(serial+5),'out_for_delivery',2);
end
$$;
create function pg_temp.evidence(kind text,target uuid,serial integer,actor integer default 10) returns text language sql as $$
  select concat_ws('/',pg_temp.uid(actor),'lp3',kind,target,pg_temp.uid(serial))
$$;
create function pg_temp.proof(target uuid,serial integer) returns jsonb language sql as $$
  select jsonb_build_object('delivered_at',clock_timestamp()-interval '1 millisecond','acknowledged','true',
    'method','recipient','evidence_type','photo','evidence_path',pg_temp.evidence('proof',target,serial),'note','Sensitive synthetic delivery note')
$$;
create function pg_temp.lp3_case(k text,target uuid) returns uuid language sql as $$
  select (public.core_lp3_admin_cases(k,target)#>>'{rows,0,id}')::uuid
$$;

select pg_temp.lp3_order(17,2);
select pg_temp.lp3_order(18,1);
set role authenticated;
select pg_temp.actor(13,'aal2');
select pg_temp.prepare(17,900,2);
select pg_temp.prepare(18,910,1);
select pg_temp.lp3_dispatch(17,1,920);
select pg_temp.lp3_dispatch(17,2,930);
select pg_temp.lp3_dispatch(18,1,940);
select pg_temp.actor(11,'aal2');
select pg_temp.denied($$insert into storage.objects(bucket_id,name,metadata)
  values('logistics-evidence',pg_temp.evidence('proof',pg_temp.assignment(17),951,11),'{"mimetype":"image/jpeg","size":50}')$$,'42501');
select pg_temp.denied($$select public.core_lp3_action(pg_temp.assignment(17),'proof',pg_temp.uid(950),'submit',0,
  pg_temp.proof(pg_temp.assignment(17),951))$$,'PT404');
select pg_temp.actor(10,'aal2');
select pg_temp.denied($$select public.core_lp3_action(pg_temp.assignment(17),'proof',pg_temp.uid(950),'submit',0,
  pg_temp.proof(pg_temp.assignment(17),951))$$,'Evidence must');
insert into storage.objects(bucket_id,name,metadata) values
  ('logistics-evidence',pg_temp.evidence('proof',pg_temp.assignment(17),951),'{"mimetype":"image/jpeg","size":40}'),
  ('logistics-evidence',pg_temp.evidence('proof',pg_temp.assignment(17),954),'{"mimetype":"image/png","size":40}'),
  ('logistics-evidence',pg_temp.evidence('proof',pg_temp.assignment(17,2),955),'{"mimetype":"image/webp","size":40}');
select pg_temp.denied($$insert into storage.objects(bucket_id,name,metadata)
  values('logistics-evidence',pg_temp.evidence('proof',pg_temp.assignment(17),952),'{"mimetype":"application/pdf","size":40}')$$,'42501');
select pg_temp.denied($$insert into storage.objects(bucket_id,name,metadata)
  values('logistics-evidence',pg_temp.evidence('proof',pg_temp.assignment(17),953),'{"mimetype":"image/png","size":10485761}')$$,'42501');
reset role;
insert into storage.objects(bucket_id,name,metadata) values
  ('logistics-evidence',pg_temp.evidence('proof',pg_temp.assignment(17),952),'{"mimetype":"application/pdf","size":40}'),
  ('logistics-evidence',pg_temp.evidence('proof',pg_temp.assignment(17),953),'{"mimetype":"image/png","size":10485761}');
set role authenticated;
select pg_temp.actor(10,'aal2');
select pg_temp.denied($$select public.core_lp3_action(pg_temp.assignment(17),'proof',pg_temp.uid(950),'submit',0,
  pg_temp.proof(pg_temp.assignment(17),952))$$,'Evidence must');
select pg_temp.denied($$select public.core_lp3_action(pg_temp.assignment(17),'proof',pg_temp.uid(950),'submit',0,
  pg_temp.proof(pg_temp.assignment(17),953))$$,'Evidence must');
select pg_temp.actor(11,'aal2');
select pg_temp.ok(not exists(select from storage.objects where name=pg_temp.evidence('proof',pg_temp.assignment(17),951)),
  'another partner cannot preview proof for this shipment');
select pg_temp.actor(10,'aal2');
insert into context select 'proof-payload',pg_temp.proof(pg_temp.assignment(17),951)::text;
select public.core_lp3_action(pg_temp.assignment(17),'proof',pg_temp.uid(950),'submit',0,pg_temp.v('proof-payload')::jsonb);
select pg_temp.ok((public.core_lp3_action(pg_temp.assignment(17),'proof',pg_temp.uid(950),'submit',0,
  pg_temp.v('proof-payload')::jsonb)->>'revision')::int=1,'proof submission is idempotent');
select pg_temp.denied($$select public.core_lp3_action(pg_temp.assignment(17),'proof',pg_temp.uid(956),'submit',0,
  pg_temp.v('proof-payload')::jsonb)$$,'PT409');
select pg_temp.denied($$select public.core_lp3_admin_cases('proof')$$,'42501');
select pg_temp.actor(13,'aal2');
insert into context select 'proof-one',pg_temp.lp3_case('proof',pg_temp.shipment(17));
select pg_temp.ok((public.core_lp3_admin_cases('proof',status=>'submitted')->>'count')::int=1,'proof appears in Staff review queue');
select pg_temp.denied($$select pg_temp.parcel_step(17,1,957,'delivered')$$,'pending logistics review');
select public.core_lp3_action(pg_temp.v('proof-one')::uuid,'proof',pg_temp.uid(958),'reject',1,'{"note":"The receipt is unreadable."}');
select pg_temp.actor(10,'aal2');
select pg_temp.ok(public.core_lp3_partner_cases('proof',pg_temp.assignment(17))#>>'{rows,0,status}'='rejected','partner receives rejection feedback');
select public.core_lp3_action(pg_temp.assignment(17),'proof',pg_temp.uid(959),'submit',2,pg_temp.proof(pg_temp.assignment(17),954));
select pg_temp.actor(13,'aal2');
select public.core_lp3_action(pg_temp.v('proof-one')::uuid,'proof',pg_temp.uid(960),'approve',3,'{"note":"Verified private proof."}');
select pg_temp.actor(10,'aal2');
select pg_temp.ok(not exists(select from storage.objects where name=pg_temp.evidence('proof',pg_temp.assignment(17),954)),
  'completion removes partner preview permission');
select pg_temp.actor(17);
select pg_temp.ok(public.my_storefront_order_detail(pg_temp.order_id(17))->>'status'='shipped'
  and public.my_storefront_order_detail(pg_temp.order_id(17))::text not like '%Sensitive synthetic delivery note%',
  'one verified parcel leaves the split order shipped and keeps evidence private');
select pg_temp.actor(10,'aal2');
select public.core_lp3_action(pg_temp.assignment(17,2),'proof',pg_temp.uid(961),'submit',0,pg_temp.proof(pg_temp.assignment(17,2),955));
select pg_temp.actor(13,'aal2');
insert into context select 'proof-two',pg_temp.lp3_case('proof',pg_temp.shipment(17,2));
reset role;
do $$
declare connection text:=format('host=%s port=%s dbname=%s',current_setting('unix_socket_directories'),current_setting('port'),current_database());
  approving text:=format('select public.core_lp3_action(%L,%L,%L,%L,1,%L)',pg_temp.v('proof-two'),'proof',pg_temp.uid(962),
    'approve','{"note":"Verified second parcel."}');
  competing text:=format('select public.core_lp3_action(%L,%L,%L,%L,0,%L)',pg_temp.assignment(17,2),'exception',pg_temp.uid(963),
    'report',jsonb_build_object('reason','customer_unavailable','attempted_at',clock_timestamp(),'note','Competing report'));
  waiting boolean; applied jsonb;
begin
  perform dblink_connect('lp3_review',connection);
  perform dblink_connect('lp3_report',connection);
  perform dblink_exec('lp3_review','set role authenticated');
  perform dblink_exec('lp3_report','set role authenticated');
  perform dblink_exec('lp3_review',format('set request.jwt.claims=%L',jsonb_build_object('sub',pg_temp.uid(13),'aal','aal2')));
  perform dblink_exec('lp3_report',format('set request.jwt.claims=%L',jsonb_build_object('sub',pg_temp.uid(10),'aal','aal2')));
  perform dblink_exec('lp3_review','begin');
  select answer into applied from dblink('lp3_review',approving) as result(answer jsonb);
  perform pg_temp.ok(applied->>'status'='verified','staff verification reaches the guarded delivered state');
  perform dblink_send_query('lp3_report',competing);
  for n in 1..100 loop
    select exists(select 1 from pg_stat_activity where query=competing and cardinality(pg_blocking_pids(pid))>0) into waiting;
    exit when waiting;
    perform pg_sleep(.02);
    perform pg_stat_clear_snapshot();
  end loop;
  raise notice '%',pg_temp.ok(waiting,'competing delivery exception waits on the proof review order lock');
  perform dblink_exec('lp3_review','commit');
  raise notice '%',pg_temp.denied($query$select * from dblink_get_result('lp3_report') as result(answer jsonb)$query$,'PT409');
  perform dblink_disconnect('lp3_report');
  perform dblink_disconnect('lp3_review');
end $$;
set role authenticated;
select pg_temp.actor(13,'aal2');
select pg_temp.ok(public.core_lp3_action(pg_temp.v('proof-two')::uuid,'proof',pg_temp.uid(962),'approve',1,
  '{"note":"Verified second parcel."}')->>'status'='verified','staff approval retries idempotently');
select pg_temp.actor(17);
select pg_temp.ok(public.my_storefront_order_detail(pg_temp.order_id(17))->>'status'='delivered','all verified parcels complete delivery');

select pg_temp.actor(10,'aal2');
select pg_temp.denied($$select public.cashfree_verify_order('synthetic-forbidden','{}','[]')$$,'42501');
insert into context select 'issue-payload',jsonb_build_object('reason','customer_unavailable','note','Synthetic private contact attempt',
  'attempted_at',clock_timestamp()-interval '1 millisecond')::text;
select public.core_lp3_action(pg_temp.assignment(18),'exception',pg_temp.uid(970),'report',0,pg_temp.v('issue-payload')::jsonb);
select pg_temp.actor(13,'aal2');
insert into context select 'issue',pg_temp.lp3_case('exception',pg_temp.shipment(18));
select pg_temp.ok((public.core_logistics_read('exceptions')->>'count')::int>=1,'partner report appears in the existing exception queue');
select public.core_lp3_action(pg_temp.v('issue')::uuid,'exception',pg_temp.uid(971),'investigate',1,'{"note":"Staff investigating the attempt."}');
select public.core_lp3_action(pg_temp.v('issue')::uuid,'exception',pg_temp.uid(972),'reattempt',2,
  jsonb_build_object('note','Staff approved another attempt.','retry_on',current_date+1));
select pg_temp.actor(10,'aal2');
select pg_temp.ok((public.core_lp3_action(pg_temp.assignment(18),'exception',pg_temp.uid(973),'report',3,
  (pg_temp.v('issue-payload')::jsonb)||jsonb_build_object('attempted_at',clock_timestamp()-interval '1 millisecond'))->>'attempt')::int=2,'reattempt records a separate attempt number');
select pg_temp.actor(13,'aal2');
select public.core_lp3_action(pg_temp.v('issue')::uuid,'exception',pg_temp.uid(974),'rto_authorize',4,
  '{"note":"Return to the synthetic dispatch desk."}');
select pg_temp.actor(10,'aal2');
select pg_temp.denied($$select public.core_lp3_action(pg_temp.assignment(18),'exception',pg_temp.uid(975),'rto_handover',5)$$,'PT409');
select public.core_lp3_action(pg_temp.assignment(18),'exception',pg_temp.uid(975),'rto_acknowledge',5);
select public.core_lp3_action(pg_temp.assignment(18),'exception',pg_temp.uid(976),'rto_transit',6);
select public.core_lp3_action(pg_temp.assignment(18),'exception',pg_temp.uid(977),'rto_handover',7);
insert into context values('inspection','{"received":true,"saleable":1,"damaged":0,"quarantine":0,"missing":0,"evidence":"Inspected fixture package"}');
select pg_temp.denied($$select public.core_inspect_returned_parcel(pg_temp.packid(18),pg_temp.lineid(18),pg_temp.v('inspection')::jsonb)$$,'42501');
reset role;
select pg_temp.ok(not exists(select from public.inventory_transactions where reference_id=pg_temp.packid(18) and transaction_type='return'),
  'partner warehouse handover does not restore inventory');
set role authenticated;
select pg_temp.actor(13,'aal2');
select public.core_lp3_action(pg_temp.v('issue')::uuid,'exception',pg_temp.uid(978),'rto_receive',8,'{"note":"Verified physical warehouse receipt."}');
select public.core_inspect_returned_parcel(pg_temp.packid(18),pg_temp.lineid(18),pg_temp.v('inspection')::jsonb);
reset role;
select pg_temp.ok((select count(*)=1 from public.inventory_transactions where reference_id=pg_temp.packid(18) and transaction_type='return'),
  'warehouse inspection restores eligible returned stock exactly once');

set role authenticated;
select pg_temp.actor(17);
insert into context select 'lp3-return',(public.core_request_item_return(pg_temp.order_id(17),'Synthetic return after verified delivery',
  null,'{}',jsonb_build_object(pg_temp.lineid(17),1))).id;
select pg_temp.actor(12,'aal2');
select public.review_return(pg_temp.v('lp3-return')::uuid,'approved','Approved the one-unit return.');
select public.core_schedule_local_return(pg_temp.v('lp3-return')::uuid,pg_temp.v('partner')::uuid,'',now()+interval '1 day');
insert into context select 'reverse-first',pg_temp.lp3_case('reverse',pg_temp.v('lp3-return')::uuid);
select pg_temp.actor(10,'aal2');
select pg_temp.ok(public.core_lp3_partner_cases('reverse',pg_temp.v('reverse-first')::uuid)#>'{rows,0,recipient}'='null',
  'reverse address is withheld until assignment acceptance');
select public.core_lp3_action(pg_temp.v('reverse-first')::uuid,'reverse',pg_temp.uid(980),'decline',0,'{"note":"Route unavailable."}');
select pg_temp.actor(12,'aal2');
select public.core_schedule_local_return(pg_temp.v('lp3-return')::uuid,pg_temp.v('partner')::uuid,'',now()+interval '2 days');
insert into context select 'reverse-current',pg_temp.lp3_case('reverse',pg_temp.v('lp3-return')::uuid);
select pg_temp.actor(10,'aal2');
select pg_temp.denied($$select public.core_lp3_action(pg_temp.v('reverse-first')::uuid,'reverse',pg_temp.uid(981),'accept',1)$$,'PT409');
select public.core_lp3_action(pg_temp.v('reverse-current')::uuid,'reverse',pg_temp.uid(981),'accept',0);
select pg_temp.ok(public.core_lp3_partner_cases('reverse',pg_temp.v('reverse-current')::uuid)#>>'{rows,0,recipient,line1}' is not null,
  'accepted partner sees the necessary collection address');
select public.core_lp3_action(pg_temp.v('reverse-current')::uuid,'reverse',pg_temp.uid(982),'available',1,
  jsonb_build_object('pickup_at',now()+interval '2 days'));
insert into storage.objects(bucket_id,name,metadata) values
  ('logistics-evidence',pg_temp.evidence('reverse',pg_temp.v('reverse-current')::uuid,984),'{"mimetype":"image/webp","size":40}');
select public.core_lp3_action(pg_temp.v('reverse-current')::uuid,'reverse',pg_temp.uid(983),'collect',2,
  jsonb_build_object('evidence_path',pg_temp.evidence('reverse',pg_temp.v('reverse-current')::uuid,984)));
select public.core_lp3_action(pg_temp.v('reverse-current')::uuid,'reverse',pg_temp.uid(985),'reverse_transit',3);
select pg_temp.actor(13,'aal2');
select pg_temp.denied($$select public.review_return(pg_temp.v('lp3-return')::uuid,'received','Unverified handover')$$,'Verify the return custody');
select pg_temp.actor(10,'aal2');
select public.core_lp3_action(pg_temp.v('reverse-current')::uuid,'reverse',pg_temp.uid(986),'reverse_handover',4);
select pg_temp.denied($$select public.core_return_disposition(pg_temp.v('lp3-return')::uuid,pg_temp.lineid(17),pg_temp.uid(987),
  'saleable','Unauthorized disposition')$$,'42501');
select pg_temp.denied($$select public.review_return(pg_temp.v('lp3-return')::uuid,'received','Unauthorized receipt')$$,'42501');
select pg_temp.actor(13,'aal2');
select public.core_lp3_action(pg_temp.v('reverse-current')::uuid,'reverse',pg_temp.uid(988),'reverse_receive',5,'{"note":"Verified reverse pickup receipt."}');
select public.core_return_disposition(pg_temp.v('lp3-return')::uuid,pg_temp.lineid(17),pg_temp.uid(989),'quarantine','Inspected synthetic return.');
select public.review_return(pg_temp.v('lp3-return')::uuid,'completed','Completed existing inspection.');
select pg_temp.actor(17);
select pg_temp.ok(public.my_storefront_order_detail(pg_temp.order_id(17))#>'{tracking,return_tracking,0,updates}' @>
  '[{"message":"Factory1800 verified warehouse receipt of your return."}]',
  'buyer sees approved messages from existing owner-scoped tracking');
select pg_temp.actor(11,'aal2');
select pg_temp.denied($$select public.my_storefront_order_detail(pg_temp.order_id(17))$$,'Order unavailable');
reset role;
update public.delivery_partners set active=false,suspended_at=now() where id=pg_temp.v('partner')::uuid;
set role authenticated;
select pg_temp.actor(10,'aal2');
select pg_temp.denied($$select public.core_lp3_partner_cases('proof')$$,'42501');
select pg_temp.denied($$select public.core_lp3_action(pg_temp.assignment(18),'exception',pg_temp.uid(977),'rto_handover',7)$$,'42501');
reset role;
