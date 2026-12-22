-- Explicit local Unix socket and disposable database named fact18_phase2a_* required.
-- Fixture rows are committed for independent dblink sessions. Use a fresh disposable database.
\if :{?HOST}
\else
  do $$ begin raise exception 'Pass a local Unix socket with psql -h'; end $$;
  \quit
\endif
select inet_server_addr() is null and left(:'HOST',1)='/' and current_database() like 'fact18_phase2a_%' as disposable \gset
\if :disposable
\else
  do $$ begin raise exception 'Disposable local fact18_phase2a_* database required'; end $$;
  \quit
\endif

create extension if not exists dblink with schema extensions;
set search_path=public,extensions;
create function pg_temp.core_id(n integer) returns uuid language sql immutable
as $$ select ('2a000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid $$;
create function pg_temp.check(ok boolean,label text) returns text language plpgsql as $$
begin if ok is distinct from true then raise exception 'Failed: %',label; end if; return 'ok - '||label; end $$;
create function pg_temp.denied(statement text,code text,message text default null)
returns text language plpgsql as $$
begin
  begin execute statement; exception when others then
    if sqlstate=code and (message is null or sqlerrm=message) then return 'ok - '||sqlerrm; end if;
    raise;
  end;
  raise exception 'Expected % for %',code,statement;
end
$$;
create function pg_temp.actor(n integer,aal text default 'aal1') returns text language sql as $$
 select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.core_id(n),'aal',aal)::text,false)
$$;
create function pg_temp.address() returns jsonb language sql immutable as $$
 select '{"recipient_name":"Synthetic Buyer","line1":"1 Fixture lane","city":"Mysuru","state":"Karnataka","postal_code":"570001","country_code":"IN"}'::jsonb
$$;
create temporary table phase2a_context(name text primary key,value jsonb);
grant all on phase2a_context to authenticated;
begin;
insert into auth.users(id,email)
select pg_temp.core_id(n),'phase2a-'||n||'@example.test' from generate_series(1,9) n;
insert into public.user_roles(user_id,role_id)
select pg_temp.core_id(n),r.id from (values (7,'admin'),(8,'warehouse_staff'),(9,'catalogue_staff')) staff(n,code)
join public.roles r on r.code::text=staff.code;
insert into public.categories(id,name,slug) values(pg_temp.core_id(30),'2A category','phase2a-test-category');
insert into public.products(id,category_id,name,slug,status,published_at)
select pg_temp.core_id(n),pg_temp.core_id(30),'2A fixture product '||n,'phase2a-fixture-'||n,'published',now()
from generate_series(41,45) n;
insert into public.product_variants(id,product_id,sku,selling_price_paise)
select pg_temp.core_id(n+10),pg_temp.core_id(n),'PHASE2A-'||n,10000 from generate_series(41,45) n;
insert into public.inventory(variant_id,quantity_on_hand)
select pg_temp.core_id(n),case when n=51 then 1 else 6 end from generate_series(51,55) n;
insert into public.carts(id,user_id)
select pg_temp.core_id(n+60),pg_temp.core_id(n) from generate_series(1,6) n;
insert into public.cart_items(cart_id,variant_id,quantity)
select pg_temp.core_id(n+60),pg_temp.core_id(variant),1
from (values (1,51),(2,51),(3,52),(4,53),(5,54),(5,55),(6,55)) c(n,variant);
insert into public.addresses(id,user_id,recipient_name,line1,city,state,postal_code,country_code)
values(pg_temp.core_id(81),pg_temp.core_id(6),'Other fixture','Other lane','Mysuru','Karnataka','570001','IN');
update public.website_settings set value='true'::jsonb where key='cod_eligible';
insert into public.shipping_methods(code,name,charge_paise,is_active) values('phase2a','2A fixture',199,true);
insert into public.coupons(code,discount_type,discount_value,starts_at,ends_at,total_usage_limit,per_user_limit)
values('PHASE2A','fixed',125,now()-interval '1 day',now()+interval '1 day',1,1);
commit;

select dblink_connect('first',format('host=%L port=%L dbname=%L user=%L',:'HOST',:'PORT',:'DBNAME',:'USER'));
select dblink_connect('second',format('host=%L port=%L dbname=%L user=%L',:'HOST',:'PORT',:'DBNAME',:'USER'));
create function pg_temp.race(first_user integer,second_user integer,coupon text,key_base text,expected_failure text)
returns text language plpgsql as $$
declare first_id uuid; waited_pid integer; holder_pid integer; deadline timestamptz;
  query text:='select public.create_order(%L::jsonb,%L,%L,p_delivery_method=>''phase2a'')';
begin
  perform dblink_exec('first',format('begin; set local role authenticated; set local statement_timeout=''12s''; set local request.jwt.claims=%L',jsonb_build_object('sub',pg_temp.core_id(first_user),'aal','aal1')));
  perform dblink_exec('second',format('begin; set local role authenticated; set local statement_timeout=''12s''; set local request.jwt.claims=%L',jsonb_build_object('sub',pg_temp.core_id(second_user),'aal','aal1')));
  select pid into holder_pid from dblink('first','select pg_backend_pid()') as session_data(pid integer);
  select pid into waited_pid from dblink('second','select pg_backend_pid()') as session_data(pid integer);
  select id into strict first_id from dblink('first',format(query,pg_temp.address(),key_base||'-first',coupon)) as created(id uuid);
  perform dblink_send_query('second',format(query,pg_temp.address(),key_base||'-second',coupon));
  deadline:=clock_timestamp()+interval '5s';
  while not holder_pid=any(pg_blocking_pids(waited_pid)) loop
    if clock_timestamp()>deadline then raise exception 'Second actor did not wait for the concurrent checkout'; end if;
    perform pg_sleep(0.02);
  end loop;
  perform dblink_exec('first','commit');
  perform * from dblink_get_result('second',false) as attempted(id uuid);
  perform pg_temp.check(dblink_error_message('second') like '%'||expected_failure||'%',key_base||' rejected second buyer');
  perform * from dblink_get_result('second',false) as drained(id uuid);
  perform dblink_exec('second','rollback');
  return 'ok - '||key_base;
end
$$;
select pg_temp.race(1,2,null,'phase2a-stock','one_or_more_items_unavailable');
select pg_temp.race(3,4,'PHASE2A','phase2a-coupon','coupon_usage_limit_reached');
select pg_temp.check((select quantity_reserved=1 from inventory where variant_id=pg_temp.core_id(51)),'one last-stock reservation');
select pg_temp.check((select count(*)=1 from coupon_usage cu join coupons c on c.id=cu.coupon_id where c.code='PHASE2A'),'one concurrent coupon redemption');
select dblink_disconnect('first'),dblink_disconnect('second');

-- Keep the global quota open and prove the buyer-specific limit independently.
update public.coupons set total_usage_limit=2 where code='PHASE2A';
insert into public.carts(id,user_id) values(pg_temp.core_id(83),pg_temp.core_id(3));
insert into public.cart_items(cart_id,variant_id,quantity)
values(pg_temp.core_id(83),pg_temp.core_id(52),1);
set role authenticated;
select pg_temp.actor(3);
select pg_temp.denied($q$select create_order(pg_temp.address(),'phase2a-buyer-limit','PHASE2A',p_delivery_method=>'phase2a')$q$,
 'P0001','coupon_user_limit_reached');
reset role;

set role authenticated;
select pg_temp.actor(5);
insert into phase2a_context values('before',public.calculate_cart(null,'phase2a',null)->'checkout_terms');
reset role;
update public.product_variants set selling_price_paise=12500 where id=pg_temp.core_id(54);
insert into public.website_settings(key,value) values('tax_rate_basis_points','500')
  on conflict(key) do update set value=excluded.value;
set role authenticated;
select pg_temp.actor(5);
select pg_temp.denied($q$select create_order(pg_temp.address(),'phase2a-accepted',null,pg_temp.address(),'phase2a','cod',null,
 (select value from phase2a_context where name='before'),null)$q$,'PT409','checkout_quote_changed');
insert into phase2a_context values('terms',public.calculate_cart(null,'phase2a',null)->'checkout_terms');
select pg_temp.denied($q$select create_order(pg_temp.address(),'phase2a-foreign-address',null,pg_temp.address(),'phase2a','cod',null,
 (select value from phase2a_context where name='terms'),pg_temp.core_id(81))$q$,'42501','checkout_address_unavailable');
select pg_temp.denied($q$select create_order(pg_temp.address()||'{"postal_code":"000000"}','phase2a-bad-address',
 null,pg_temp.address(),'phase2a','cod',null,(select value from phase2a_context where name='terms'),null)$q$,'22023','invalid_checkout_address');
insert into phase2a_context
select 'order',to_jsonb(create_order(pg_temp.address(),'phase2a-accepted',null,pg_temp.address(),'phase2a','cod',null,
 (select value from phase2a_context where name='terms'),null));
create function pg_temp.fixture_order() returns uuid language sql stable as $$
 select (value#>>'{}')::uuid from phase2a_context where name='order'
$$;
select pg_temp.check(create_order(pg_temp.address(),'phase2a-accepted',null,pg_temp.address(),'phase2a','cod',null,
 (select value from phase2a_context where name='terms'),null)=pg_temp.fixture_order(),'identical request returns same order');
select pg_temp.denied($q$select create_order(pg_temp.address()||'{"city":"Different city"}','phase2a-accepted',
 null,pg_temp.address(),'phase2a','cod',null,(select value from phase2a_context where name='terms'),null)$q$,'PT409','checkout_intent_conflict');
select pg_temp.denied($q$select create_order(pg_temp.address(),'phase2a-accepted',null,
 pg_temp.address(),'phase2a','cod',null,(select value||'{"total_paise":1}'::jsonb from phase2a_context where name='terms'),null)$q$,'PT409','checkout_intent_conflict');
select pg_temp.check((select sum(line_total_paise)=22500 and sum((product_snapshot->>'tax_paise')::integer)=1125
  from order_items where order_id=pg_temp.fixture_order()),'line prices and tax use accepted validated snapshot');
select pg_temp.denied($q$select update_order_status(pg_temp.fixture_order(),'processing')$q$,'42501');
select pg_temp.denied($q$update orders set status='processing' where id=pg_temp.fixture_order()$q$,'42501');
select pg_temp.denied($q$update carts set status='active' where id=pg_temp.core_id(65)$q$,'42501','cart_lifecycle_is_server_managed');
select pg_temp.actor(6);
select pg_temp.check(not exists(select 1 from orders where id=pg_temp.fixture_order()),'other buyer cannot read order');
select pg_temp.check(not exists(select 1 from order_items where order_id=pg_temp.fixture_order()),'other buyer cannot read lines');
select pg_temp.denied($q$select cancel_my_order(pg_temp.fixture_order())$q$,'P0001','order_not_cancellable');
select pg_temp.actor(1);
select cancel_my_order(id) from orders where idempotency_key='phase2a-stock-first';
select cancel_my_order(id) from orders where idempotency_key='phase2a-stock-first';
reset role;
select pg_temp.check((select quantity_reserved=0 from inventory where variant_id=pg_temp.core_id(51)),'cancellation releases stock');
select pg_temp.check((select count(*)=1 from inventory_transactions where variant_id=pg_temp.core_id(51) and transaction_type='release'),'cancellation replay has one release');
select pg_temp.check(not exists(select 1 from vendor_orders where catalog_order_id=pg_temp.fixture_order()),'platform-only order creates no vendor child');
set role authenticated;
select pg_temp.actor(8,'aal1');
select pg_temp.denied($q$select update_order_status(pg_temp.fixture_order(),'processing')$q$,'42501');
select pg_temp.actor(8,'aal2');
select (update_order_status(pg_temp.fixture_order(),'processing')).status;
select (update_order_status(pg_temp.fixture_order(),'packed')).status;
reset role;
update orders set payment_method='razorpay' where id=pg_temp.fixture_order();
set role authenticated;
select pg_temp.actor(8,'aal2');
select pg_temp.denied($q$select update_order_status(pg_temp.fixture_order(),'shipped')$q$,'P0001','order_payment_or_reservation_not_eligible_for_dispatch');
reset role;
update orders set payment_method='cod' where id=pg_temp.fixture_order();
set role authenticated;
select pg_temp.actor(8,'aal2');
select pg_temp.denied($q$select update_order_status(pg_temp.fixture_order(),'shipped')$q$,'P0001','core_dispatch_evidence_required');
select pg_temp.denied($q$select upsert_shipment(pg_temp.fixture_order(),'Fixture carrier','FIXTURE-01',null,null,'delivered')$q$,'P0001','invalid_shipment_transition_or_details');
select (upsert_shipment(pg_temp.fixture_order(),'Fixture carrier','FIXTURE-01',null,null,'shipped')).status;
select (upsert_shipment(pg_temp.fixture_order(),'Fixture carrier','FIXTURE-01',null,null,'shipped')).status;
select (upsert_shipment(pg_temp.fixture_order(),'Fixture carrier','FIXTURE-01',null,null,'delivered')).status;
select pg_temp.check((select payment_status='pending' and status='delivered' from orders where id=pg_temp.fixture_order()),'delivery leaves COD pending');
select pg_temp.denied($q$select admin_record_catalog_cod_collection(pg_temp.fixture_order(),'FIXTURE-COD')$q$,'42501');
select pg_temp.actor(9,'aal2');
select pg_temp.denied($q$select admin_record_catalog_refund(pg_temp.fixture_order(),100,'fixture-refund')$q$,'42501');
reset role;
select pg_temp.check((select count(*)=2 from inventory_transactions where reference_id=pg_temp.fixture_order() and transaction_type='sale'),'one commitment per active line');
insert into public.invoices(order_id,invoice_number,storage_path) values(
  pg_temp.fixture_order(),'PHASE2A-INVOICE',pg_temp.core_id(5)||'/fixture-invoice.pdf');
insert into storage.objects(bucket_id,name) values('invoices',pg_temp.core_id(5)||'/fixture-invoice.pdf');
select pg_temp.check((select count(*)=2 and bool_and(not public) from storage.buckets where id in ('invoices','return-attachments')),
  'invoice and return attachment buckets remain private');
set role authenticated;
select pg_temp.actor(5);
select pg_temp.check(exists(select 1 from invoices where invoice_number='PHASE2A-INVOICE'),'buyer sees own invoice');
select pg_temp.check(exists(select 1 from storage.objects where bucket_id='invoices' and name like '%/fixture-invoice.pdf'),'buyer sees own private invoice object');
select pg_temp.actor(6);
select pg_temp.check(not exists(select 1 from invoices where invoice_number='PHASE2A-INVOICE'),'foreign invoice hidden');
select pg_temp.actor(8,'aal1');
select pg_temp.check(not exists(select 1 from invoices where invoice_number='PHASE2A-INVOICE'),'staff AAL1 invoice read denied');
select pg_temp.actor(8,'aal2');
select pg_temp.check(exists(select 1 from invoices where invoice_number='PHASE2A-INVOICE'),'orders staff AAL2 invoice read allowed');
reset role;
set role anon;
select set_config('request.jwt.claims','{}',false);
select pg_temp.check(not exists(select 1 from invoices where invoice_number='PHASE2A-INVOICE'),'anonymous invoice read denied');
reset role;
set role authenticated;
select pg_temp.actor(7,'aal2');
select admin_record_catalog_cod_collection(pg_temp.fixture_order(),'FIXTURE-COD');
select admin_record_catalog_cod_collection(pg_temp.fixture_order(),'FIXTURE-COD');
reset role;

-- Synthetic receipts represent external confirmations. No gateway is called.
insert into public.orders(id,user_id,idempotency_key,status,payment_status,payment_method,subtotal_paise,total_paise,shipping_address,billing_address)
select pg_temp.core_id(n),pg_temp.core_id(6),'phase2a-report-'||n,status::public.order_status,payment::public.payment_status,'razorpay',
 1000,1000,pg_temp.address(),pg_temp.address()
from (values (91,'delivered','paid'),(92,'returned','partially_refunded'),(93,'returned','refunded'),(94,'cancelled','pending')) x(n,status,payment);
insert into public.payments(id,order_id,provider,provider_payment_id,idempotency_key,amount_paise,status)
select pg_temp.core_id(n+10),pg_temp.core_id(n),'fixture','fixture-receipt-'||n,'fixture-receipt-'||n,1000,st::public.payment_status
from (values (91,'paid'),(92,'partially_refunded'),(93,'refunded')) x(n,st);
insert into public.refunds(order_id,payment_id,idempotency_key,amount_paise,status)
values(pg_temp.core_id(92),pg_temp.core_id(102),'fixture-refund-92',300,'refunded'),
      (pg_temp.core_id(93),pg_temp.core_id(103),'fixture-refund-93',1000,'refunded');
insert into public.order_items(order_id,product_id,variant_id,sku,product_name,product_snapshot,quantity,unit_price_paise,line_total_paise,cancelled_at)
values(pg_temp.core_id(92),pg_temp.core_id(41),pg_temp.core_id(51),'PHASE2A-41','Cancelled report fixture','{}',1,1000,1000,now());
set role authenticated;
select pg_temp.actor(7,'aal2');
select pg_temp.denied($q$select update_order_status(pg_temp.core_id(92),'refunded')$q$,'42501','completed_refund_required');
select (update_order_status(pg_temp.core_id(93),'refunded')).status;
select pg_temp.check(
 (select (report->>'revenue')::integer=26824 and (report->>'refunds')::integer=1300 and (report->>'netSales')::integer=25524
   and (report->>'codCollections')::integer=23824 and (report->>'cancelledOrderValue')::integer=11199
   and (report->>'pendingPaymentValue')::integer=10074 and not (report->'bestsellers' @> '[{"name":"Cancelled report fixture"}]')
  from (select admin_dashboard(now()-interval '1 hour',now()+interval '1 hour') report) data),
 'gross, COD, pending, refunds, net, cancellations and active lines reconcile');
reset role;
