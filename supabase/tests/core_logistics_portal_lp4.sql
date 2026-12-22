\ir core_logistics_portal_lp3.sql

update public.delivery_partners set active=true,suspended_at=null where id=pg_temp.v('partner')::uuid;
set role authenticated;
select pg_temp.actor(12,'aal2');
select public.core_logistics_reverse_admin(pg_temp.v('lp3-return')::uuid,
  '{"courier":"Synthetic reverse courier","charge_paise":350,"note":"Private internal reconciliation fixture"}');
select pg_temp.ok(public.core_logistics_finance('eligible',jsonb_build_object('partner_id',pg_temp.v('partner'),'from',current_date-1,'to',current_date))
  @> jsonb_build_array(jsonb_build_object('kind','return','id',pg_temp.v('lp3-return'))),'canonical candidates include completed reverse pickup');
select pg_temp.ok(public.core_logistics_finance('eligible',jsonb_build_object('partner_id',pg_temp.v('partner'),'from',current_date-1,'to',current_date))
  @> jsonb_build_array(jsonb_build_object('kind','parcel','id',pg_temp.v('shipment-17-1'))),'canonical candidates include delivered parcel');
insert into context select 'lp4-statement',public.core_logistics_finance('create',jsonb_build_object('partner_id',pg_temp.v('partner'),
  'from',current_date-1,'to',current_date,'cycle','daily','reference','LP4-FIXTURE','adjustment_paise',-150,
  'note','PRIVATE-LP4-RECONCILIATION','shipments',jsonb_build_array(pg_temp.shipment(17)),
  'returns',jsonb_build_array(pg_temp.v('lp3-return'))))->>'id';
select pg_temp.actor(10,'aal2');
select pg_temp.ok(public.core_lp4_statement(pg_temp.v('lp4-statement')::uuid) @> '{"status":"pending","approved_paise":null,
  "adjustment_paise":null,"proposed_paise":4600,"outstanding_paise":null,"forward_paise":4400,"reverse_paise":350}',
  'pending ledger displays proposed amounts without treating them as payable');
select pg_temp.ok(not (public.core_lp4_statement(pg_temp.v('lp4-statement')::uuid) ? 'note')
  and (public.core_lp4_report('eligible_charges')->>'count')::int>=1,'finance projection omits internal notes and shows remaining unapproved charges');
select pg_temp.denied($$select * from public.core_logistics_settlements$$,'42501');
select pg_temp.denied($$select * from public.core_logistics_settlement_payments$$,'42501');
select pg_temp.denied($$select public.core_logistics_finance('payment','{}')$$,'42501');
select pg_temp.denied($$select public.core_logistics_finance('status','{}')$$,'42501');
select pg_temp.denied($$select public.core_logistics_finance('create','{}')$$,'42501');
select pg_temp.actor(11,'aal2');
select pg_temp.denied($$select public.core_lp4_statement(pg_temp.v('lp4-statement')::uuid)$$,'PT404');
select pg_temp.ok((public.core_lp4_report('settlement_history',target=>pg_temp.v('lp4-statement')::uuid)->>'count')::int=0,
  'another partner cannot inspect a statement using its reference ID');
select pg_temp.actor(12,'aal2');
select pg_temp.ok(public.core_lp4_admin_performance(current_date-1,current_date+1,pg_temp.v('partner')::uuid)
  @> '[{"partner":"Mysuru local"}]','Admin performance uses scoped terminal outcome records');
select public.core_logistics_finance('status',jsonb_build_object('id',pg_temp.v('lp4-statement'),'status','under_review'));
select public.core_logistics_finance('status',jsonb_build_object('id',pg_temp.v('lp4-statement'),'status','approved'));
insert into context select 'lp4-partial',jsonb_build_object('id',pg_temp.v('lp4-statement'),'bank_reference','PRIVATE-REFERENCE-LP4-9401',
  'amount_paise',1200,'method','upi')::text;
select public.core_logistics_finance('payment',pg_temp.v('lp4-partial')::jsonb);
select public.core_logistics_finance('payment',pg_temp.v('lp4-partial')::jsonb);
select pg_temp.denied($$select public.core_logistics_finance('payment',jsonb_set(pg_temp.v('lp4-partial')::jsonb,
  '{method}','"cheque"'))$$,'PT409');
select pg_temp.denied($$select public.core_logistics_finance('payment',jsonb_set(pg_temp.v('lp4-partial')::jsonb,
  '{amount_paise}','100'))$$,'23505');
select pg_temp.actor(10,'aal2');
select pg_temp.ok(public.core_lp4_statement(pg_temp.v('lp4-statement')::uuid) @> '{"status":"partially_paid","approved_paise":4600,
  "adjustment_paise":-150,"outstanding_paise":3400,"paid_paise":1200,"lines":[{"kind":"forward","amount_paise":4400},{"kind":"reverse","amount_paise":350}]}',
  'approved adjustment, line amounts, recorded credit and outstanding balance reconcile');
select pg_temp.ok(public.core_lp4_report('recorded_payments') @> '{"rows":[{"status":"recorded",
    "detail":{"payment_reference":"•••• 9401","method":"upi","amount_paise":1200}}]}'
  and public.core_lp4_report('recorded_payments')::text not like '%PRIVATE-REFERENCE%',
  'transaction history has the recorded method and masked payment reference');
select pg_temp.actor(12,'aal2');
select public.core_logistics_finance('payment',jsonb_build_object('id',pg_temp.v('lp4-statement'),
  'bank_reference','LP4-SMALL-'||n,'amount_paise',1,'method','bank_transfer')) from generate_series(1,25) n;
select public.core_logistics_finance('payment',jsonb_build_object('id',pg_temp.v('lp4-statement'),
  'bank_reference','LP4-FINAL-1111','amount_paise',3375,'method','bank_transfer'));
select pg_temp.actor(10,'aal2');
select pg_temp.ok(public.core_lp4_statement(pg_temp.v('lp4-statement')::uuid) @> '{"status":"paid","paid_paise":4600,"outstanding_paise":0}',
  'full payment clears the canonical outstanding balance');
select pg_temp.ok((public.core_lp4_report('recorded_payments')->>'count')::int=27
  and jsonb_array_length(public.core_lp4_report('recorded_payments',2)->'rows')=2
  and not exists(select from jsonb_array_elements(public.core_lp4_report('recorded_payments',1)->'rows') l
    join jsonb_array_elements(public.core_lp4_report('recorded_payments',2)->'rows') r on l->>'id'=r->>'id'),
  'authorized report pages include all canonical payments without duplication');
select pg_temp.ok(public.core_lp4_dashboard(current_date-1,current_date+1) @> '{"approved_paise":4600,"outstanding_paise":0,"paid_paise":4600}',
  'dashboard totals match approved records and payment dates');
select pg_temp.ok((public.core_lp4_dashboard(current_date-1,current_date+1)->>'completed')::int>=2
  and (public.core_lp4_dashboard(current_date-1,current_date+1)->>'returned')::int>=1
  and (public.core_lp4_report('delivery_performance')#>>'{metrics,timed_deliveries}')::int>=2
  and (public.core_lp4_report('reattempts')->>'count')::int>=1,'dashboard and report outcomes use verified milestones and reattempt events');
select pg_temp.ok((public.core_lp4_report('recorded_payments',from_day=>current_date-3,to_day=>current_date-2)->>'count')::int=0,
  'report date filters exclude activity outside the selected period');
reset role;

select pg_temp.lp3_order(19,1);
set role authenticated;
select pg_temp.actor(13,'aal2');
select pg_temp.prepare(19,1000,1);
insert into context select 'shipment-19-1',public.core_fulfilment_operation(pg_temp.order_id(19),pg_temp.uid(1004),'assign_delivery_partner',
  pg_temp.assign(19,1)||'{"pickup_location":"Mysuru dispatch"}')->>'shipment_id';
insert into context select 'lp2-assignment-19-1',public.core_lp2_admin_history(pg_temp.shipment(19))#>>'{0,id}';
select public.core_logistics_shipment(pg_temp.shipment(19),'schedule',jsonb_build_object('pickup_at',now()+interval '4 hours'));
select pg_temp.actor(10,'aal2');
select public.core_lp2_act(pg_temp.assignment(19),pg_temp.uid(1005),'accept',0);
select pg_temp.ok(public.core_lp2_shipments(target=>pg_temp.assignment(19))#>>'{rows,0,warehouse_pickup_at}' is not null,
  'assigned partner receives the authoritative warehouse pickup time');
select public.core_lp4_inbox();
select public.core_lp4_inbox();
reset role;
select pg_temp.ok((select count(*)=1 from public.core_lp4_notifications where partner_id=pg_temp.v('partner')::uuid
  and subject=pg_temp.assignment(19) and event_key like '%:upcoming:%'),'repeated reads materialize one upcoming reminder per scheduled pickup');
select pg_temp.ok((select count(*)=27 from public.core_lp4_notifications where partner_id=pg_temp.v('partner')::uuid
  and title='Settlement payment recorded'),'duplicate finance RPC retry generates no duplicate transaction notification');
select pg_temp.ok(exists(select from public.core_lp4_notifications where partner_id=pg_temp.v('partner')::uuid and title='Delivery proof approved')
  and exists(select from public.core_lp4_notifications where partner_id=pg_temp.v('partner')::uuid and title='Delivery proof rejected')
  and exists(select from public.core_lp4_notifications where partner_id=pg_temp.v('partner')::uuid and title='Delivery reattempt approved')
  and exists(select from public.core_lp4_notifications where partner_id=pg_temp.v('partner')::uuid and title='New reverse pickup assignment'),
  'authorized LP3 source events generate partner-specific notifications');
insert into context select 'lp4-notice',id from public.core_lp4_notifications
  where subject=pg_temp.assignment(19) and event_key like '%:upcoming:%';
set role authenticated;
select pg_temp.actor(11,'aal2');
select pg_temp.denied($$select public.core_lp4_mark_notification(pg_temp.v('lp4-notice')::uuid)$$,'PT404');
select pg_temp.actor(10,'aal2');
select public.core_lp4_mark_notification(pg_temp.v('lp4-notice')::uuid);
select public.core_lp4_mark_notification(pg_temp.v('lp4-notice')::uuid);
reset role;
select pg_temp.ok((select count(*)=1 from public.core_lp4_notification_reads where notification_id=pg_temp.v('lp4-notice')::uuid),
  'marking a notification read is idempotent and per account');
insert into auth.users(id,email,email_confirmed_at) values(pg_temp.uid(20),'same-partner@example.test',now());
insert into public.core_logistics_applications(user_id,email,partner_id,status,profile)
  values(pg_temp.uid(20),'same-partner@example.test',pg_temp.v('partner')::uuid,'approved','{}');
set role authenticated;
select pg_temp.actor(20,'aal2');
select pg_temp.ok((public.core_lp4_inbox()->>'unread')::int=(public.core_lp4_inbox()->>'count')::int,
  'another authorized account on the same partner starts with independent unread state');
select public.core_lp4_mark_notification(pg_temp.v('lp4-notice')::uuid);
reset role;
select pg_temp.ok((select count(*)=2 from public.core_lp4_notification_reads where notification_id=pg_temp.v('lp4-notice')::uuid),
  'same-partner accounts each retain their own read receipt');
update public.core_logistics_applications set status='suspended' where user_id=pg_temp.uid(20);
set role authenticated;
select pg_temp.actor(20,'aal2');
select pg_temp.denied($$select public.core_lp4_report('recorded_payments')$$,'42501');
select pg_temp.actor(10,'aal2');
select public.core_lp4_mark_notification(pg_temp.v('lp4-notice')::uuid,false);
select pg_temp.actor(13,'aal2');
select public.core_fulfilment_operation(pg_temp.order_id(19),pg_temp.uid(1006),'assign_delivery_partner',
  pg_temp.assign(19,1,pg_temp.uid(751))||'{"pickup_location":"Mysuru dispatch","note":"Synthetic reassignment by warehouse"}');
reset role;
select pg_temp.ok(exists(select from public.core_lp4_notifications where partner_id=pg_temp.v('partner')::uuid
  and subject=pg_temp.assignment(19) and event_key like '%:withdrawn'),'reassignment generates a withdrawal for the old partner');
set role authenticated;
select pg_temp.actor(10,'aal2');
select pg_temp.ok(public.core_lp2_shipments(target=>pg_temp.assignment(19))#>'{rows,0,warehouse_pickup_at}'='null',
  'the historical notification link does not expose the replacement pickup schedule');
reset role;
delete from public.core_lp2_enrolled_partners where partner_id=pg_temp.v('partner')::uuid;
set role authenticated;
select pg_temp.actor(10,'aal2');
select pg_temp.denied($$select public.core_lp4_dashboard(current_date,current_date)$$,'42501');
select pg_temp.denied($$select public.core_lp4_inbox()$$,'42501');
reset role;
insert into public.core_lp2_enrolled_partners(partner_id) values(pg_temp.v('partner')::uuid);
update public.delivery_partners set active=false,suspended_at=now() where id=pg_temp.v('partner')::uuid;
set role authenticated;
select pg_temp.actor(10,'aal2');
select pg_temp.denied($$select public.core_lp4_statement(pg_temp.v('lp4-statement')::uuid)$$,'42501');
select pg_temp.denied($$select public.core_lp4_mark_notification(pg_temp.v('lp4-notice')::uuid)$$,'42501');
reset role;
