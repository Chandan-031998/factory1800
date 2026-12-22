-- Use a fresh isolated database and a local Unix socket.
\if :{?HOST}
\else
  do $$ begin raise exception 'Pass a local Unix socket'; end $$;
  \quit
\endif
select inet_server_addr() is null and left(:'HOST',1)='/' and current_database() like 'fact18_phase3_%' as disposable \gset
\if :disposable
\else
  do $$ begin raise exception 'Disposable local fact18_phase3_* database required'; end $$;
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
insert into public.carts(id,user_id) select pg_temp.uid(n+60),pg_temp.uid(n) from generate_series(1,11) n;
insert into public.cart_items(cart_id,variant_id,quantity)
  select pg_temp.uid(n+60),pg_temp.uid(case when n=10 then 52 else 51 end),1 from generate_series(1,11) n;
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

select to_regclass('public.delivery_partners') is not null as local_delivery \gset
\if :local_delivery
insert into public.delivery_partners(id,name,contact_person,phone,office_address,city,state,pins,delivery_type,charge_paise,days_min,days_max)
values(pg_temp.uid(500),'Cashfree fixture partner','Synthetic contact','9876543210','Fixture dispatch office',
  'Mysuru','Karnataka',array['570001'],'local_courier',0,1,3);
\endif

-- Build accepted quotes in buyer scope, then open the order as the trusted verified-user Edge role.
do $$
declare n integer; quote jsonb; made uuid; input jsonb; repeating uuid;
begin
  for n in 1..11 loop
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

select pg_temp.ok((select status='pending' and payment_method='cashfree' and payment_status='pending'
  and total_paise=pg_temp.v('total-1')::integer from public.orders where id=pg_temp.order_id(1)),'unpaid checkout matches exact quote');
select pg_temp.ok((select count(*)=0 from public.vendor_orders where catalog_order_id=pg_temp.order_id(1)) and
  (select exists(select 1 from public.core_fulfilments where order_id=pg_temp.order_id(1))), 'online platform order has no vendor child');
set role authenticated;
select pg_temp.actor(2);
select pg_temp.ok(public.my_cashfree_payment(pg_temp.order_id(1)) is null,'foreign payment status denied');
select pg_temp.actor(13,'aal2');
select pg_temp.denied($$select public.core_fulfilment_operation(pg_temp.order_id(1),pg_temp.uid(301),'start','{}')$$,'confirmed');
select pg_temp.denied($$select public.update_order_status(pg_temp.order_id(1),'confirmed')$$,'verified payment');
reset role;

set role service_role;
select public.cashfree_verify_order(pg_temp.merchant(1),pg_temp.remote(1,'ACTIVE'),pg_temp.attempt(1,'failed-1','FAILED'));
select public.cashfree_verify_order(pg_temp.merchant(1),pg_temp.remote(1,'ACTIVE'),pg_temp.attempt(1,'pending-1','PENDING'));
select pg_temp.ok(public.cashfree_verify_order(pg_temp.merchant(1),pg_temp.remote(1,'PAID'),pg_temp.attempt(1,'paid-1','SUCCESS'))='paid','verified capture confirms order');
select public.cashfree_verify_order(pg_temp.merchant(1),pg_temp.remote(1,'PAID'),pg_temp.attempt(1,'paid-1','SUCCESS'));
select public.cashfree_verify_order(pg_temp.merchant(1),pg_temp.remote(1,'ACTIVE'),pg_temp.attempt(1,'paid-1','FAILED'));
select pg_temp.ok(public.cashfree_verify_order(pg_temp.merchant(3),pg_temp.remote(3,'PAID'),pg_temp.attempt(3,'wrong-value','SUCCESS',99))='exception','amount mismatch held for finance');
select pg_temp.ok(public.cashfree_verify_order(pg_temp.merchant(4),pg_temp.remote(4,'PAID'),pg_temp.attempt(4,'wrong-currency','SUCCESS',10000,'USD'))='exception','currency mismatch held for finance');
select public.cashfree_receive_event(pg_temp.merchant(1),'fixture-delivery','PAYMENT_SUCCESS_WEBHOOK');
select public.cashfree_receive_event(pg_temp.merchant(1),'fixture-delivery','PAYMENT_SUCCESS_WEBHOOK',true);
select pg_temp.ok(public.cashfree_receive_event(pg_temp.merchant(1),'fixture-delivery','PAYMENT_SUCCESS_WEBHOOK'),'processed provider delivery is replay safe');

select public.cashfree_verify_order(pg_temp.merchant(2),pg_temp.remote(2,'EXPIRED'),pg_temp.attempt(2,'expired-waiting','PENDING'));
select pg_temp.ok(public.cashfree_verify_order(pg_temp.merchant(2),pg_temp.remote(2,'EXPIRED'),pg_temp.attempt(2,'expired-waiting','USER_DROPPED'))='expired',
  'conclusive provider expiry following a dropped checkout releases the intent');
select public.cashfree_verify_order(pg_temp.merchant(2),pg_temp.remote(2,'EXPIRED'),'[]');
select public.cashfree_verify_order(pg_temp.merchant(2),pg_temp.remote(2,'PAID'),pg_temp.attempt(2,'late-2','SUCCESS'));
select public.cashfree_verify_order(pg_temp.merchant(1),pg_temp.remote(1,'PAID'),pg_temp.attempt(1,'extra-1','SUCCESS'));
select public.cashfree_verify_order(pg_temp.merchant(5),pg_temp.remote(5,'PAID'),pg_temp.attempt(5,'paid-5','SUCCESS'));
select public.cashfree_verify_order(pg_temp.merchant(6),pg_temp.remote(6,'PAID'),pg_temp.attempt(6,'paid-6','SUCCESS'));
reset role;
select pg_temp.ok((select count(*)=1 from public.payments where provider_payment_id='paid-1')
  and (select status='SUCCESS' from public.cashfree_attempts where provider_payment_id='paid-1'),'duplicate and stale events do not overwrite success');
select pg_temp.ok((select count(*)=4 from public.cashfree_attempts where order_id=pg_temp.order_id(1)),'multiple provider attempts retained');
select pg_temp.ok(not exists(select 1 from public.coupon_usage where order_id=pg_temp.order_id(2)) and
  (select count(*)=1 from public.inventory_transactions where reference_id=pg_temp.order_id(2) and transaction_type='release'),'expiry releases coupon and hold once');
select pg_temp.ok((select status='cancelled' from public.orders where id=pg_temp.order_id(2))
  and exists(select 1 from public.payments where order_id=pg_temp.order_id(2) and provider_payment_id='late-2'),'late capture is recorded without fulfilment');
select pg_temp.ok(exists(select 1 from public.cashfree_exceptions where order_id=pg_temp.order_id(1) and kind='additional_capture'),'additional genuine capture is visible');
select pg_temp.ok((select count(*)=0 from public.payments where provider_payment_id='wrong-currency'),'foreign currency excluded from INR metrics');
select pg_temp.ok((select count(*)=2 from public.payments where order_id=pg_temp.order_id(1) and status='paid'),'both genuine INR captures are visible');

set role authenticated;
select pg_temp.actor(13,'aal2');
select public.core_fulfilment_operation(pg_temp.order_id(1),pg_temp.uid(302),'start','{}');
select pg_temp.ok((select status='processing' from public.orders where id=pg_temp.order_id(1)),'verified buyer enters Phase 2B preparation');
select pg_temp.denied($$select public.cashfree_reserve_refund(pg_temp.order_id(5),null,pg_temp.uid(303),10000)$$,'Finance authorization');
select pg_temp.actor(12);
select pg_temp.denied($$select public.cashfree_reserve_refund(pg_temp.order_id(5),null,pg_temp.uid(303),10000)$$,'Finance authorization');
select pg_temp.actor(12,'aal2');
insert into context values('full-refund',public.cashfree_reserve_refund(pg_temp.order_id(5),null,pg_temp.uid(303),pg_temp.v('total-5')::integer));
select pg_temp.ok(public.cashfree_reserve_refund(pg_temp.order_id(5),null,pg_temp.uid(303),pg_temp.v('total-5')::integer)=
  pg_temp.v('full-refund')::uuid,'refund retry returns same reserved operation');
select pg_temp.denied($$select public.cashfree_reserve_refund(pg_temp.order_id(5),null,pg_temp.uid(304),pg_temp.v('total-5')::integer)$$,'eligible case');
reset role;
set role service_role;
select public.cashfree_verify_refund(pg_temp.v('full-refund')::uuid,
  pg_temp.refund(pg_temp.v('full-refund')::uuid,5,'PENDING',pg_temp.v('total-5')::integer,'paid-5'));
reset role;
select pg_temp.ok((select count(*)=0 from public.refunds where order_id=pg_temp.order_id(5)),'provider refund acceptance alone writes no financial refund');
set role service_role;
select public.cashfree_verify_refund(pg_temp.v('full-refund')::uuid,
  pg_temp.refund(pg_temp.v('full-refund')::uuid,5,'SUCCESS',pg_temp.v('total-5')::integer,'paid-5'));
select public.cashfree_verify_refund(pg_temp.v('full-refund')::uuid,
  pg_temp.refund(pg_temp.v('full-refund')::uuid,5,'SUCCESS',pg_temp.v('total-5')::integer,'paid-5'));
reset role;
select pg_temp.ok((select status='cancelled' and payment_status='refunded' and inventory_released_at is not null
  from public.orders where id=pg_temp.order_id(5)) and (select count(*)=1 from public.refunds where order_id=pg_temp.order_id(5)),
  'verified full refund cancels unshipped order and releases its hold once');

-- A genuine competing transaction must wait for the order lock held by expiry.
do $$
declare link text:=format('host=%s port=%s dbname=%s',current_setting('unix_socket_directories'),current_setting('port'),current_database());
  expiry text; payment text; paid_state text; locked boolean;
begin
  perform dblink_connect('expiry',link);
  perform dblink_connect('capture',link);
  perform dblink_exec('expiry','set role service_role');
  perform dblink_exec('capture','set role service_role');
  expiry:=format('select public.cashfree_verify_order(%L,%L,%L)',pg_temp.merchant(7),pg_temp.remote(7,'EXPIRED'),'[]');
  payment:=format('select public.cashfree_verify_order(%L,%L,%L)',pg_temp.merchant(7),pg_temp.remote(7,'PAID'),pg_temp.attempt(7,'race-capture','SUCCESS'));
  perform dblink_exec('expiry','begin');
  perform pg_temp.ok((select result from dblink('expiry',expiry) as response(result text))='expired','expiry transaction takes order lock');
  perform dblink_send_query('capture',payment);
  for attempt in 1..100 loop
    select exists(select 1 from pg_stat_activity where query=payment and cardinality(pg_blocking_pids(pid))>0) into locked;
    exit when locked;
    perform pg_sleep(.02);
    perform pg_stat_clear_snapshot();
  end loop;
  perform pg_temp.ok(locked,'capture waits for the same order lock');
  perform dblink_exec('expiry','commit');
  select result into paid_state from dblink_get_result('capture') as response(result text);
  perform pg_temp.ok(paid_state='expired','capture after expiry cannot confirm order');
  perform dblink_disconnect('expiry');
  perform dblink_disconnect('capture');
end $$;
select pg_temp.ok((select count(*)=1 from public.payments where provider_payment_id='race-capture')
  and exists(select 1 from public.cashfree_exceptions where reference='race-capture' and kind='late_capture'),
  'expiry race produces one capture and an exception');

-- Ship a verified order through ordinary Phase 2B operations, then complete an inspected return.
insert into context select 'line-6',id from public.order_items where order_id=pg_temp.order_id(6);
create function pg_temp.ship_op(n integer,action text,payload jsonb default '{}') returns jsonb language sql as $$
  select public.core_fulfilment_operation(pg_temp.order_id(6),pg_temp.uid(n),action,payload)
$$;
set role authenticated;
select pg_temp.actor(13,'aal2');
select pg_temp.ship_op(320,'start');
select pg_temp.ship_op(321,'pick',jsonb_build_object('item_id',pg_temp.v('line-6'),'quantity',1,'sku','PHASE3-41'));
select pg_temp.ship_op(322,'inspect',jsonb_build_object('item_id',pg_temp.v('line-6'),'status','passed',
  'checks','{"product":true,"variant":true,"quantity":true,"colour":true,"condition":true,"damage":true,"packaging":true,"size":"not_applicable"}'::jsonb));
insert into context select 'parcel-6',pg_temp.ship_op(323,'pack',jsonb_build_object('package_type','Box','grams',400,
  'length_mm',200,'width_mm',100,'height_mm',50,'items',jsonb_build_object(pg_temp.v('line-6'),1)))->>'package_id';
\if :local_delivery
select pg_temp.ship_op(324,'assign_delivery_partner',jsonb_build_object('package_id',pg_temp.v('parcel-6'),
  'partner_id',pg_temp.uid(500),'pickup_location','Fixture warehouse'));
\else
select pg_temp.ship_op(324,'create_shipment',jsonb_build_object('package_id',pg_temp.v('parcel-6'),'courier','Fixture Courier',
  'tracking','PHASE3-VERIFIED','pickup_location','Fixture warehouse'));
\endif
select pg_temp.ship_op(325,'shipment_status',jsonb_build_object('package_id',pg_temp.v('parcel-6'),'status','ready_for_handover'));
select pg_temp.ship_op(326,'shipment_status',jsonb_build_object('package_id',pg_temp.v('parcel-6'),'status','handed_over','note','Fixture manifest'));
select pg_temp.ship_op(327,'shipment_status',jsonb_build_object('package_id',pg_temp.v('parcel-6'),'status','delivered','note','Fixture delivery proof'));
select pg_temp.actor(6);
insert into context select 'return-6',(public.core_request_item_return(pg_temp.order_id(6),'Fixture return',null,'{}',
  jsonb_build_object(pg_temp.v('line-6'),1))).id;
select pg_temp.actor(12,'aal2');
select public.review_return(pg_temp.v('return-6')::uuid,'approved','Inspected return approved');
select public.review_return(pg_temp.v('return-6')::uuid,'received','Returned to warehouse');
select public.core_return_disposition(pg_temp.v('return-6')::uuid,pg_temp.v('line-6')::uuid,pg_temp.uid(328),'saleable','Quality check passed');
select public.review_return(pg_temp.v('return-6')::uuid,'completed','Return complete');
select pg_temp.denied($$select public.admin_record_catalog_refund(pg_temp.v('return-6')::uuid,100,'CF-MANUAL')$$,'Cashfree');
reset role;

do $$
declare link text:=format('host=%s port=%s dbname=%s',current_setting('unix_socket_directories'),current_setting('port'),current_database());
  reserve text; competing text; reserved uuid; blocked boolean;
begin
  perform dblink_connect('reserve',link);
  perform dblink_connect('compete',link);
  perform dblink_exec('reserve','set role authenticated');
  perform dblink_exec('compete','set role authenticated');
  perform dblink_exec('reserve',format('set request.jwt.claims=%L',jsonb_build_object('sub',pg_temp.uid(12),'aal','aal2')));
  perform dblink_exec('compete',format('set request.jwt.claims=%L',jsonb_build_object('sub',pg_temp.uid(12),'aal','aal2')));
  reserve:=format('select public.cashfree_reserve_refund(%L,%L,%L,7000)',pg_temp.order_id(6),pg_temp.v('return-6'),pg_temp.uid(329));
  competing:=format('select public.cashfree_reserve_refund(%L,%L,%L,7000)',pg_temp.order_id(6),pg_temp.v('return-6'),pg_temp.uid(330));
  perform dblink_exec('reserve','begin');
  select id into reserved from dblink('reserve',reserve) as response(id uuid);
  perform dblink_send_query('compete',competing);
  for attempt in 1..100 loop
    select exists(select 1 from pg_stat_activity where query=competing and cardinality(pg_blocking_pids(pid))>0) into blocked;
    exit when blocked;
    perform pg_sleep(.02);
    perform pg_stat_clear_snapshot();
  end loop;
  perform pg_temp.ok(blocked,'refunds for the same verified payment serialize');
  perform dblink_exec('reserve','commit');
  perform id from dblink_get_result('compete',false) as response(id uuid);
  perform pg_temp.ok(dblink_error_message('compete') like '%exceeds eligible case%','concurrent refund cannot oversubscribe cap');
  insert into context values('partial-refund',reserved);
  perform dblink_disconnect('reserve');
  perform dblink_disconnect('compete');
end $$;

set role service_role;
select public.cashfree_verify_refund(pg_temp.v('partial-refund')::uuid,pg_temp.refund(pg_temp.v('partial-refund')::uuid,6,'PENDING',7000,'paid-6'));
reset role;
set role authenticated;
select pg_temp.actor(12,'aal2');
select pg_temp.ok((public.admin_dashboard(now()-interval '1 day',now()+interval '1 day')->>'cashfreePendingRefunds')::integer=7000,
  'pending refunds appear separately from completed ledger refunds');
reset role;
set role service_role;
select public.cashfree_verify_refund(pg_temp.v('partial-refund')::uuid,pg_temp.refund(pg_temp.v('partial-refund')::uuid,6,'SUCCESS',7000,'paid-6'));
reset role;
select pg_temp.ok((select payment_status='partially_refunded' from public.orders where id=pg_temp.order_id(6))
  and (select sum(amount_paise)=7000 from public.refunds where order_id=pg_temp.order_id(6)),'partial refund posts on verified completion');
set role authenticated;
select pg_temp.actor(12,'aal2');
with dashboard as (
 select public.admin_dashboard(now()-interval '1 day',now()+interval '1 day') as totals
)
select pg_temp.ok((totals->>'cashfreeCollections')::integer>=20000 and (totals->>'cashfreePaymentExceptions')::integer>=5
  and totals->'cashfreeSettlements'='null'::jsonb and (totals->>'cashfreePendingRefunds')::integer=0,
  'finance reports verified collections, unresolved exceptions and separate settlement evidence') from dashboard;
select pg_temp.actor(6);
select pg_temp.ok(public.my_cashfree_payment(pg_temp.order_id(6))#>>'{refunds,0,state}'='succeeded','refund completion appears only in buyer payment history');
reset role;

set role authenticated;
select pg_temp.actor(12,'aal2');
select pg_temp.denied($$select public.cashfree_record_settlements('[]')$$,'42501');
reset role;
insert into context values('settlement',jsonb_build_object('id','SETTLEMENT-1','status','SUCCESS','utr','FIXTUREUTR',
  'processed_at',now(),'gross_paise',100000,'net_paise',86995,'gateway_fee_paise',2000,'gateway_tax_paise',360,
  'settlement_fee_paise',516,'settlement_tax_paise',129,'adjustment_paise',-10000,
  'split_fee_paise',0,'split_tax_paise',0,'vendor_commission_paise',0)::text);
set role service_role;
select public.cashfree_record_settlements(jsonb_build_array(pg_temp.v('settlement')::jsonb));
select public.cashfree_record_settlements(jsonb_build_array(pg_temp.v('settlement')::jsonb));
select public.cashfree_record_settlements(jsonb_build_array(pg_temp.v('settlement')::jsonb||'{"status":"PENDING_WITH_BANK","processed_at":null}'::jsonb));
reset role;
set role authenticated;
select pg_temp.actor(12,'aal2');
with dashboard as (select public.admin_dashboard(now()-interval '1 day',now()+interval '1 day') as totals)
select pg_temp.ok((totals->>'cashfreeSettlements')::integer=86995 and (totals->>'cashfreeSettlementGatewayFees')::integer=2000
  and (totals->>'cashfreeSettlementAdjustments')::integer=-10000 and (totals->>'cashfreeCollections')::integer<>86995,
  'only completed bank summaries populate settlement totals, separately from payment receipts') from dashboard;
reset role;

select pg_temp.ok(not public.core_order_dispatch_payment(o),'prepaid dispatch predicate rejects an unpaid order')
  from public.orders o where o.id=pg_temp.order_id(8);
select pg_temp.ok(not has_table_privilege('authenticated','public.cashfree_intents','SELECT')
  and not has_table_privilege('authenticated','public.cashfree_refund_requests','INSERT'),
  'customers have no direct private provider table grants');

set role service_role;
select public.cashfree_mark_provider_create(pg_temp.order_id(8));
reset role;
update public.orders set expires_at=now()-interval '1 minute' where id in(pg_temp.order_id(8),pg_temp.order_id(9));
set role service_role;
select pg_temp.ok(public.cashfree_note_missing_provider(pg_temp.merchant(8))='pending',
  'missing provider reply after a create attempt retains the hold');
select pg_temp.ok(public.cashfree_note_missing_provider(pg_temp.merchant(9))='expired',
  'an expired hold without an attempted provider create can release stock');
reset role;
select pg_temp.ok(exists(select 1 from public.cashfree_exceptions where kind='provider_order_unconfirmed' and order_id=pg_temp.order_id(8)),
  'ambiguous create is visible to finance');

select to_regprocedure('public.cashfree_assert_refund_submission(uuid)') is not null as refund_submission_guard \gset
\if :refund_submission_guard
-- A smaller second capture is still ambiguity for the provider's order-level refund.
set role service_role;
select pg_temp.ok(public.cashfree_verify_order(pg_temp.merchant(8),pg_temp.remote(8,'PAID'),
  pg_temp.attempt(8,'refund-guard-accepted','SUCCESS'))='paid','delayed verified payment with a retained reservation confirms the order');
reset role;
set role authenticated;
select pg_temp.actor(12,'aal2');
insert into context values('pending-review-refund',public.cashfree_reserve_refund(pg_temp.order_id(8),null,pg_temp.uid(601),pg_temp.v('total-8')::integer));
reset role;
set role service_role;
select public.cashfree_assert_refund_submission(pg_temp.v('pending-review-refund')::uuid);
select public.cashfree_verify_order(pg_temp.merchant(8),pg_temp.remote(8,'PAID'),pg_temp.attempt(8,'refund-guard-smaller','SUCCESS',125));
select pg_temp.denied($$select public.cashfree_assert_refund_submission(pg_temp.v('pending-review-refund')::uuid)$$,
  'Reconcile Cashfree capture evidence');
-- Another paid order receives an inconsistent captured attempt in another currency.
select public.cashfree_verify_order(pg_temp.merchant(11),pg_temp.remote(11,'PAID'),pg_temp.attempt(11,'refund-guard-original','SUCCESS'));
select public.cashfree_verify_order(pg_temp.merchant(11),pg_temp.remote(11,'PAID'),pg_temp.attempt(11,'refund-guard-foreign','SUCCESS',125,'USD'));
reset role;
select pg_temp.ok(exists(select 1 from public.cashfree_exceptions where reference='refund-guard-smaller' and kind='amount_mismatch')
  and (select count(*)=2 from public.payments where order_id=pg_temp.order_id(8)),
  'a smaller additional capture stays in the financial ledger and exception queue');
set role authenticated;
select pg_temp.actor(12,'aal2');
select pg_temp.denied($$select public.cashfree_reserve_refund(pg_temp.order_id(11),null,pg_temp.uid(602),pg_temp.v('total-11')::integer)$$,
  'Reconcile Cashfree capture evidence');
select pg_temp.denied($$select public.cashfree_assert_refund_submission(pg_temp.v('pending-review-refund')::uuid)$$,'42501');
reset role;
\endif
