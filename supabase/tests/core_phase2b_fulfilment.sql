-- Requires a fresh disposable PostgreSQL database explicitly named fact18_phase2b_*.
\if :{?HOST}
\else
  do $$ begin raise exception 'Pass a local Unix socket with psql -h'; end $$;
  \quit
\endif
select inet_server_addr() is null and left(:'HOST',1)='/' and current_database() like 'fact18_phase2b_%' as disposable \gset
\if :disposable
\else
  do $$ begin raise exception 'Disposable local fact18_phase2b_* database required'; end $$;
  \quit
\endif

create extension if not exists dblink with schema extensions;
set search_path=public,extensions;
create function pg_temp.fid(n integer) returns uuid language sql immutable as $$
  select ('2b000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid
$$;
create function pg_temp.check(ok boolean,label text) returns text language plpgsql as $$
begin if ok is distinct from true then raise exception 'Failed: %',label; end if; return 'ok - '||label; end $$;
create function pg_temp.denied(statement text,expected text) returns text language plpgsql as $$
begin
  begin execute statement; exception when others then
    if position(expected in sqlerrm)>0 or expected=sqlstate then return 'ok - '||sqlerrm; end if;
    raise;
  end;
  raise exception 'Expected % for %',expected,statement;
end
$$;
create function pg_temp.actor(n integer,aal text default 'aal1') returns text language sql as $$
  select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.fid(n),'aal',aal)::text,false)
$$;
create function pg_temp.address(pin text default '570001') returns jsonb language sql immutable as $$
  select jsonb_build_object('recipient_name','Fixture Customer','line1','1 Fixture lane','city','Mysuru',
    'state','Karnataka','postal_code',pin,'country_code','IN')
$$;
create temporary table context(k text primary key,v text);
grant all on context to authenticated,service_role;
create function pg_temp.value(key text) returns text language sql as $$select v from pg_temp.context where k=key$$;
create function pg_temp.order_id() returns uuid language sql as $$select pg_temp.value('order')::uuid$$;
create function pg_temp.line() returns uuid language sql as $$select pg_temp.value('line')::uuid$$;
create function pg_temp.op(n integer,action text,payload jsonb default '{}') returns jsonb language sql as $$
  select public.core_fulfilment_operation(pg_temp.order_id(),pg_temp.fid(n),action,payload)
$$;
create function pg_temp.qc(passed boolean) returns jsonb language sql as $$
  select jsonb_build_object('item_id',pg_temp.line(),'status',case when passed then 'passed' else 'failed' end,
    'note',case when passed then 'Rechecked after cleaning' else 'Visible mark on fold' end,
    'checks',jsonb_build_object('product',true,'variant',true,'quantity',true,'colour',true,
      'condition',passed,'damage',passed,'packaging',passed,'size','not_applicable'))
$$;
create function pg_temp.pack(units integer) returns jsonb language sql as $$
  select jsonb_build_object('package_type','Box','grams',540,'length_mm',240,'width_mm',200,'height_mm',50,
    'items',jsonb_build_object(pg_temp.line()::text,units),'note','Packed in fixture warehouse')
$$;
create function pg_temp.ship(package text,tracking text) returns jsonb language sql as $$
  select jsonb_build_object('package_id',pg_temp.value(package),'courier','Fixture Courier','tracking',tracking,
    'url','https://courier.example.test/track/'||tracking,'pickup_location','Test warehouse')
$$;
create function pg_temp.status(package text,state text,note text default null) returns jsonb language sql as $$
  select jsonb_build_object('package_id',pg_temp.value(package),'status',state,'note',note)
$$;

begin;
insert into auth.users(id,email)
  select pg_temp.fid(n),'phase2b-'||n||'@example.test' from generate_series(1,9) n;
insert into public.user_roles(user_id,role_id)
  select pg_temp.fid(n),r.id from (values (5,'admin'),(6,'warehouse_staff'),(7,'support_staff'),
    (8,'catalogue_staff'),(9,'reporting_staff')) staff(n,code) join public.roles r on r.code::text=staff.code;
insert into public.categories(id,name,slug) values(pg_temp.fid(30),'2B category','phase2b-category');
insert into public.products(id,category_id,name,slug,status,published_at)
  select pg_temp.fid(n),pg_temp.fid(30),'2B product '||n,'phase2b-product-'||n,'published',now() from generate_series(41,43) n;
insert into public.product_variants(id,product_id,sku,selling_price_paise)
  select pg_temp.fid(n+10),pg_temp.fid(n),'PHASE2B-'||n,10000 from generate_series(41,43) n;
insert into public.inventory(variant_id,quantity_on_hand)
  select pg_temp.fid(n),20 from generate_series(51,53) n;
insert into public.carts(id,user_id) select pg_temp.fid(n+60),pg_temp.fid(n) from generate_series(1,4) n;
insert into public.cart_items(cart_id,variant_id,quantity)
  select pg_temp.fid(n+60),pg_temp.fid(variant),units
  from (values (1,51,3),(2,52,2),(3,51,1),(3,53,1),(4,52,1)) cart(n,variant,units);
insert into public.coupons(code,discount_type,discount_value,starts_at,ends_at,total_usage_limit,per_user_limit)
  values('PHASE2B','fixed',100,now()-interval '1 day',now()+interval '1 day',2,1);
update public.website_settings set value='275'::jsonb where key='tax_rate_basis_points';
commit;

select to_regclass('public.delivery_partners') is not null as local_delivery \gset
\if :local_delivery
select pg_temp.check(not public.core_storefront_cod_enabled(),'new COD starts disabled on the final schema');
insert into public.delivery_partners(name,contact_person,phone,office_address,city,state,pins,delivery_type,charge_paise,days_min,days_max)
values('Historical COD fixture','Synthetic contact','9876543210','Fixture warehouse','Mysuru','Karnataka',array['570001'],'local_courier',0,1,3);
\endif

set role authenticated;
select pg_temp.actor(5);
select pg_temp.denied($$select public.core_shipping_settings(null)$$,'42501');
select pg_temp.actor(5,'aal2');
with attempted as (update public.website_settings set value='true'::jsonb where key='cod_eligible' returning 1)
select pg_temp.check((select count(*)=0 from attempted),'direct browser COD mutation is filtered');
select public.core_shipping_settings('{"kind":"method","code":"standard","charge_paise":275,"free_threshold_paise":35000,"is_active":true,"pins":[{"pin":"570001","cod_enabled":true},{"pin":"570002","cod_enabled":false}]}'::jsonb);
select public.core_shipping_settings(jsonb_build_object('kind','pilot','enabled',true,'cod_enabled',true,
  'products',jsonb_build_array(pg_temp.fid(41),pg_temp.fid(42))));
select pg_temp.actor(1);
select pg_temp.check((public.calculate_cart('PHASE2B')->>'shipping_paise')::integer=275,'C08 quote reads the rate saved by Admin');
select pg_temp.denied($$select public.create_order(pg_temp.address('570003'),'pilot-pin-unknown','PHASE2B')$$,'Delivery is unavailable');
select pg_temp.denied($$select public.create_order(pg_temp.address('570002'),'pilot-pin-no-cod','PHASE2B')$$,'Delivery is unavailable');
insert into context values('order',public.create_order(pg_temp.address(),'pilot-checkout-one','PHASE2B'));
insert into context select 'line',id from public.order_items where order_id=pg_temp.order_id();
insert into context select 'number',order_number from public.orders where id=pg_temp.order_id();
select pg_temp.check(public.create_order(pg_temp.address(),'pilot-checkout-one','PHASE2B')=pg_temp.order_id(),'checkout replay preserves order');
select pg_temp.denied($$select pg_temp.op(91,'start')$$,'42501');
select pg_temp.actor(3);
select pg_temp.denied($$select public.create_order(pg_temp.address(),'pilot-cart-outside-allowlist')$$,'outside the platform delivery pilot');
select pg_temp.actor(2);
insert into context values('cancel_order',public.create_order(pg_temp.address(),'pilot-cancel-order','PHASE2B'));
select pg_temp.actor(4);
insert into context values('full_return_order',public.create_order(pg_temp.address(),'pilot-full-return-order'));
reset role;
\if :local_delivery
-- The fixtures above exercise authorized booking on this disposable database only.
-- Model imported pre-093 orders for the rest of the original legacy lifecycle.
update public.orders set local_delivery_required=false where id in (
  pg_temp.order_id(),pg_temp.value('cancel_order')::uuid,pg_temp.value('full_return_order')::uuid
);
set role authenticated;
select pg_temp.actor(5,'aal2');
select public.core_shipping_settings(jsonb_build_object('kind','pilot','enabled',true,'cod_enabled',false,
  'products',jsonb_build_array(pg_temp.fid(41),pg_temp.fid(42))));
select pg_temp.actor(3);
select pg_temp.check(not public.core_storefront_cod_enabled(),'new COD stays disabled during historical fulfilment');
select pg_temp.denied($$select public.create_order(pg_temp.address(),'launch-new-cod-denied')$$,'cod_not_enabled');
reset role;
\endif
select pg_temp.check((select count(*)=0 from public.vendor_orders where catalog_order_id=pg_temp.order_id()),'platform order creates no vendor child');
select pg_temp.check((select shipping_paise=275 and subtotal_paise=30000 from public.orders where id=pg_temp.order_id()),'exact quote stored on order');

set role authenticated;
select pg_temp.actor(6);
select pg_temp.denied($$select pg_temp.op(91,'start')$$,'42501');
select pg_temp.actor(8,'aal2');
select pg_temp.denied($$select pg_temp.op(91,'start')$$,'42501');
select pg_temp.actor(9,'aal2');
select pg_temp.denied($$select pg_temp.op(91,'start')$$,'42501');
select pg_temp.actor(6,'aal2');
select pg_temp.check(public.core_fulfilment_state(pg_temp.order_id())->>'stage'='confirmed','warehouse sees confirmed order');
select pg_temp.denied($$select public.update_order_status(pg_temp.order_id(),'shipped')$$,'invalid_order_transition');
select pg_temp.op(101,'start');
select pg_temp.op(102,'cancel_line',jsonb_build_object('item_id',pg_temp.line(),'quantity',1,'note','Fixture partial cancellation'));
select pg_temp.op(102,'cancel_line',jsonb_build_object('item_id',pg_temp.line(),'quantity',1,'note','Fixture partial cancellation'));
select pg_temp.check((public.core_fulfilment_state(pg_temp.order_id())#>>'{lines,0,active}')::integer=2,'one unit removed, two active');
reset role;
select pg_temp.check((select subtotal_paise=20000 and discount_paise=67 and shipping_paise=275 and tax_paise=548
  from public.orders where id=pg_temp.order_id()),'partial cancellation reconciles stored allocated discount, tax and shipping');
select pg_temp.check((select quantity=3 and cancelled_at is null from public.order_items where id=pg_temp.line()),'original line quantity remains immutable');
select pg_temp.check((select discount_paise=67 from public.coupon_usage where order_id=pg_temp.order_id()),'coupon amount reconciled');

set role authenticated;
select pg_temp.actor(6,'aal2');
select pg_temp.denied($$select pg_temp.op(103,'pick',jsonb_build_object('item_id',pg_temp.line(),'quantity',3,'sku','PHASE2B-41'))$$,'picked quantity');
select pg_temp.denied($$select pg_temp.op(103,'pick',jsonb_build_object('item_id',pg_temp.line(),'quantity',2,'sku','WRONG'))$$,'SKU');
select pg_temp.op(104,'pick',jsonb_build_object('item_id',pg_temp.line(),'quantity',1,'sku','PHASE2B-41','note','One unit initially missing'));
select pg_temp.op(105,'pick',jsonb_build_object('item_id',pg_temp.line(),'quantity',2,'sku','PHASE2B-41'));
select pg_temp.check(public.core_fulfilment_state(pg_temp.order_id())->>'stage'='awaiting_inspection','picking complete');
select pg_temp.op(106,'inspect',pg_temp.qc(false));
select pg_temp.denied($$select pg_temp.op(107,'pack',pg_temp.pack(1))$$,'pass inspection');
select pg_temp.denied($$select pg_temp.op(107,'shipment_status',pg_temp.status('a','handed_over','Fixture evidence'))$$,'Active package required');
select pg_temp.op(108,'inspect',pg_temp.qc(true));
select pg_temp.check(public.core_fulfilment_state(pg_temp.order_id())->>'stage'='ready_to_pack','reinspection passed');
insert into context values('voided',pg_temp.op(160,'pack',pg_temp.pack(1))->>'package_id');
select pg_temp.op(161,'create_shipment',pg_temp.ship('voided','TRACK-2B-REPACK'));
select pg_temp.op(162,'amend_shipment',pg_temp.ship('voided','TRACK-2B-REPACK')||'{"note":"Corrected pickup details"}'::jsonb);
select pg_temp.op(163,'void_package',jsonb_build_object('package_id',pg_temp.value('voided'),'note','Box damaged before handover'));
select pg_temp.check((select count(*)=1 from jsonb_array_elements(public.core_fulfilment_state(pg_temp.order_id())->'packages')
  p where p->>'voided_at' is not null),'void records original parcel and releases package allocation');
insert into context values('a',pg_temp.op(109,'pack',pg_temp.pack(1))->>'package_id');
select pg_temp.denied($$select pg_temp.op(110,'pack',pg_temp.pack(2))$$,'remaining active quantity');
insert into context values('b',pg_temp.op(111,'pack',pg_temp.pack(1))->>'package_id');
select pg_temp.check((select count(*)=2 from jsonb_array_elements(public.core_fulfilment_state(pg_temp.order_id())->'packages')
  p where p->>'voided_at' is null),'two separate packages packed');
select pg_temp.denied($$select public.upsert_shipment(pg_temp.order_id(),'Legacy','TRACK-LEGACY',null,null,'shipped')$$,'platform fulfilment workspace');
select pg_temp.op(112,'create_shipment',pg_temp.ship('a','TRACK-2B-A'));
select pg_temp.op(113,'create_shipment',pg_temp.ship('b','TRACK-2B-B'));
select pg_temp.denied($$select pg_temp.op(114,'shipment_status',pg_temp.status('a','handed_over','No ready status'))$$,'Invalid manual shipment transition');
select pg_temp.op(115,'shipment_status',pg_temp.status('a','ready_for_handover'));
select pg_temp.op(116,'shipment_status',pg_temp.status('b','ready_for_handover'));
select pg_temp.denied($$select pg_temp.op(117,'shipment_status',pg_temp.status('a','handed_over'))$$,'handover evidence');
reset role;

-- Two separate AAL2 warehouse sessions submit the exact same handover while one holds the order lock.
select dblink_connect('first',format('host=%L port=%L dbname=%L user=%L',:'HOST',:'PORT',:'DBNAME',:'USER'));
select dblink_connect('second',format('host=%L port=%L dbname=%L user=%L',:'HOST',:'PORT',:'DBNAME',:'USER'));
do $$
declare
  session_setup text:=format('begin; set local role authenticated; set local statement_timeout=''12s''; set local request.jwt.claims=%L',
    jsonb_build_object('sub',pg_temp.fid(6),'aal','aal2'));
  cmd text:=format('select public.core_fulfilment_operation(%L,%L,%L,%L)',pg_temp.order_id(),pg_temp.fid(118),
    'shipment_status',pg_temp.status('a','handed_over','Signed test manifest A'));
  one jsonb;
  two jsonb;
  holding integer;
  waiting integer;
  until timestamptz:=clock_timestamp()+interval '5 seconds';
begin
  perform dblink_exec('first',session_setup);
  perform dblink_exec('second',session_setup);
  select pid into holding from dblink('first','select pg_backend_pid()') x(pid integer);
  select pid into waiting from dblink('second','select pg_backend_pid()') x(pid integer);
  select result into one from dblink('first',cmd) x(result jsonb);
  perform dblink_send_query('second',cmd);
  while not holding=any(pg_blocking_pids(waiting)) loop
    if clock_timestamp()>until then raise exception 'Second dispatch did not wait on the order'; end if;
    perform pg_sleep(.02);
  end loop;
  perform dblink_exec('first','commit');
  select result into two from dblink_get_result('second') x(result jsonb);
  perform pg_temp.check(one=two,'concurrent handover replay returns identical response');
  perform * from dblink_get_result('second') x(result jsonb);
  perform dblink_exec('second','commit');
end
$$;
select dblink_disconnect('first'),dblink_disconnect('second');
select pg_temp.check((select quantity_on_hand=19 and quantity_reserved=1 from public.inventory where variant_id=pg_temp.fid(51)),
 'partial handover commits one unit and preserves one held unit');
select pg_temp.check((select count(*)=1 from public.inventory_transactions where reference_id=pg_temp.value('a')::uuid and transaction_type='sale'),
  'concurrent physical handover records a single inventory movement');
select pg_temp.check((select status='packed' and inventory_committed_at is null from public.orders where id=pg_temp.order_id()),
 'parent remains packed until the other parcel is handed over');

set role authenticated;
select pg_temp.actor(1);
select pg_temp.check(public.track_my_order(pg_temp.value('number'))#>>'{platform_packages,0,status}'='handed_over',
 'customer sees the dispatched parcel');
select pg_temp.check(jsonb_array_length(public.track_my_order(pg_temp.value('number'))->'platform_packages')=2,
 'customer sees two distinct parcels');
select pg_temp.check(not (public.track_my_order(pg_temp.value('number'))::text like '%Signed test manifest%'),'handover evidence remains private');
select pg_temp.check((select count(*)=0 from public.order_status_history where order_id=pg_temp.order_id()),'customer uses redacted history projection');
select pg_temp.denied($$select public.cancel_my_order(pg_temp.order_id())$$,'order_not_cancellable');
select pg_temp.actor(2);
select pg_temp.denied($$select public.track_my_order(pg_temp.value('number'))$$,'order_not_found');
select pg_temp.check((select count(*)=0 from public.shipments where order_id=pg_temp.order_id()),'other customer cannot read shipment rows');
select pg_temp.actor(6,'aal2');
select pg_temp.denied($$select pg_temp.op(119,'cancel','{"note":"Attempt after handover"}')$$,'order_not_cancellable');
select pg_temp.op(120,'shipment_status',pg_temp.status('a','delivered'));
select pg_temp.op(121,'shipment_status',pg_temp.status('b','handed_over','Signed test manifest B'));
select pg_temp.op(122,'shipment_status',pg_temp.status('b','in_transit'));
select pg_temp.op(123,'shipment_status',pg_temp.status('b','delivery_exception','Fixture missed delivery'));
select pg_temp.op(124,'shipment_status',pg_temp.status('b','out_for_delivery'));
select pg_temp.op(125,'shipment_status',pg_temp.status('b','delivered'));
select pg_temp.check((select status='delivered' and payment_status='pending' from public.orders where id=pg_temp.order_id()),'delivery does not collect COD');
select pg_temp.denied($$select pg_temp.op(126,'cod')$$,'42501');
select pg_temp.actor(5,'aal2');
select pg_temp.denied($$select public.admin_record_catalog_cod_collection(pg_temp.order_id(),'BYPASS-OLD-COD')$$,'fulfilment workspace');
select pg_temp.op(127,'cod',jsonb_build_object('collection','short','amount_paise',10000,
  'collected_on',timezone('Asia/Kolkata',now())::date,'note','Verified short remittance'));
select pg_temp.check((select payment_status='pending' from public.orders where id=pg_temp.order_id()),'short COD stays pending');
insert into context select 'cod_value',total_paise::text from public.orders where id=pg_temp.order_id();
insert into context values('cod_payload',jsonb_build_object('collection','confirmed','amount_paise',pg_temp.value('cod_value')::integer,
  'collected_on',timezone('Asia/Kolkata',now())::date,'reference','BANK-2B-RECEIPT','note','Fixture bank statement matched')::text);
select pg_temp.op(128,'cod',pg_temp.value('cod_payload')::jsonb);
select pg_temp.op(128,'cod',pg_temp.value('cod_payload')::jsonb);
select pg_temp.check((select count(*)=1 from public.payments where order_id=pg_temp.order_id() and status='paid'),'verified COD posts one payment');
select pg_temp.actor(6,'aal2');
select pg_temp.check((select count(*)=0 from jsonb_array_elements(public.core_fulfilment_state(pg_temp.order_id())->'events') e
  where e->>'action'='cod' and e->'details'<>'{}'::jsonb),'warehouse does not see collection evidence');
select pg_temp.actor(2);
select public.cancel_my_order(pg_temp.value('cancel_order')::uuid);
select public.cancel_my_order(pg_temp.value('cancel_order')::uuid);
reset role;
select pg_temp.check((select count(*)=1 from public.inventory_transactions
  where reference_id=pg_temp.value('cancel_order')::uuid and transaction_type='release'),'customer pre-dispatch cancellation releases once');
select pg_temp.check((select count(*)=0 from public.coupon_usage where order_id=pg_temp.value('cancel_order')::uuid),'full cancellation releases coupon use');

set role authenticated;
select pg_temp.actor(1);
select pg_temp.check((public.core_return_options(pg_temp.order_id())#>>'{0,available}')::integer=2,'two delivered units eligible for return');
select pg_temp.denied($$select public.request_return(pg_temp.order_id(),'exchange','Replacement requested')$$,'Select return items');
select pg_temp.denied($$select public.core_request_item_return(pg_temp.order_id(),'Fixture excessive request',null,'{}',
  jsonb_build_object(pg_temp.line()::text,3))$$,'exceeds eligible');
reset role;
insert into storage.objects(bucket_id,name,metadata) values('return-attachments',
  pg_temp.fid(1)::text||'/private-fixture.jpg','{"mimetype":"image/jpeg"}');
set role authenticated;
insert into context select 'return_a',(public.core_request_item_return(pg_temp.order_id(),'Fixture damage',null,array[pg_temp.fid(1)::text||'/private-fixture.jpg'],jsonb_build_object(pg_temp.line()::text,1))).id;
with deleted as (delete from storage.objects where bucket_id='return-attachments'
  and name=pg_temp.fid(1)::text||'/private-fixture.jpg' returning 1)
select pg_temp.check((select count(*)=0 from deleted),'submitted evidence stays immutable');
select pg_temp.actor(7);
select pg_temp.check((select count(*)=0 from storage.objects where bucket_id='return-attachments' and name like '%private-fixture.jpg'),
  'AAL1 support cannot read pilot evidence');
select pg_temp.actor(7,'aal2');
select pg_temp.check((select count(*)=1 from storage.objects where bucket_id='return-attachments' and name like '%private-fixture.jpg'),
  'AAL2 support can review attached evidence');
select public.review_return(pg_temp.value('return_a')::uuid,'approved','Support approved case');
select pg_temp.denied($$select public.review_return(pg_temp.value('return_a')::uuid,'received','Support cannot receive')$$,'authorized return transition');
select pg_temp.denied($$select public.admin_record_catalog_refund(pg_temp.value('return_a')::uuid,100,'FIN-BYPASS')$$,'42501');
select pg_temp.actor(6,'aal2');
select public.review_return(pg_temp.value('return_a')::uuid,'received','Received one damaged unit');
select pg_temp.denied($$select public.review_return(pg_temp.value('return_a')::uuid,'completed','No disposition entered')$$,'record disposition');
select public.core_return_disposition(pg_temp.value('return_a')::uuid,pg_temp.line(),pg_temp.fid(131),'quarantine','Damaged item isolated');
select public.review_return(pg_temp.value('return_a')::uuid,'completed','Quarantine decision complete');
select pg_temp.check((select status='delivered' from public.orders where id=pg_temp.order_id()),'partial return keeps order delivered');
reset role;
select pg_temp.check((select quantity_on_hand=18 and quantity_reserved=0 from public.inventory where variant_id=pg_temp.fid(51)),
 'quarantine does not restock');

set role authenticated;
select pg_temp.actor(5,'aal2');
select pg_temp.denied($$select public.admin_record_catalog_refund(pg_temp.value('return_a')::uuid,100000,'2B-EXCESS')$$,'exceeds inspected');
select public.admin_record_catalog_refund(pg_temp.value('return_a')::uuid,5000,'2B-REFUND-A');
select public.admin_record_catalog_refund(pg_temp.value('return_a')::uuid,5000,'2B-REFUND-A');
select pg_temp.check((select payment_status='partially_refunded' from public.orders where id=pg_temp.order_id()),'partial refund updates ledger status');
select pg_temp.actor(1);
select pg_temp.check((public.core_return_options(pg_temp.order_id())#>>'{0,available}')::integer=1,'completed return reduces eligible quantity');
insert into context select 'return_b',(public.core_request_item_return(pg_temp.order_id(),'Fixture return second unit',null,'{}',
  jsonb_build_object(pg_temp.line()::text,1))).id;
select pg_temp.actor(5,'aal2');
select public.review_return(pg_temp.value('return_b')::uuid,'approved','Fixture approval');
select public.admin_catalog_return_pickup(pg_temp.value('return_b')::uuid,'schedule','Fixture Courier','REV-2B',now()+interval '1 day');
select public.admin_catalog_return_pickup(pg_temp.value('return_b')::uuid,'picked_up');
select pg_temp.actor(6,'aal2');
select public.review_return(pg_temp.value('return_b')::uuid,'received','One saleable unit arrived');
select public.core_return_disposition(pg_temp.value('return_b')::uuid,pg_temp.line(),pg_temp.fid(132),'saleable','All checks passed');
select public.core_return_disposition(pg_temp.value('return_b')::uuid,pg_temp.line(),pg_temp.fid(132),'saleable','All checks passed');
select public.review_return(pg_temp.value('return_b')::uuid,'completed','Completed inspection');
select pg_temp.check((select status='returned' from public.orders where id=pg_temp.order_id()),'all delivered units returned cumulatively');
select pg_temp.actor(5,'aal2');
select public.admin_record_catalog_refund(pg_temp.value('return_b')::uuid,4000,'2B-REFUND-B');
select pg_temp.check((select sum(amount_paise)=9000 from public.refunds where order_id=pg_temp.order_id()),'two confirmed partial refunds persist exact amounts');
reset role;
select pg_temp.check((select quantity_on_hand=19 from public.inventory where variant_id=pg_temp.fid(51)),
 'saleable disposition restocks at most once');
update public.website_settings set value=value||'{"legal_name":"Fixture Business","registered_office":"1 Fixture Lane","gstin":"Fixture Tax ID"}'::jsonb
  where key='business_identity';
set role service_role;
select pg_temp.check((public.reserve_storefront_invoice(pg_temp.order_id())#>>'{fulfilment_invoice,items,0,quantity}')::integer=2,
  'invoice snapshot uses only the two active shipped units');
select pg_temp.check((public.reserve_storefront_invoice(pg_temp.order_id())#>>'{fulfilment_invoice,order,total_paise}')::integer=
  pg_temp.value('cod_value')::integer,'invoice totals match the verified adjusted payment');
reset role;

select pg_temp.check((select count(*)=1 from public.inventory_transactions
  where reference_id=pg_temp.value('return_b')::uuid and transaction_type='return'),'single return movement recorded');

set role authenticated;
select pg_temp.actor(9,'aal2');
select pg_temp.check((public.admin_dashboard(now()-interval '1 day',now()+interval '1 day')->>'refunds')::integer=9000,
  'report sums confirmed refunds only');
select pg_temp.check((public.admin_dashboard(now()-interval '1 day',now()+interval '1 day')->>'codCollections')::integer=pg_temp.value('cod_value')::integer,
  'report collects verified COD only');
select pg_temp.check((public.admin_dashboard(now()-interval '1 day',now()+interval '1 day')->>'netSales')::integer=pg_temp.value('cod_value')::integer-9000,
  'net reporting subtracts exact refunds');
select pg_temp.check((public.admin_dashboard(now()-interval '1 day',now()+interval '1 day')->>'partiallyCancelledOrderValue')::integer>0,
  'partially cancelled order value is reported');
select pg_temp.check((select (row->>'quantity')::integer=2
  from jsonb_array_elements(public.admin_dashboard(now()-interval '1 day',now()+interval '1 day')->'bestsellers') row
  where row->>'name'='2B product 41'),'merchandise reporting excludes the cancelled unit');

update context set v=pg_temp.value('full_return_order') where k='order';
select pg_temp.actor(4);
update context set v=(select id from public.order_items where order_id=pg_temp.order_id()) where k='line';
reset role;
select pg_temp.denied($$select public.reserve_storefront_invoice(pg_temp.order_id())$$,'after all active units ship');

set role authenticated;
select pg_temp.actor(6,'aal2');
select pg_temp.op(140,'start');
select pg_temp.op(141,'pick',jsonb_build_object('item_id',pg_temp.line(),'quantity',1,'sku','PHASE2B-42'));
select pg_temp.op(142,'inspect',pg_temp.qc(true));
update context set v=pg_temp.op(143,'pack',pg_temp.pack(1))->>'package_id' where k='a';
select pg_temp.op(144,'create_shipment',pg_temp.ship('a','TRACK-2B-FULL'));
select pg_temp.op(145,'shipment_status',pg_temp.status('a','ready_for_handover'));
select pg_temp.op(146,'shipment_status',pg_temp.status('a','handed_over','Fixture full return manifest'));
select pg_temp.op(147,'shipment_status',pg_temp.status('a','delivered'));
select pg_temp.actor(5,'aal2');
select pg_temp.denied($$select pg_temp.op(148,'cod',pg_temp.value('cod_payload')::jsonb||
  jsonb_build_object('amount_paise',(select total_paise from public.orders where id=pg_temp.order_id())))$$,'23505');
select pg_temp.op(149,'cod',pg_temp.value('cod_payload')::jsonb||jsonb_build_object('reference','BANK-2B-FULL',
  'amount_paise',(select total_paise from public.orders where id=pg_temp.order_id())));
select pg_temp.actor(4);
insert into context select 'return_full',(public.core_request_item_return(pg_temp.order_id(),'Full order return',null,'{}',
  jsonb_build_object(pg_temp.line()::text,1))).id;
select pg_temp.actor(5,'aal2');
select public.review_return(pg_temp.value('return_full')::uuid,'approved','Approved full return');
select public.review_return(pg_temp.value('return_full')::uuid,'received','Full return received');
select public.core_return_disposition(pg_temp.value('return_full')::uuid,pg_temp.line(),pg_temp.fid(150),'saleable','Approved saleable condition');
select public.review_return(pg_temp.value('return_full')::uuid,'completed','Full return completed');
select public.admin_record_catalog_refund(pg_temp.value('return_full')::uuid,
  (select total_paise from public.orders where id=pg_temp.order_id()),'BANK-2B-FULL-REFUND');
select pg_temp.check((select status='returned' and payment_status='refunded' from public.orders where id=pg_temp.order_id()),
  'full return can refund the entire verified charge including shipping');
reset role;
