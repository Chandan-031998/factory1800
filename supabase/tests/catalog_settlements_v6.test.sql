-- Disposable PostgreSQL only. The default fixture rolls back.
\if :{?settlement_race}
select inet_server_addr() is null and left(:'HOST',1)='/' as local_socket \gset
\if :local_socket
\else
do $$ begin raise exception 'The race requires a dedicated disposable Unix-socket database'; end $$;
\quit
\endif
\endif
begin;
create function pg_temp.id(n int) returns uuid language sql immutable
as $$ select ('a5400000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid $$;
create function pg_temp.check_result(pass boolean,label text) returns text language plpgsql as $$
begin if pass is distinct from true then raise exception '%',label; end if; return 'ok - '||label; end $$;
create function pg_temp.deny(command text,expected text) returns void language plpgsql as $$
begin
  begin execute command;
  exception when others then if sqlstate=expected then return; end if; raise;
  end;
  raise exception 'Expected SQLSTATE %',expected;
end $$;
create temporary table fixture(key text primary key,data jsonb);
grant all on fixture to authenticated;
create function pg_temp.get(key text) returns jsonb language sql
as $$ select data from fixture where fixture.key=get.key $$;
create function pg_temp.settlement() returns uuid language sql as $$ select (pg_temp.get('batch')->>'id')::uuid $$;
create function pg_temp.day() returns date language sql as $$ select timezone('Asia/Kolkata',now())::date $$;
create function pg_temp.command(operation text,rev int,token int,body jsonb default '{}',side text default 'admin')
returns jsonb language sql as $$
  select public.catalog_settlement_command(pg_temp.settlement(),pg_temp.id(10),side,operation,rev,pg_temp.id(token),body)
$$;

insert into auth.users(id,email) select pg_temp.id(n),'test-054-'||n||'@example.test' from generate_series(1,4) n;
insert into public.roles(code,name) values('admin','Administrator') on conflict(code) do nothing;
insert into public.user_roles(user_id,role_id) select pg_temp.id(1),id from public.roles where code='admin';
insert into public.vendors(id,created_by_user_id,store_name,business_name,status,onboarding_completed)
values(pg_temp.id(10),pg_temp.id(2),'Settlement A','Settlement A','approved',true),
      (pg_temp.id(11),pg_temp.id(3),'Settlement B','Settlement B','approved',true);
insert into public.vendor_users(vendor_id,user_id,role)
values(pg_temp.id(10),pg_temp.id(2),'owner'),(pg_temp.id(11),pg_temp.id(3),'owner');
insert into public.website_settings(key,value) values('return_window_days','0'),('vendor_settlement_cycle_days','7')
on conflict(key) do update set value=excluded.value;
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.id(4),'role','authenticated','aal','aal1')::text,true);
insert into public.orders(id,user_id,order_number,idempotency_key,subtotal_paise,total_paise,shipping_address,payment_status,status)
select pg_temp.id(20+n),pg_temp.id(4),'054-P-'||n,'054-ORDER-'||n,50000,50000,'{}',
  (case when n=4 then 'pending' else 'paid' end)::public.payment_status,'delivered' from generate_series(1,4) n;
insert into public.order_items(id,order_id,sku,product_name,product_snapshot,quantity,unit_price_paise,line_total_paise)
select pg_temp.id(30+n),pg_temp.id(20+n),'054-'||n,'Product '||n,'{}',2,10000,20000 from generate_series(1,4) n;
insert into public.vendor_orders(id,vendor_id,catalog_order_id,source_order_reference,order_number,status,currency,delivered_at,vendor_earnings)
select pg_temp.id(40+n),pg_temp.id(case when n=3 then 11 else 10 end),pg_temp.id(20+n),'054-P-'||n,'054-W-'||n,
  'delivered','INR',now()-interval '4 days',200.10 from generate_series(1,4) n;
insert into public.vendor_order_items(id,vendor_order_id,catalog_order_item_id,source_order_item_reference,product_name,quantity,supply_price_paise,status)
select pg_temp.id(50+n),pg_temp.id(40+n),pg_temp.id(30+n),'054-I-'||n,'Product '||n,2,10005,'delivered' from generate_series(1,4) n;
-- Seed the approved invoice snapshot for the first item. Phase 5's separate suite exercises approval.
insert into public.supplier_invoices(id,vendor_id,origin,state,version,supplier_number)
values(pg_temp.id(60),pg_temp.id(10),'vendor','approved',1,'INVOICE-054');
insert into public.supplier_invoice_versions(invoice_id,number,author_side,submitted_at,supplier_number,total_paise)
values(pg_temp.id(60),1,'vendor',now(),'INVOICE-054',20010);
insert into public.supplier_invoice_lines(invoice_id,version,item_id,order_id,order_number,product_name,quantity,agreed_unit_paise,reported_unit_paise)
values(pg_temp.id(60),1,pg_temp.id(51),pg_temp.id(41),'054-W-1','Product 1',2,10005,10005);
update public.supplier_invoices set approved_version=1 where id=pg_temp.id(60);

set local role authenticated;
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.id(1),'role','authenticated','aal','aal1')::text,true);
select pg_temp.deny($$select public.catalog_settlement_preview(pg_temp.id(10),pg_temp.day()-4,pg_temp.day()-4)$$,'42501');
select pg_temp.check_result(true,'AAL1 Admin cannot view finance previews');
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.id(1),'role','authenticated','aal','aal2')::text,true);
select pg_temp.check_result(public.catalog_settlement_preview(pg_temp.id(10),pg_temp.day()-4,pg_temp.day()-4)->>'count'='2',
  'Candidates exclude a foreign and unpaid fulfilment');
insert into fixture values('preview',public.catalog_settlement_preview(pg_temp.id(10),pg_temp.day()-4,pg_temp.day()-4,array[pg_temp.id(41)]));
insert into fixture values('create_body',jsonb_build_object('from_day',pg_temp.day()-4,'through_day',pg_temp.day()-4,'orders',array[pg_temp.id(41)],
  'preview_token',pg_temp.get('preview')->>'preview_token','adjustment_paise',-25,'adjustment_type','tax','reason','Fixture authorized deduction'));
select pg_temp.deny($$select public.catalog_settlement_command(null,pg_temp.id(10),'admin','create',0,pg_temp.id(99),
  pg_temp.get('create_body')||jsonb_build_object('orders',array[pg_temp.id(43)]))$$,'40001');
insert into fixture values('batch',public.catalog_settlement_command(null,pg_temp.id(10),'admin','create',0,pg_temp.id(100),pg_temp.get('create_body')));
select pg_temp.check_result(pg_temp.get('batch')=public.catalog_settlement_command(null,pg_temp.id(10),'admin','create',0,pg_temp.id(100),pg_temp.get('create_body'))
  and public.catalog_settlement_statement(pg_temp.settlement(),'admin')->>'payable_paise'='19985',
  'Selected order, authorized deduction and exact paise persist on one idempotent statement');
select pg_temp.deny($$select public.catalog_settlement_command(null,pg_temp.id(10),'admin','create',0,pg_temp.id(101),pg_temp.get('create_body'))$$,'40001');
select pg_temp.deny($$select public.admin_catalog_vendor_settlement_state(pg_temp.settlement(),'processing')$$,'42501');
select pg_temp.check_result(public.catalog_settlement_preview(pg_temp.id(10),pg_temp.day()-4,pg_temp.day()-4)->>'count'='1',
  'Posted earnings are excluded while the unselected fulfilment stays eligible');
select pg_temp.check_result((public.catalog_settlement_list('admin',pg_temp.id(10),null,null,null,'054-W-1')->'summary'->>'outstanding_paise')='19985',
  'Filtered summary comes from posted exact balances');
select pg_temp.command('reconcile',1,102,jsonb_build_object('invoice_id',pg_temp.id(60),'reason','Exact line matched to agreed earning'));
select pg_temp.deny($$select pg_temp.command('reconcile',2,103,jsonb_build_object('invoice_id',pg_temp.id(60),'reason','Duplicate reconciliation'))$$,'P0001');
select pg_temp.check_result(public.catalog_settlement_statement(pg_temp.settlement(),'admin')#>>'{history,0,invoice,matching_line_paise}'='20010',
  'Invoice reconciliation preserves approved version and matching line amount');

select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.id(3),'role','authenticated','aal','aal1')::text,true);
select pg_temp.deny($$select public.catalog_settlement_statement(pg_temp.settlement(),'vendor')$$,'42501');
select pg_temp.deny($$select public.catalog_settlement_list('vendor',pg_temp.id(10))$$,'42501');
select pg_temp.check_result(true,'Cross-vendor statement and list access are denied');
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.id(2),'role','authenticated','aal','aal1')::text,true);
select pg_temp.deny($$select pg_temp.command('payment',2,104,'{}','vendor')$$,'42501');
select pg_temp.command('question',2,105,'{"reason":"Confirm deduction reference"}','vendor');
select pg_temp.check_result(public.catalog_settlement_statement(pg_temp.settlement(),'vendor')->>'status'='disputed',
  'Vendor opens a real settlement dispute and cannot confirm payment');

select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.id(1),'role','authenticated','aal','aal2')::text,true);
select pg_temp.command('resolve',3,106,'{"reason":"Reviewed and confirmed authorization"}');
select pg_temp.command('processing',4,107);
insert into fixture values('payment',jsonb_build_object('amount_paise',19985,'payment_date',pg_temp.day(),
  'payment_method','bank_transfer','payment_reference','UTR-054-001','confirmed',true,'reason','Private bank reconciliation'));
select pg_temp.deny($$select pg_temp.command('payment',5,108,pg_temp.get('payment')||'{"amount_paise":19984}')$$,'P0001');
select pg_temp.deny($$select pg_temp.command('payment',5,109,pg_temp.get('payment')||'{"confirmed":false}')$$,'P0001');
select pg_temp.check_result(true,'Partial and unattested payment attempts are rejected');

insert into fixture values('proof',jsonb_build_object('path',pg_temp.settlement()||'/'||pg_temp.id(1)||'/'||pg_temp.id(95)||'.pdf'));
insert into storage.objects(bucket_id,name,owner_id,metadata)
values('catalog-settlement-proofs',pg_temp.get('proof')->>'path',pg_temp.id(1)::text,'{"mimetype":"application/pdf","size":200}');
update fixture set data=data||jsonb_build_object('proof_path',pg_temp.get('proof')->>'path') where key='payment';

\if :{?settlement_race}
reset role;
create extension if not exists dblink with schema extensions;
select pg_temp.settlement() as contest, pg_temp.get('payment')::text as payload \gset
commit;
select extensions.dblink_connect('first_pay',format('host=%s port=%s dbname=%s',:'HOST',:'PORT',current_database()));
select extensions.dblink_connect('second_pay',format('host=%s port=%s dbname=%s application_name=phase6_payment_waiter',:'HOST',:'PORT',current_database()));
select extensions.dblink_exec(session,'set role authenticated') from unnest(array['first_pay','second_pay']) session;
select extensions.dblink_exec(session,$$set "request.jwt.claims"='{"sub":"a5400000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}'$$)
from unnest(array['first_pay','second_pay']) session;
select extensions.dblink_exec('first_pay','begin');
select * from extensions.dblink('first_pay',format(
  $$select public.catalog_settlement_command(%L,%L,'admin','payment',5,%L,%L)$$,
  :'contest',pg_temp.id(10),pg_temp.id(120),:'payload')) as result(value jsonb);
select extensions.dblink_send_query('second_pay',format(
  $$select public.catalog_settlement_command(%L,%L,'admin','payment',5,%L,%L)$$,
  :'contest',pg_temp.id(10),pg_temp.id(121),:'payload'));
do $$
begin
  for attempt in 1..200 loop
    perform pg_stat_clear_snapshot();
    if exists(select from pg_stat_activity where application_name='phase6_payment_waiter' and wait_event_type='Lock') then return; end if;
    perform pg_sleep(0.01);
  end loop;
  raise exception 'Second payment did not wait on the first transaction';
end $$;
select extensions.dblink_exec('first_pay','commit');
select pg_temp.check_result((select count(*)=0 from extensions.dblink_get_result('second_pay',false) as r(value jsonb))
  and extensions.dblink_error_message('second_pay') like '%Settlement changed%',
  'Concurrent payment waits and loses on stale revision');
select pg_temp.check_result((select count(*)=1 from public.audit_logs where record_id=:'contest' and action='catalog.settlement_paid_v6')
  and (select count(*)=1 from public.vendor_notifications where destination='/settlements/'||:'contest' and title='External settlement payment confirmed'),
  'Race produces one confirmation and one notification');
select extensions.dblink_disconnect('first_pay'),extensions.dblink_disconnect('second_pay');
\quit
\endif

insert into fixture values('confirmed',pg_temp.command('payment',5,110,pg_temp.get('payment')));
select pg_temp.check_result(pg_temp.get('confirmed')=pg_temp.command('payment',5,110,pg_temp.get('payment')),
  'Identical payment retries return the original confirmation');
select pg_temp.deny($$select pg_temp.command('payment',5,111,pg_temp.get('payment'))$$,'40001');
insert into fixture values('preview_other',public.catalog_settlement_preview(pg_temp.id(10),pg_temp.day()-5,pg_temp.day()-4,array[pg_temp.id(42)]));
insert into fixture values('batch_other',public.catalog_settlement_command(null,pg_temp.id(10),'admin','create',0,pg_temp.id(112),
  jsonb_build_object('from_day',pg_temp.day()-5,'through_day',pg_temp.day()-4,'orders',array[pg_temp.id(42)],
    'preview_token',pg_temp.get('preview_other')->>'preview_token')));
select public.catalog_settlement_command((pg_temp.get('batch_other')->>'id')::uuid,pg_temp.id(10),'admin','processing',0,pg_temp.id(113));
select pg_temp.deny($$select public.catalog_settlement_command((pg_temp.get('batch_other')->>'id')::uuid,pg_temp.id(10),'admin','payment',1,pg_temp.id(114),
  pg_temp.get('payment')||'{"amount_paise":20010,"payment_reference":"utr-054-001","proof_path":null}')$$,'23505');
select pg_temp.check_result(public.catalog_settlement_statement((pg_temp.get('batch_other')->>'id')::uuid,'admin')->>'status'='processing',
  'A bank reference cannot confirm two settlements even with different capitalization');
select pg_temp.check_result(public.catalog_settlement_proof(pg_temp.settlement())->>'path'=pg_temp.get('proof')->>'path'
  and public.catalog_settlement_statement(pg_temp.settlement(),'admin')->>'remaining_paise'='0',
  'Authorized Admin gets the recorded proof and exact remaining balance');
reset role;
select pg_temp.check_result((select count(*)=2 from public.vendor_transactions where catalog_settlement_id=pg_temp.settlement())
  and not exists(select from public.payments where order_id=pg_temp.id(21)),
  'Vendor payment creates no duplicate earning or customer payment');
select pg_temp.check_result((select count(*)=1 from public.vendor_notifications
  where destination='/settlements/'||pg_temp.settlement() and title='External settlement payment confirmed')
  and (select count(*)=1 from public.notifications where data->>'url'='/admin/vendors/settlements/'||pg_temp.settlement()),
  'Vendor payment and Admin dispute notifications use stable references');

set local role authenticated;
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.id(2),'role','authenticated','aal','aal1')::text,true);
select pg_temp.deny($$select public.catalog_settlement_proof(pg_temp.settlement())$$,'42501');
select pg_temp.check_result(public.catalog_settlement_statement(pg_temp.settlement(),'vendor')->>'confirmed_paise'='19985'
  and public.catalog_settlement_statement(pg_temp.settlement(),'vendor')::text not like '%Private bank reconciliation%'
  and not exists(select from storage.objects where name=pg_temp.get('proof')->>'path'),
  'Vendor receives the confirmed statement and advice without staff notes or private bank proof');
rollback;
