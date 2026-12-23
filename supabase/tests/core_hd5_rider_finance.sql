\ir core_hd4_delivery_otp.sql

begin;
select pg_temp.ok((select not enabled from public.core_hd5_collection_settings)
  and not public.core_storefront_cod_enabled(),'HD5 defaults leave collection and COD checkout disabled');
select pg_temp.ok(not has_table_privilege('authenticated','public.core_hd5_collection_events','insert')
  and not has_function_privilege('authenticated','public.core_hd5_summary(uuid,text)','execute'),
  'collection ledger and partner-level summary are private');
set local role authenticated;
select pg_temp.actor(1100,'aal2');
select pg_temp.denied($$select public.core_hd5_admin()$$,'42501');
select pg_temp.ok((public.core_hd5_my_earnings('daily')->>'verified')::integer>=2,'verified prepaid deliveries appear in rider reporting');
select pg_temp.actor(12,'aal2');
select public.core_hd5_admin('rates',jsonb_build_object('partner_id',pg_temp.uid(1110),'delivery_paise',6500,
  'reverse_paise',4500,'hold_days',1,'require_otp',false));
select pg_temp.ok((public.core_hd5_admin('read',jsonb_build_object('partner_id',pg_temp.uid(1110)))
  #>>'{balances,held_deliveries}')::integer>=2,'authorized reporting includes deliveries under a configured hold');
select pg_temp.ok(public.core_logistics_finance('eligible',jsonb_build_object('partner_id',pg_temp.uid(1110),
  'from',current_date,'to',current_date))='[]'::jsonb,'reconciliation hold excludes affected settlement lines');
select public.core_hd5_admin('rates',jsonb_build_object('partner_id',pg_temp.uid(1110),'delivery_paise',6500,
  'reverse_paise',4500,'hold_days',0,'require_otp',false));
insert into context select 'hd5-batch',public.core_logistics_finance('create',jsonb_build_object('partner_id',pg_temp.uid(1110),
  'from',current_date,'to',current_date,'cycle','daily','reference','HD5 synthetic settlement','note','Synthetic approved delivery work',
  'shipments',jsonb_build_array(pg_temp.shipment(1400,1),pg_temp.shipment(1400,2)),'returns','[]'::jsonb,
  'rider_extras',jsonb_build_array(jsonb_build_object('kind','incentive','amount_paise',600,'note','Synthetic performance incentive'),
    jsonb_build_object('kind','additional_charge','amount_paise',300,'note','Synthetic additional charge'),
    jsonb_build_object('kind','adjustment','amount_paise',-100,'note','Synthetic reviewed correction'))))->>'id';
select pg_temp.actor(1100,'aal2');
select pg_temp.ok((public.core_hd5_my_earnings('daily')->>'proposed_paise')::integer>0
  and (public.core_hd5_my_earnings('daily')->>'approved_paise')::integer=0,'proposed rider earnings remain distinct from approved pay');
select pg_temp.actor(12,'aal2');
select public.core_logistics_finance('status',jsonb_build_object('id',pg_temp.v('hd5-batch'),'status','under_review'));
select public.core_logistics_finance('status',jsonb_build_object('id',pg_temp.v('hd5-batch'),'status','approved'));
select public.core_logistics_finance('payment',jsonb_build_object('id',pg_temp.v('hd5-batch'),'amount_paise',700,
  'bank_reference','hd5-fixture-1','method','bank_transfer'));
select public.core_logistics_finance('payment',jsonb_build_object('id',pg_temp.v('hd5-batch'),'amount_paise',700,
  'bank_reference','HD5-FIXTURE-1','method','bank_transfer'));
reset role;
select pg_temp.ok((select count(*)=1 and sum(amount_paise)=700 from public.core_logistics_settlement_payments
  where settlement_id=pg_temp.v('hd5-batch')::uuid),'duplicate payout reference creates one partial payment');
select pg_temp.ok((select status='partially_paid' and adjustment_paise=800 from public.core_logistics_settlements
  where id=pg_temp.v('hd5-batch')::uuid),'typed extras are approved in the existing settlement ledger');
set local role authenticated;
select pg_temp.actor(1100,'aal2');
select pg_temp.ok((public.core_hd5_my_earnings('weekly')->>'outstanding_paise')::integer>0
  and (public.core_hd5_my_earnings('monthly')->>'paid_paise')::integer>=700,'weekly balance and monthly recorded payouts are visible');
reset role;

-- Synthetic COD candidates only. Restore checkout before exercising the reconciliation gate.
insert into auth.users(id,email,email_confirmed_at)
values(pg_temp.uid(1600),'hd5-cash@example.test',now()),(pg_temp.uid(1601),'hd5-upi@example.test',now());
insert into public.carts(id,user_id) values(pg_temp.uid(1610),pg_temp.uid(1600)),(pg_temp.uid(1611),pg_temp.uid(1601));
insert into public.cart_items(cart_id,variant_id,quantity)
values(pg_temp.uid(1610),pg_temp.uid(51),1),(pg_temp.uid(1611),pg_temp.uid(51),1);
update public.core_fulfilment_config set enabled=true where singleton;

update public.core_shipping_pins set cod_enabled=true where method_code='standard' and pin='570001';
update public.core_logistics_coverage set cod=true where partner_id=pg_temp.uid(1110) and method_code='standard';
insert into public.website_settings(key,value) values('cod_eligible',to_jsonb(true)) on conflict(key) do update set value=excluded.value;
set local role authenticated;
select pg_temp.actor(1600);
insert into context select 'order-1600',public.create_order(pg_temp.address(),'hd5-fixture-cash',p_payment_method=>'cod')::text;
select pg_temp.actor(1601);
insert into context select 'order-1601',public.create_order(pg_temp.address(),'hd5-fixture-upi',p_payment_method=>'cod')::text;
reset role;
update public.website_settings set value='false' where key='cod_eligible';
update public.core_shipping_pins set cod_enabled=false where method_code='standard' and pin='570001';
update public.cashfree_settings set enabled=false,refund_enabled=false;
set local role authenticated;
select pg_temp.actor(13,'aal2');
do $$
declare n integer;
begin
  for n in 1600..1601 loop
    perform pg_temp.actor(13,'aal2');
    perform pg_temp.prepare(n,1700+(n-1600)*20,1);
    insert into context select 'shipment-'||n||'-1',public.core_fulfilment_operation(pg_temp.order_id(n),
      pg_temp.uid(1705+(n-1600)*20),'assign_delivery_partner',pg_temp.assign(n,1,pg_temp.uid(1110))||
        '{"pickup_location":"Mysuru dispatch"}')->>'shipment_id';
    insert into context select 'lp2-assignment-'||n||'-1',public.core_lp2_admin_history(pg_temp.shipment(n))#>>'{0,id}';
    perform pg_temp.actor(1100,'aal2');
    perform public.core_lp2_act(pg_temp.assignment(n),pg_temp.uid(1706+(n-1600)*20),'accept',0);
    perform pg_temp.actor(13,'aal2');
    perform pg_temp.parcel_step(n,1,1707+(n-1600)*20,'ready_for_handover');
    perform pg_temp.parcel_step(n,1,1708+(n-1600)*20,'handed_over');
    perform pg_temp.parcel_step(n,1,1709+(n-1600)*20,'out_for_delivery');
  end loop;
end
$$;
reset role;
select pg_temp.ok((select charge_paise=6500 from public.core_manual_shipment_details where shipment_id=pg_temp.shipment(1600)),
  'configured example delivery rate is copied at assignment');
insert into context select 'hd5-amount-cash',total_paise::text from public.orders where id=pg_temp.order_id(1600);
insert into context select 'hd5-amount-upi',total_paise::text from public.orders where id=pg_temp.order_id(1601);
set local role authenticated;
select pg_temp.actor(12,'aal2');
select pg_temp.denied($$select public.core_hd5_collection(pg_temp.assignment(1600),pg_temp.uid(1770),'open')$$,'PT403');
reset role;
update public.core_hd5_collection_settings set enabled=true,merchant_account='fixture-merchant-account';
set local role authenticated;
select pg_temp.actor(12,'aal2');
select public.core_hd5_collection(pg_temp.assignment(1600),pg_temp.uid(1770),'open');
select public.core_hd5_collection(pg_temp.assignment(1601),pg_temp.uid(1771),'open');
select pg_temp.actor(1100,'aal2');
select public.core_hd5_collection(pg_temp.assignment(1600),pg_temp.uid(1772),'report','{"channel":"cash","amount_paise":20}');
select pg_temp.ok(public.core_hd5_my_collection(pg_temp.assignment(1600))->>'state'='discrepancy','short cash is reported for review');
select pg_temp.denied($$select public.core_hd5_collection(pg_temp.order_id(1600),pg_temp.uid(1773),'verify','{"note":"Invalid rider verification"}')$$,'42501');
select public.core_hd5_collection(pg_temp.assignment(1600),pg_temp.uid(1774),'report',
  jsonb_build_object('channel','cash','amount_paise',pg_temp.v('hd5-amount-cash')::integer));
select public.core_hd5_collection(pg_temp.assignment(1601),pg_temp.uid(1775),'report',
  jsonb_build_object('channel','upi','amount_paise',pg_temp.v('hd5-amount-upi')::integer));
select pg_temp.ok(public.core_hd5_my_collection(pg_temp.assignment(1601))->>'state'='awaiting_bank_credit','reporting UPI never verifies payment');
select pg_temp.actor(11,'aal2');
select pg_temp.ok(public.core_hd5_my_collection(pg_temp.assignment(1600)) is null,'other riders cannot read collection records');
select pg_temp.actor(13,'aal2');
select pg_temp.parcel_step(1600,1,1776,'delivered');
select pg_temp.parcel_step(1601,1,1777,'delivered');
select pg_temp.actor(12,'aal2');
select pg_temp.denied($$select public.core_hd5_collection(pg_temp.order_id(1600),pg_temp.uid(1778),'verify','{"note":"No genuine deposit receipt"}')$$,
  'Resolve the discrepancy');
select pg_temp.denied($$select public.core_fulfilment_operation(pg_temp.order_id(1600),pg_temp.uid(1784),'cod',jsonb_build_object(
  'collection','confirmed','amount_paise',pg_temp.v('hd5-amount-cash')::integer,'reference','HD5-PREMATURE-CONFIRMATION',
  'collected_on',current_date,'note','Fixture reconciliation must take precedence'))$$,
  'Verify the tracked doorstep collection');
select pg_temp.denied($$select public.core_hd5_collection(pg_temp.order_id(1601),pg_temp.uid(1779),'receipt',
  '{"note":"Rider reference only","reference":"UPI-SCREENSHOT","amount_paise":20}')$$,'unique private finance evidence');
select pg_temp.ok(not exists(select from jsonb_array_elements(public.core_logistics_finance('eligible',
  jsonb_build_object('partner_id',pg_temp.uid(1110),'from',current_date,'to',current_date))) item
  where item->>'id' in (pg_temp.shipment(1600)::text,pg_temp.shipment(1601)::text)),
  'delivered COD earns no payable line before verified reconciliation');

insert into context values('hd5-cash-evidence',pg_temp.uid(12)::text||'/hd5-finance/'||pg_temp.order_id(1600)::text||'/deposit.pdf'),
  ('hd5-upi-evidence',pg_temp.uid(12)::text||'/hd5-finance/'||pg_temp.order_id(1601)::text||'/credit.pdf');
insert into storage.objects(bucket_id,name,metadata)
values('logistics-evidence',pg_temp.v('hd5-cash-evidence'),'{"mimetype":"application/pdf","size":100}'),
  ('logistics-evidence',pg_temp.v('hd5-upi-evidence'),'{"mimetype":"application/pdf","size":100}');
insert into context select 'hd5-deposit',jsonb_build_object('note','Checked bank deposit fixture','reference','DEP-HD5-SYNTHETIC',
  'amount_paise',pg_temp.v('hd5-amount-cash')::integer,'evidence_path',pg_temp.v('hd5-cash-evidence'))::text;
select public.core_hd5_collection(pg_temp.order_id(1600),pg_temp.uid(1780),'receipt',pg_temp.v('hd5-deposit')::jsonb);
select public.core_hd5_collection(pg_temp.order_id(1600),pg_temp.uid(1780),'receipt',pg_temp.v('hd5-deposit')::jsonb);
select public.core_hd5_collection(pg_temp.order_id(1600),pg_temp.uid(1781),'verify','{"note":"Finance reconciled full synthetic deposit"}');
insert into context select 'hd5-bank',jsonb_build_object('note','Checked merchant bank credit fixture','reference','UPI-HD5-SYNTHETIC',
  'amount_paise',pg_temp.v('hd5-amount-upi')::integer,'evidence_path',pg_temp.v('hd5-upi-evidence'))::text;
select pg_temp.denied($$select public.core_hd5_collection(pg_temp.order_id(1601),pg_temp.uid(1782),'receipt',
  pg_temp.v('hd5-bank')::jsonb||'{"merchant_account":"personal-account"}')$$,'unique private finance evidence');
select public.core_hd5_collection(pg_temp.order_id(1601),pg_temp.uid(1782),'receipt',
  pg_temp.v('hd5-bank')::jsonb||'{"merchant_account":"fixture-merchant-account"}');
select public.core_hd5_collection(pg_temp.order_id(1601),pg_temp.uid(1783),'verify','{"note":"Finance reconciled full synthetic merchant credit"}');
select pg_temp.ok((select count(*)=2 from jsonb_array_elements(public.core_logistics_finance('eligible',
  jsonb_build_object('partner_id',pg_temp.uid(1110),'from',current_date,'to',current_date))) item
  where item->>'id' in (pg_temp.shipment(1600)::text,pg_temp.shipment(1601)::text)),
  'finance clearance releases both COD delivery earnings');
reset role;
update public.core_logistics_reverse set partner_id=pg_temp.uid(1110) where return_id=pg_temp.v('lp3-return')::uuid;
select pg_temp.ok((select charge_paise=4500 from public.core_logistics_reverse where return_id=pg_temp.v('lp3-return')::uuid),
  'managed rider reverse pickup receives the configured rate at assignment');
select pg_temp.ok((select count(*)=1 from public.core_hd5_collection_events where order_id=pg_temp.order_id(1600) and action='receipt'),
  'duplicate deposit operation is idempotent');
select pg_temp.ok((select count(*)=2 from public.orders where id in(pg_temp.order_id(1600),pg_temp.order_id(1601)) and payment_status='pending')
  and not public.core_storefront_cod_enabled() and (select not enabled from public.cashfree_settings),
  'reconciliation leaves order payments, COD checkout and Cashfree untouched');
rollback;
