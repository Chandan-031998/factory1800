-- All data lives on a disposable local Unix socket. The inherited suites use synthetic payment events.
\ir core_hd5_rider_finance.sql

begin;
update public.core_hd4_settings set automatic_confirmation=false;
insert into public.core_hd5_rates(partner_id,require_otp) values(pg_temp.uid(1110),true)
on conflict(partner_id) do update set require_otp=true;
update public.core_hd2_rider_limits set max_active=20 where partner_id=pg_temp.uid(1110);
update public.core_hd2_lanes set capacity=20,next_day=false,rider_fee_paise=6500 where id=pg_temp.v('hd2-lane')::uuid;
insert into auth.users(id,email,email_confirmed_at) values(pg_temp.uid(1800),'hyperlocal-buyer@example.test',now());
insert into public.carts(id,user_id) values(pg_temp.uid(1801),pg_temp.uid(1800));
insert into public.cart_items(cart_id,variant_id,quantity) values(pg_temp.uid(1801),pg_temp.uid(51),1);

set local role authenticated;
select pg_temp.actor(1800);
insert into context select 'final-quote',public.core_hd2_checkout_offer(null,'standard',null,pg_temp.address())::text;
select pg_temp.ok((pg_temp.v('final-quote')::jsonb#>>'{delivery_promise,starts_at}')::timestamptz::date=current_date,
  'eligible local inventory receives an actual same-day checkout promise');
reset role;
set local role service_role;
insert into context select 'order-1800',public.cashfree_start_checkout(pg_temp.uid(1800),'hyperlocal-final-fixture',
  jsonb_build_object('shipping_address',pg_temp.address(),'checkout_terms',pg_temp.v('final-quote')::jsonb->'checkout_terms'));
insert into context values('total-1800',pg_temp.v('final-quote')::jsonb->>'total_paise');
reset role;
set local role authenticated;
select pg_temp.actor(13,'aal2');
select pg_temp.denied($$select pg_temp.prepare(1800,1810,1)$$,'confirmed');
reset role;
set local role service_role;
select public.cashfree_verify_order(pg_temp.merchant(1800),pg_temp.remote(1800,'PAID'),
  pg_temp.attempt(1800,'hyperlocal-final-payment','SUCCESS'));
reset role;

set local role authenticated;
select pg_temp.actor(13,'aal2');
select pg_temp.prepare(1800,1810,1);
insert into context select 'shipment-1800-1',public.core_fulfilment_operation(pg_temp.order_id(1800),pg_temp.uid(1815),'assign_delivery_partner',
  pg_temp.assign(1800,1,pg_temp.uid(1110))||'{"pickup_location":"Mysuru dispatch"}')->>'shipment_id';
insert into context select 'lp2-assignment-1800-1',
  public.core_lp2_admin_history(pg_temp.shipment(1800))#>>'{0,id}';

select pg_temp.actor(1100,'aal2');
select public.core_lp2_act(pg_temp.assignment(1800),pg_temp.uid(1816),'accept',0);
select pg_temp.denied($$select public.core_lp2_act(pg_temp.assignment(1800),pg_temp.uid(1817),'in_transit',1)$$,'Physical handover');
select pg_temp.actor(13,'aal2');
select pg_temp.parcel_step(1800,1,1818,'ready_for_handover');
select pg_temp.actor(1100,'aal2');
select public.core_lp2_act(pg_temp.assignment(1800),pg_temp.uid(1819),'acknowledge',1);
select pg_temp.actor(13,'aal2');
select pg_temp.parcel_step(1800,1,1820,'handed_over');
select pg_temp.actor(1100,'aal2');
select public.core_lp2_act(pg_temp.assignment(1800),pg_temp.uid(1821),'in_transit',2);
select public.core_lp2_act(pg_temp.assignment(1800),pg_temp.uid(1822),'out_for_delivery',3);

select pg_temp.actor(1800);
select pg_temp.ok((public.my_storefront_order_detail(pg_temp.order_id(1800))#>'{tracking,platform_packages}')
  @> '[{"status":"out_for_delivery"}]'::jsonb
  and public.my_storefront_order_detail(pg_temp.order_id(1800))#>>'{tracking,delivery_promise,starts_at}'
    =pg_temp.v('final-quote')::jsonb#>>'{delivery_promise,starts_at}',
  'customer sees transit progress and the original accepted promise');
insert into context select 'final-code',public.core_hd4_issue(pg_temp.order_id(1800),pg_temp.shipment(1800))->>'code';
select pg_temp.actor(11,'aal2');
select pg_temp.denied($$select public.core_hd4_verify(pg_temp.assignment(1800),pg_temp.uid(1823),pg_temp.v('final-code'))$$,'PT404');
select pg_temp.actor(1100,'aal2');
select pg_temp.ok(public.core_hd4_verify(pg_temp.assignment(1800),pg_temp.uid(1824),pg_temp.v('final-code'))->>'status'='review_pending',
  'same-day rider verifies OTP into staff review');
reset role;
select pg_temp.ok((select delivered_at is null from public.shipments where id=pg_temp.shipment(1800)),
  'OTP review alone does not finalize the parcel in default mode');

set local role authenticated;
select pg_temp.actor(13,'aal2');
select public.core_lp3_action(pg_temp.lp3_case('proof',pg_temp.shipment(1800)),'proof',pg_temp.uid(1825),'approve',1,
  '{"note":"Approved synthetic full-workflow OTP confirmation"}');
reset role;
select pg_temp.ok((select count(*)=1 from public.inventory_transactions where transaction_type='sale'
    and reference_type='core_package' and reference_id=pg_temp.packid(1800))
  and (select released_at is not null and rider_fee_paise=6500 from public.core_hd2_reservations where order_id=pg_temp.order_id(1800)),
  'verified delivery releases capacity and preserves one inventory commitment and the promised rider fee');

set local role authenticated;
select pg_temp.actor(12,'aal2');
insert into context select 'final-batch',public.core_logistics_finance('create',jsonb_build_object('partner_id',pg_temp.uid(1110),
  'from',current_date,'to',current_date,'cycle','daily','reference','HYPERLOCAL-FINAL-FIXTURE','note','Same-day delivery verified',
  'shipments',jsonb_build_array(pg_temp.shipment(1800)),'returns','[]'::jsonb))->>'id';
select public.core_logistics_finance('status',jsonb_build_object('id',pg_temp.v('final-batch'),'status','under_review'));
select public.core_logistics_finance('status',jsonb_build_object('id',pg_temp.v('final-batch'),'status','approved'));
select public.core_logistics_finance('payment',jsonb_build_object('id',pg_temp.v('final-batch'),'bank_reference','HYPERLOCAL-SYNTHETIC-RECEIPT',
  'amount_paise',1500,'method','bank_transfer'));
select pg_temp.actor(1100,'aal2');
select pg_temp.ok((public.core_lp4_statement(pg_temp.v('final-batch')::uuid)
  @> '{"approved_paise":6500,"paid_paise":1500,"outstanding_paise":5000,"status":"partially_paid"}'::jsonb),
  'the same order produces the promised approved fee and correct partial-payout balance');
select pg_temp.actor(1800);
select pg_temp.ok(public.my_storefront_order_detail(pg_temp.order_id(1800))->>'status'='delivered'
  and public.core_hd4_customer_parcels(pg_temp.order_id(1800))='[]'::jsonb,'delivered tracking hides OTP issuance');
insert into context select 'final-return',(public.core_request_item_return(pg_temp.order_id(1800),'Synthetic return after delivery',
  null,'{}',jsonb_build_object(pg_temp.lineid(1800),1))).id;
select pg_temp.actor(12,'aal2');
select public.review_return(pg_temp.v('final-return')::uuid,'approved','Synthetic return approval');
reset role;
select pg_temp.ok((select status='approved' from public.return_requests where id=pg_temp.v('final-return')::uuid)
  and not public.core_storefront_cod_enabled(),'existing return approval still works and COD checkout stays disabled');
rollback;
