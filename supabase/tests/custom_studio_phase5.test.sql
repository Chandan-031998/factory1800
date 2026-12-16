begin;
create function pg_temp.fixture(n int) returns uuid language sql immutable
as $$ select ('d3300000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid $$;
create function pg_temp.check_ok(test boolean,label text) returns void language plpgsql
as $$ begin if test is distinct from true then raise exception '%',label; end if; end $$;
create function pg_temp.denied(statement text,expected text) returns void language plpgsql
as $$ begin
  begin execute statement; exception when others then if sqlstate=expected then return; end if; raise; end;
  raise exception 'Expected failure for %',statement;
end $$;
create function pg_temp.id_of(target uuid) returns uuid language sql stable
as $$ select id from public.customisation_production_orders where request_id=target $$;
create temp table phases(name text,id uuid);
grant all on phases to authenticated,service_role;

insert into auth.users(id) select pg_temp.fixture(n) from generate_series(1,4) n;
update auth.users set email='confirmed@example.test',email_confirmed_at=now() where id=pg_temp.fixture(2);
insert into public.website_settings(key,value) values('business_name','"Fixture Studio"'),('business_address','"Fixture Address"'),
  ('invoice_prefix','"TEST-INV"'),('gst_number','"TEST-GST"') on conflict(key) do update set value=excluded.value;
update public.website_settings
  set value=value || '{"legal_name":"Fixture Studio","registered_office":"Fixture Address","gstin":"TEST-GST"}'::jsonb
  where key='business_identity';
insert into public.roles(code,name) values('admin','Admin') on conflict(code) do nothing;
insert into public.user_roles(user_id,role_id) select pg_temp.fixture(1),id from public.roles where code='admin';
insert into public.customisation_categories(id,slug,label) values(pg_temp.fixture(10),'phase-five-fixture','Fixture accessories');
insert into public.customisation_requests(id,customer_id,reference,status,category_id,category_label,product_name,quantity,submitted_at,contact_name,contact_email)
select pg_temp.fixture(n),pg_temp.fixture(2),'F18-CUS-9880'||n,case when n=14 then 'awaiting_design_approval' else 'design_approved' end,
  pg_temp.fixture(10),'Fixture accessories','Custom watch',1,now(),'Test customer','fixture@example.test' from generate_series(11,14) n;
insert into public.customisation_quotations(id,request_id,number,version,status,quotation_date,valid_until,production_days,terms,
  advance_bps,tax_bps,discount_paise,subtotal_paise,internal_total_paise,tax_paise,total_paise,advance_paise,remaining_paise,
  customer_name,product_name,request_reference,created_by,sent_at)
select pg_temp.fixture(20+n),pg_temp.fixture(n),'F18-Q-9880'||n,1,'accepted',current_date,current_date+15,5,'',
  5000,1000,0,100000,0,10000,110000,55000,55000,'Test customer','Custom watch','F18-CUS-9880'||n,pg_temp.fixture(1),now()
from generate_series(11,14) n;
insert into public.customisation_designs(id,request_id,version,status,description,created_by,sent_at)
select pg_temp.fixture(40+n),pg_temp.fixture(n),1,'approved','Approved design',pg_temp.fixture(1),now() from generate_series(11,13) n;
insert into public.customisation_design_approvals(design_id,customer_id,decision)
select pg_temp.fixture(40+n),pg_temp.fixture(2),'approved' from generate_series(11,13) n;

set local role authenticated;
set local "request.jwt.claims"='{"sub":"d3300000-0000-4000-8000-000000000002","aal":"aal1"}';
select pg_temp.denied($$select public.studio_record_payment(pg_temp.fixture(11),'payment',55000,'FAKE')$$,'42501');
select pg_temp.denied($$select public.studio_gateway_prepare(pg_temp.fixture(11),pg_temp.fixture(2),'advance')$$,'42501');
select pg_temp.denied($$select * from public.customisation_payment_ledger$$,'42501');
select pg_temp.denied($$select public.studio_financial_report(current_date,current_date,'day')$$,'42501');
select public.studio_order_billing(pg_temp.fixture(11),'{"name":"Billing Contact","line1":"17 Test Lane","city":"Mysuru","state":"Karnataka","pin":"570001"}');

set local "request.jwt.claims"='{"sub":"d3300000-0000-4000-8000-000000000001","aal":"aal2"}';
select pg_temp.denied($$select public.studio_record_payment(pg_temp.fixture(14),'payment',55000,'NO-DESIGN')$$,'22023');
select public.studio_production_template_save(pg_temp.fixture(10),
  array['order_confirmed','manufacturing','quality_inspection','ready_for_dispatch','shipped','delivered','completed'],true);
select public.studio_commerce_settings('{"email_notifications":true,"minimum_order_quantity":1,"max_bytes":10485760,"allowed_types":["image/jpeg","application/pdf"],"cancellation_limit":"before_dispatch","vendor_balance_gate":"completed"}');
select public.studio_record_payment(pg_temp.fixture(11),'payment',25000,'MANUAL-1');
select pg_temp.check_ok(public.studio_commerce_detail(pg_temp.fixture(11))->>'order_reference' is null,'Partial advance does not confirm');
select pg_temp.denied($$select public.studio_record_payment(pg_temp.fixture(11),'payment',30000,'manual-1')$$,'23505');
select public.studio_record_payment(pg_temp.fixture(11),'payment',30000,'MANUAL-2');
select pg_temp.check_ok(public.studio_commerce_detail(pg_temp.fixture(11))->>'order_reference' like 'F18-CO-%','Advance confirms exactly one order');
select pg_temp.check_ok((public.studio_commerce_detail(pg_temp.fixture(11))->>'balance_paise')::integer=55000,'Remaining balance after two tenders');
select 'ok 1 - Manual payment, advance gating, transaction uniqueness and stable reference';

set local role service_role;
set local "request.jwt.claims"='{"role":"service_role"}';
select pg_temp.denied($$select public.studio_gateway_prepare(pg_temp.fixture(12),pg_temp.fixture(3),'full')$$,'42501');
insert into phases values('gateway',(public.studio_gateway_prepare(pg_temp.fixture(12),pg_temp.fixture(2),'full')->>'id')::uuid);
select pg_temp.check_ok(not (public.studio_gateway_prepare(pg_temp.fixture(12),pg_temp.fixture(2),'advance')->>'create')::boolean,'Existing checkout is reused');
select public.studio_gateway_bind((select id from phases where name='gateway'),'plink_studio12','https://rzp.io/i/studio12');
select pg_temp.denied($$select public.studio_gateway_event('bad-amount','captured',(select id from phases where name='gateway'),
  'plink_studio12','pay_studio12',10000,'INR')$$,'22023');
select public.studio_gateway_event('refund-12','refund',null,null,'rfnd_studio12',10000,'INR','pay_studio12');
select public.studio_gateway_event('capture-12','captured',(select id from phases where name='gateway'),'plink_studio12','pay_studio12',110000,'INR');
select public.studio_gateway_event('capture-12','captured',(select id from phases where name='gateway'),'plink_studio12','pay_studio12',110000,'INR');
select public.studio_gateway_event('capture-12-replayed','captured',(select id from phases where name='gateway'),'plink_studio12','pay_studio12',110000,'INR');
select public.studio_gateway_event('refund-12-replayed','refund',null,null,'rfnd_studio12',10000,'INR','pay_studio12');
insert into phases values('expired',(public.studio_gateway_prepare(pg_temp.fixture(13),pg_temp.fixture(2),'advance')->>'id')::uuid);
select public.studio_gateway_event('expiry-13','expired',(select id from phases where name='expired'),'plink_studio13',null,null,null);
select pg_temp.check_ok((public.studio_gateway_prepare(pg_temp.fixture(13),pg_temp.fixture(2),'advance')->>'create')::boolean,'Confirmed expiry permits retry');
select 'ok 2 - Gateway capture matching, failed and expired checkout, replay deduplication and verified refund';

set local role authenticated;
set local "request.jwt.claims"='{"sub":"d3300000-0000-4000-8000-000000000001","aal":"aal2"}';
select pg_temp.check_ok(jsonb_array_length(public.studio_commerce_detail(pg_temp.fixture(12))->'payments')=2,'Only one gateway capture and one refund');
select public.customisation_workflow_action(pg_temp.fixture(11),'start_production');
insert into phases values('order',pg_temp.id_of(pg_temp.fixture(11)));
select public.studio_production_action((select id from phases where name='order'),'advance','{"stage":"manufacturing"}');
select public.studio_production_action((select id from phases where name='order'),'advance','{"stage":"quality_inspection"}');
insert into phases values('failed-inspection',(public.studio_production_action((select id from phases where name='order'),'inspect',
  '{"checks":{"condition":"fail","material":"pass","colour":"pass","design":"pass","measurements":"not_applicable","finishing":"pass","quantity":"pass"},"defects":"Scratch"}')->>'id')::uuid);
select public.studio_production_action((select id from phases where name='order'),'inspection_review',
  jsonb_build_object('id',(select id from phases where name='failed-inspection'),'outcome','rework_required','note','Repair the case'));
select pg_temp.denied($$select public.studio_production_action((select id from phases where name='order'),'advance','{"stage":"ready_for_dispatch"}')$$,'22023');
select public.studio_production_action((select id from phases where name='order'),'advance','{"stage":"quality_inspection"}');
insert into phases values('passed-inspection',(public.studio_production_action((select id from phases where name='order'),'inspect',
  '{"checks":{"condition":"pass","material":"pass","colour":"pass","design":"pass","measurements":"not_applicable","finishing":"pass","quantity":"pass"}}')->>'id')::uuid);
select public.studio_production_action((select id from phases where name='order'),'inspection_review',
  jsonb_build_object('id',(select id from phases where name='passed-inspection'),'outcome','passed','note','Repair verified'));
select public.studio_production_action((select id from phases where name='order'),'advance','{"stage":"ready_for_dispatch"}');
select pg_temp.denied($$select public.studio_production_action((select id from phases where name='order'),'dispatch',
  jsonb_build_object('courier','Fixture','tracking_number','QA-11','dispatch_date',current_date,'estimated_delivery',current_date))$$,'22023');
reset role;
select pg_temp.denied($$update public.customisation_payment_ledger set amount_paise=1 where external_reference='MANUAL-1'$$,'55000');
set local role authenticated;
select public.studio_record_payment(pg_temp.fixture(11),'payment',55000,'BALANCE-11');
select public.studio_record_cost(pg_temp.fixture(11),'packaging',2500,'BOX-11','Factory packing materials');
select public.studio_production_action((select id from phases where name='order'),'dispatch',
  jsonb_build_object('courier','Fixture','tracking_number','QA-11','dispatch_date',current_date,'estimated_delivery',current_date));
select public.studio_production_action((select id from phases where name='order'),'deliver',jsonb_build_object('delivered_on',current_date));
select public.customisation_workflow_action(pg_temp.fixture(11),'complete_production');
select pg_temp.check_ok((public.studio_financial_report(current_date-2,current_date+2,'category')#>>'{0,revenue}')::integer=100000,'Delivered revenue excludes tax');
select pg_temp.check_ok((public.studio_financial_report(current_date-2,current_date+2,'category')#>>'{0,gross_profit}')::integer=97500,'Gross profit subtracts actual costs and excludes open advances');
select 'ok 3 - Balance required for dispatch, cost ledger and tax-exclusive recognised revenue';

set local "request.jwt.claims"='{"sub":"d3300000-0000-4000-8000-000000000003","aal":"aal1"}';
select pg_temp.denied($$select public.studio_commerce_detail(pg_temp.fixture(11))$$,'42501');
set local "request.jwt.claims"='{"sub":"d3300000-0000-4000-8000-000000000002","aal":"aal1"}';
select pg_temp.check_ok(public.studio_order_reference_lookup(public.studio_commerce_detail(pg_temp.fixture(11))->>'order_reference')=pg_temp.fixture(11),'Owner lookup resolves the order number');
select pg_temp.check_ok(public.studio_commerce_detail(pg_temp.fixture(11))->'costs'='null','Customer cannot read internal costs');
select pg_temp.check_ok((public.studio_customer_metrics()->>'completed')::int=1,'Customer metrics count owned orders');
select pg_temp.denied($$select public.studio_order_service(pg_temp.fixture(11),'cancellation','Past delivery')$$,'42501');
insert into phases values('support',public.studio_order_service(pg_temp.fixture(11),'support','Care instructions, please'));
insert into phases values('cancel',public.studio_order_service(pg_temp.fixture(12),'cancellation','Request to cancel'));
set local "request.jwt.claims"='{"sub":"d3300000-0000-4000-8000-000000000001","aal":"aal2"}';
select pg_temp.check_ok((select count(*) from public.notifications
  where user_id=pg_temp.fixture(1) and type='studio.support_received'
    and data->>'customisation_request_id'=pg_temp.fixture(11)::text)=1,
  'Service request notifies the current admin role once');
select public.studio_order_service(pg_temp.fixture(11),'resolve','See the product care guide.',(select id from phases where name='support'));
select public.studio_order_service(pg_temp.fixture(12),'resolve','Cancellation accepted.',(select id from phases where name='cancel'));
select pg_temp.check_ok(public.studio_commerce_detail(pg_temp.fixture(12))->>'status'='cancelled','Admin can approve an eligible cancellation');
select 'ok 4 - Customer ownership, private costs, cancellation gate and support';

set local "request.jwt.claims"='{"sub":"d3300000-0000-4000-8000-000000000003","aal":"aal1"}';
select pg_temp.denied($$select public.studio_financial_document('invoice',pg_temp.fixture(11))$$,'42501');
set local "request.jwt.claims"='{"sub":"d3300000-0000-4000-8000-000000000002","aal":"aal1"}';
select pg_temp.check_ok(public.studio_financial_document('invoice',pg_temp.fixture(11))->>'party'='Billing Contact','Invoice uses confirmation billing snapshot');
select pg_temp.check_ok(public.studio_financial_document('invoice',pg_temp.fixture(11))#>>'{company,gst_number}'='TEST-GST','Invoice uses configured tax registration');
set local role service_role;
with claimed as (select public.studio_email_claim() rows)
  insert into phases select 'email-id',(rows->0->>'id')::uuid from claimed where jsonb_array_length(rows)>0;
select pg_temp.check_ok((select id from phases where name='email-id') is not null,'Confirmed recipient notifications are queued');
select pg_temp.check_ok(jsonb_array_length(public.studio_email_claim())=0,'An active lease prevents double sends');
select 'ok 5 - Authorised document bindings and idempotent email leases';

reset role;
insert into public.vendors(id,created_by_user_id,store_name,business_name,business_type,business_email,business_phone,status)
values(pg_temp.fixture(80),pg_temp.fixture(4),'Studio Maker','Studio Maker','individual','maker@example.test','9876543210','approved');
insert into public.vendor_users(vendor_id,user_id,role) values(pg_temp.fixture(80),pg_temp.fixture(4),'owner');
insert into public.customisation_vendor_settlements(id,production_id,vendor_id,agreed_paise)
values(pg_temp.fixture(81),(select id from phases where name='order'),pg_temp.fixture(80),15000);
set local role authenticated;
set local "request.jwt.claims"='{"sub":"d3300000-0000-4000-8000-000000000001","aal":"aal2"}';
insert into phases values('payout',(public.studio_production_action((select id from phases where name='order'),'settlement_payment',
  '{"amount_paise":15000,"kind":"balance","note":"VENDOR-TRANSFER-33"}')->>'id')::uuid);
select public.studio_settlement_proof((select id from phases where name='payout'));
select public.studio_settlement_adjust((select id from phases where name='payout'),5000,'VENDOR-CORR-33','Partial transfer reversed');
select pg_temp.check_ok((public.studio_vendor_outstanding(0)#>>'{0,outstanding}')::int=5000,'Reversal restores the corresponding outstanding balance');
select pg_temp.denied($$select public.studio_settlement_adjust((select id from phases where name='payout'),11000,'OVER','Excess reversal')$$,'22023');
set local "request.jwt.claims"='{"sub":"d3300000-0000-4000-8000-000000000004","aal":"aal1"}';
select pg_temp.check_ok(public.studio_financial_document('settlement',pg_temp.fixture(81))#>>'{settlement,paid}'='10000','Vendor statement includes the corrected balance');
select pg_temp.denied($$select public.studio_settlement_proof((select id from phases where name='payout'))$$,'42501');
select pg_temp.denied($$select public.studio_vendor_outstanding(0)$$,'42501');
select 'ok 6 - Outstanding settlements, immutable correction entries and private proof scope';
rollback;
