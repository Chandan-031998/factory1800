-- Requires the Seller baseline and migration 053. Runs in a disposable database.
\if :{?invoice_race}
select inet_server_addr() is null and left(:'HOST',1)='/' as local_socket \gset
\if :local_socket
\else
do $$ begin raise exception 'Run the fixture only on a disposable Unix socket'; end $$;
\quit
\endif
\endif
begin;

create function pg_temp.fixture(n integer) returns uuid language sql immutable
as $$ select ('a5300000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid $$;
create function pg_temp.check_invoice(pass boolean,label text) returns text language plpgsql
as $$ begin if pass is distinct from true then raise exception '%',label; end if; return 'ok - '||label; end $$;
create function pg_temp.deny_invoice(command text,expected text) returns void language plpgsql
as $$
begin
  begin execute command;
  exception when others then if sqlstate=expected then return; end if; raise;
  end;
  raise exception 'Expected %',expected;
end
$$;

create temporary table responses(key text primary key,value jsonb not null);
grant all on responses to authenticated;
create function pg_temp.id(key text) returns uuid language sql
as $$ select (value->>'id')::uuid from responses where responses.key=id.key $$;
create function pg_temp.command(saved text,supplier int,side text,operation text,revision int,token int,body jsonb default '{}')
returns jsonb language sql
as $$ select public.supplier_invoice_command(pg_temp.id(saved),pg_temp.fixture(supplier),side,operation,revision,pg_temp.fixture(token),body) $$;
create function pg_temp.original_path(invoice text,actor int,object_id int) returns text language sql
as $$ select pg_temp.id(invoice)::text||'/'||pg_temp.fixture(actor)||'/'||pg_temp.fixture(object_id)||'.pdf' $$;
create function pg_temp.line(item int,quantity int,amount bigint) returns jsonb language sql
as $$ select jsonb_build_object('item_id',pg_temp.fixture(item),'quantity',quantity,'reported_unit_paise',amount) $$;
create function pg_temp.body(number_value text,original text,line_items jsonb,subtotal bigint,total bigint) returns jsonb language sql
as $$ select jsonb_build_object('supplier_number',number_value,'invoice_date',current_date-1,'currency','INR',
  'supplier_business','Supplier Example','supplier_tax_id','FIXTURE-ID','document_id',pg_temp.id(original),
  'subtotal_paise',subtotal,'total_paise',total,'lines',line_items) $$;

insert into auth.users(id,email) select pg_temp.fixture(n),'phase-053-'||n||'@example.test' from generate_series(1,4) n;
insert into public.roles(code,name) values('admin','Administrator') on conflict(code) do nothing;
insert into public.user_roles(user_id,role_id) select pg_temp.fixture(1),id from public.roles where code='admin';
insert into public.vendors(id,created_by_user_id,store_name,business_name,status,onboarding_completed)
values(pg_temp.fixture(10),pg_temp.fixture(2),'Invoice Supplier A','Invoice Supplier A','approved',true),
      (pg_temp.fixture(11),pg_temp.fixture(3),'Invoice Supplier B','Invoice Supplier B','approved',true);
insert into public.vendor_users(vendor_id,user_id,role)
values(pg_temp.fixture(10),pg_temp.fixture(2),'owner'),(pg_temp.fixture(11),pg_temp.fixture(3),'owner');

select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.fixture(4),'role','authenticated','aal','aal1')::text,true);

insert into public.orders(id,user_id,order_number,idempotency_key,subtotal_paise,total_paise,shipping_address,payment_status,status)
select pg_temp.fixture(20+n),pg_temp.fixture(4),'053-P-'||n,'053-ORDER-'||n,50000,50000,'{}',
  (case when n=6 then 'pending' else 'paid' end)::public.payment_status, 'delivered' from generate_series(1,7) n;
insert into public.order_items(id,order_id,sku,product_name,product_snapshot,quantity,unit_price_paise,line_total_paise)
select pg_temp.fixture(30+n),pg_temp.fixture(20+n),'053-'||n,'Product '||n,'{}',case when n=2 then 3 else 2 end,
  10000,case when n=2 then 30000 else 20000 end from generate_series(1,7) n;
insert into public.vendor_orders(id,vendor_id,catalog_order_id,source_order_reference,order_number,status,currency,delivered_at,vendor_earnings)
select pg_temp.fixture(40+n),pg_temp.fixture(case when n=4 then 11 else 10 end),pg_temp.fixture(20+n),'053-P-'||n,'053-W-'||n,
  'delivered','INR',now()-interval '4 days',case when n=2 then 90.21 else 200.10 end from generate_series(1,7) n;
insert into public.vendor_order_items(id,vendor_order_id,catalog_order_item_id,source_order_item_reference,product_name,quantity,supply_price_paise,status)
select pg_temp.fixture(50+n),pg_temp.fixture(40+n),pg_temp.fixture(30+n),'053-I-'||n,'Product '||n,
  case when n=2 then 3 else 2 end,case when n=2 then 3007 else 10005 end,case when n=3 then 'cancelled' else 'delivered' end
from generate_series(1,7) n;
insert into storage.objects(bucket_id,name,metadata)
values('return-attachments',pg_temp.fixture(1)||'/legacy-053.pdf','{"mimetype":"application/pdf","size":50}');

set local role authenticated;
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.fixture(1),'role','authenticated','aal','aal2')::text,true);
select pg_temp.deny_invoice($$select public.admin_set_vendor_storage('supplier-invoice-originals',null)$$,'P0001');
select pg_temp.check_invoice(not (public.admin_vendor_storage_settings()->'private_buckets' ? 'supplier-invoice-originals'),
  'Private invoice originals cannot be configured as general vendor documents or media');
select public.admin_record_catalog_vendor_invoice(pg_temp.fixture(45),'LEGACY-053',pg_temp.fixture(1)||'/legacy-053.pdf');
reset role;
select pg_temp.check_invoice(public.vendor_catalog_invoice_path(pg_temp.fixture(45),pg_temp.fixture(2))
  =pg_temp.fixture(1)||'/legacy-053.pdf' and public.vendor_catalog_invoice_path(pg_temp.fixture(45),pg_temp.fixture(3)) is null,
  'Legacy order signer still resolves only the authorized original');
select pg_temp.check_invoice(not has_function_privilege('authenticated','public.vendor_catalog_invoice_path(uuid,uuid)','execute')
  and has_function_privilege('service_role','public.vendor_catalog_invoice_path(uuid,uuid)','execute'),
  'Legacy locator remains service-only');

set local role authenticated;
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.fixture(1),'role','authenticated','aal','aal1')::text,true);
select pg_temp.deny_invoice($$select pg_temp.command('unset',10,'admin','create',0,100)$$,'42501');
select pg_temp.check_invoice(true,'AAL1 Admin cannot open an invoice draft');
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.fixture(2),'role','authenticated','aal','aal1')::text,true);
select pg_temp.check_invoice((public.supplier_invoice_candidates('vendor',pg_temp.fixture(10))->>'count')::int=3,
  'Eligible items omit cancellation, unpaid orders, archive allocations and foreign vendor');
insert into responses values('vendor_invoice',pg_temp.command('unset',10,'vendor','create',0,101));
select pg_temp.check_invoice(pg_temp.command('unset',10,'vendor','create',0,101)=
  (select value from responses where key='vendor_invoice'),'Repeated command creates one draft');
select pg_temp.deny_invoice($$select pg_temp.command('unset',11,'vendor','create',0,102)$$,'42501');
select pg_temp.deny_invoice($$select public.supplier_invoice_register_original(pg_temp.id('vendor_invoice'),'vendor',
  pg_temp.original_path('vendor_invoice',2,90),'invoice.pdf')$$,'P0001');

insert into storage.objects(bucket_id,name,owner_id,metadata) values
 ('supplier-invoice-originals',pg_temp.original_path('vendor_invoice',2,90),pg_temp.fixture(2)::text,'{"mimetype":"application/pdf","size":700}'),
 ('supplier-invoice-originals',pg_temp.original_path('vendor_invoice',2,91),pg_temp.fixture(2)::text,'{"mimetype":"image/png","size":700}');
select pg_temp.deny_invoice($$select public.supplier_invoice_register_original(pg_temp.id('vendor_invoice'),'vendor',
  pg_temp.original_path('vendor_invoice',2,91),'invoice.pdf')$$,'P0001');
insert into responses values('vendor_pdf',public.supplier_invoice_register_original(pg_temp.id('vendor_invoice'),'vendor',
  pg_temp.original_path('vendor_invoice',2,90),'invoice.pdf'));
select pg_temp.check_invoice((select value from responses where key='vendor_pdf')=public.supplier_invoice_register_original(
  pg_temp.id('vendor_invoice'),'vendor',pg_temp.original_path('vendor_invoice',2,90),'invoice.pdf'),
  'Authorized upload and registration are separate and safe to retry');
select pg_temp.deny_invoice($$select pg_temp.command('vendor_invoice',10,'vendor','submit',0,103,
  pg_temp.body('INV-053','vendor_pdf',jsonb_build_array(pg_temp.line(54,2,10005)),20010,20010))$$,'23514');
select pg_temp.deny_invoice($$select pg_temp.command('vendor_invoice',10,'vendor','submit',0,104,
  pg_temp.body('INV-053','vendor_pdf',jsonb_build_array(pg_temp.line(51,1,10005)),10005,10005))$$,'23514');
select pg_temp.deny_invoice($$select pg_temp.command('vendor_invoice',10,'vendor','submit',0,105,
  pg_temp.body('INV-053','vendor_pdf',jsonb_build_array(pg_temp.line(53,2,10005)),20010,20010))$$,'23514');
select pg_temp.deny_invoice($$select pg_temp.command('vendor_invoice',10,'vendor','submit',0,106,
  pg_temp.body('INV-053','vendor_pdf',jsonb_build_array(pg_temp.line(51,2,10005),pg_temp.line(51,2,10005)),40020,40020))$$,'P0001');
select pg_temp.deny_invoice($$select pg_temp.command('vendor_invoice',10,'vendor','submit',0,107,
  pg_temp.body('INV-053','vendor_pdf',jsonb_build_array(pg_temp.line(51,2,10005)),20010,20011))$$,'23514');

insert into responses values('reported',pg_temp.body('INV-053','vendor_pdf',
  jsonb_build_array(pg_temp.line(51,2,10006),pg_temp.line(52,3,3007)),29033,29042)
    ||'{"tax_mode":"exclusive","tax_paise":11,"adjustment_paise":-2,"adjustment_reason":"Supplier discount"}');
select pg_temp.command('vendor_invoice',10,'vendor','save',0,108,(select value from responses where key='reported'));
select pg_temp.check_invoice(public.supplier_invoice_detail(pg_temp.id('vendor_invoice'),'vendor')#>>'{versions,0,total_paise}'='29042',
  'Vendor saves exact paise arithmetic in a private two-order draft');
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.fixture(1),'role','authenticated','aal','aal2')::text,true);
select pg_temp.deny_invoice($$select public.supplier_invoice_detail(pg_temp.id('vendor_invoice'),'admin')$$,'42501');
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.fixture(2),'role','authenticated','aal','aal1')::text,true);
insert into responses values('first_submit',pg_temp.command('vendor_invoice',10,'vendor','submit',1,109,(select value from responses where key='reported')));
select pg_temp.check_invoice(pg_temp.command('vendor_invoice',10,'vendor','submit',1,109,(select value from responses where key='reported'))=
  (select value from responses where key='first_submit'),
  'Vendor submits one allocated invoice across two fulfilments with idempotent notification');
select pg_temp.check_invoice((select count(*)=1 from storage.objects where name=pg_temp.original_path('vendor_invoice',2,90))
  and public.supplier_invoice_original(pg_temp.id('vendor_invoice'),'vendor',1)->>'path'=pg_temp.original_path('vendor_invoice',2,90),
  'Owner can resolve and read the registered original');
select pg_temp.deny_invoice($$update public.supplier_invoice_versions set total_paise=1$$,'42501');
with deleted as (delete from storage.objects where name=pg_temp.original_path('vendor_invoice',2,90) returning id)
select pg_temp.check_invoice((select count(*)=0 from deleted),'Original object cannot be deleted by its uploader');
with changed as (update storage.objects set metadata='{"size":2}' where name=pg_temp.original_path('vendor_invoice',2,90) returning id)
select pg_temp.check_invoice((select count(*)=0 from changed),'Original object cannot be overwritten by its uploader');

select pg_temp.deny_invoice($$select pg_temp.command('vendor_invoice',10,'vendor','approve',2,110)$$,'42501');

insert into responses values('duplicate',pg_temp.command('unset',10,'vendor','create',0,111));
insert into storage.objects(bucket_id,name,owner_id,metadata)
values('supplier-invoice-originals',pg_temp.original_path('duplicate',2,93),pg_temp.fixture(2)::text,'{"mimetype":"application/pdf","size":710}');
insert into responses values('duplicate_pdf',public.supplier_invoice_register_original(pg_temp.id('duplicate'),'vendor',
  pg_temp.original_path('duplicate',2,93),'duplicate.pdf'));
select pg_temp.deny_invoice($$select pg_temp.command('duplicate',10,'vendor','submit',0,112,
  pg_temp.body('INV-NEW','duplicate_pdf',jsonb_build_array(pg_temp.line(52,3,3007)),9021,9021))$$,'23514');
select pg_temp.check_invoice((public.supplier_invoice_candidates('vendor',pg_temp.fixture(10))->>'count')::int=1,
  'Active complete-line allocation blocks duplicate supplier claims');
select pg_temp.deny_invoice($$select pg_temp.command('duplicate',10,'vendor','submit',0,126,
  pg_temp.body('inv-053','duplicate_pdf',jsonb_build_array(pg_temp.line(57,2,10005)),20010,20010))$$,'23505');
select pg_temp.deny_invoice($$select pg_temp.command('duplicate',10,'vendor','submit',0,127,
  pg_temp.body('legacy-053','duplicate_pdf',jsonb_build_array(pg_temp.line(57,2,10005)),20010,20010))$$,'23505');
select pg_temp.check_invoice(true,'Case-insensitive active number checks cover structured and legacy claims independently of item use');


select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.fixture(3),'role','authenticated','aal','aal1')::text,true);
select pg_temp.deny_invoice($$select public.supplier_invoice_detail(pg_temp.id('vendor_invoice'),'vendor')$$,'42501');
select pg_temp.deny_invoice($$select public.supplier_invoice_original(pg_temp.id('vendor_invoice'),'vendor',1)$$,'42501');
select pg_temp.check_invoice(not exists(select from storage.objects where name=pg_temp.original_path('vendor_invoice',2,90)),
  'Foreign tenant cannot locate, read or sign the historical PDF');

select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.fixture(1),'role','authenticated','aal','aal2')::text,true);
select pg_temp.command('vendor_invoice',10,'admin','start',2,113);
select pg_temp.deny_invoice($$select pg_temp.command('vendor_invoice',10,'admin','approve',3,114)$$,'P0001');
select pg_temp.check_invoice(public.supplier_invoice_detail(pg_temp.id('vendor_invoice'),'admin')#>>'{versions,0,lines,0,reported_unit_paise}'='10006'
  and public.supplier_invoice_detail(pg_temp.id('vendor_invoice'),'admin')#>>'{versions,0,lines,0,agreed_unit_paise}'='10005',
  'Reported and agreed line snapshots stay distinct and approval requires discrepancy explanation');
select pg_temp.command('vendor_invoice',10,'admin','corrections',3,115,'{"reason":"Supply corrected PDF and amounts"}');

select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.fixture(2),'role','authenticated','aal','aal1')::text,true);
insert into storage.objects(bucket_id,name,owner_id,metadata)
values('supplier-invoice-originals',pg_temp.original_path('vendor_invoice',2,94),pg_temp.fixture(2)::text,'{"mimetype":"application/pdf","size":710}');
insert into responses values('corrected_pdf',public.supplier_invoice_register_original(pg_temp.id('vendor_invoice'),'vendor',
  pg_temp.original_path('vendor_invoice',2,94),'corrected.pdf'));
select pg_temp.command('vendor_invoice',10,'vendor','submit',4,116,pg_temp.body('INV-053','corrected_pdf',
  jsonb_build_array(pg_temp.line(51,2,10005),pg_temp.line(52,3,3007)),29031,29031));
select pg_temp.check_invoice(public.supplier_invoice_original(pg_temp.id('vendor_invoice'),'vendor',1)->>'filename'='invoice.pdf'
  and public.supplier_invoice_original(pg_temp.id('vendor_invoice'),'vendor',2)->>'filename'='corrected.pdf'
  and public.supplier_invoice_detail(pg_temp.id('vendor_invoice'),'vendor')#>>'{versions,1,total_paise}'='29042',
  'Resubmission preserves both originals and the exact prior amount');

reset role;
insert into public.website_settings(key,value) values('return_window_days','0') on conflict(key) do update set value=excluded.value;
set local role authenticated;
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.fixture(1),'role','authenticated','aal','aal2')::text,true);
insert into responses values('settlement',jsonb_build_object('id',public.admin_build_catalog_vendor_settlement(
  pg_temp.fixture(10),(now() at time zone 'Asia/Kolkata')::date-4,(now() at time zone 'Asia/Kolkata')::date-4)));
select pg_temp.command('vendor_invoice',10,'admin','start',5,117);
select pg_temp.deny_invoice($$select public.admin_record_catalog_vendor_invoice(pg_temp.fixture(41),'STRUCTURED-OVERLAP',
  pg_temp.fixture(1)||'/legacy-053.pdf')$$,'23505');

\if :{?invoice_race}
reset role;
create extension if not exists dblink with schema extensions;
select pg_temp.id('vendor_invoice') as contest \gset
commit;

select extensions.dblink_connect('invoice_first',format('host=%s port=%s dbname=%s',:'HOST',:'PORT',current_database()));
select extensions.dblink_connect('invoice_second',format('host=%s port=%s dbname=%s application_name=invoice_053_waiter',:'HOST',:'PORT',current_database()));
select extensions.dblink_exec(connection,'set role authenticated') from unnest(array['invoice_first','invoice_second']) connection;
select extensions.dblink_exec(connection,$$set "request.jwt.claims"='{"sub":"a5300000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}'$$)
from unnest(array['invoice_first','invoice_second']) connection;
select extensions.dblink_exec('invoice_first','begin');
select * from extensions.dblink('invoice_first',format(
  $$select public.supplier_invoice_command(%L,%L,'admin','approve',6,%L,'{}')$$,
  :'contest',pg_temp.fixture(10),pg_temp.fixture(150))) as result(value jsonb);
select extensions.dblink_send_query('invoice_second',format(
  $$select public.supplier_invoice_command(%L,%L,'admin','reject',6,%L,'{"reason":"Competing stale decision"}')$$,
  :'contest',pg_temp.fixture(10),pg_temp.fixture(151)));
do $$
begin
  for attempt in 1..200 loop
    perform pg_stat_clear_snapshot();
    if exists(select from pg_stat_activity where application_name='invoice_053_waiter' and wait_event_type='Lock') then return; end if;
    perform pg_sleep(0.01);
  end loop;
  raise exception 'Second decision did not block on the first';
end
$$;
select extensions.dblink_exec('invoice_first','commit');
select pg_temp.check_invoice((select count(*)=0 from extensions.dblink_get_result('invoice_second',false) as result(value jsonb)),
  'Concurrent invoice decision waits and fails on the stale revision');
select pg_temp.check_invoice(extensions.dblink_error_message('invoice_second') like '%invoice changed%'
  and (select count(*)=1 from public.supplier_invoice_events where invoice_id=:'contest' and action in ('approve','reject'))
  and (select count(*)=1 from public.vendor_notifications where destination='/invoices/'||:'contest' and title='Supplier invoice approved'),
  'Concurrent review produces one committed invoice decision and notification');
select extensions.dblink_disconnect('invoice_first'),extensions.dblink_disconnect('invoice_second');
\quit
\endif

reset role;
insert into responses values('before_finance',(
  select jsonb_build_object('transactions',(select count(*) from public.vendor_transactions where vendor_id=pg_temp.fixture(10)),
    'settlement',(select to_jsonb(s) from public.vendor_settlements s where id=pg_temp.id('settlement')),
    'payments',(select count(*) from public.payments where order_id=pg_temp.fixture(21)))
));
set local role authenticated;
insert into responses values('approval',pg_temp.command('vendor_invoice',10,'admin','approve',6,118));
select pg_temp.check_invoice((select value from responses where key='approval')=pg_temp.command('vendor_invoice',10,'admin','approve',6,118)
  and public.supplier_invoice_detail(pg_temp.id('vendor_invoice'),'admin')->>'approved_version'='2',
  'An approved immutable version is pinned and identical approval retries are safe');
select pg_temp.deny_invoice($$select pg_temp.command('vendor_invoice',10,'admin','reject',6,119,'{"reason":"Stale decision"}')$$,'40001');
select pg_temp.deny_invoice($$select pg_temp.command('vendor_invoice',10,'admin','save',7,120,'{"lines":[]}')$$,'42501');
select pg_temp.check_invoice((select sum((line->>'matched_paise')::int)=29031 and bool_and(line->>'settlement_id'=pg_temp.id('settlement')::text)
  from jsonb_array_elements(public.supplier_invoice_detail(pg_temp.id('vendor_invoice'),'admin')#>'{versions,0,lines}') line),
  'Approved lines resolve to posted order earnings and their existing settlement without creating a second ledger');
reset role;
select pg_temp.check_invoice((select value from responses where key='before_finance')=(
  select jsonb_build_object('transactions',(select count(*) from public.vendor_transactions where vendor_id=pg_temp.fixture(10)),
    'settlement',(select to_jsonb(s) from public.vendor_settlements s where id=pg_temp.id('settlement')),
    'payments',(select count(*) from public.payments where order_id=pg_temp.fixture(21)))
), 'Approval leaves existing ledger counts, payment rows and settlement payment state unchanged');

set local role authenticated;
insert into responses values('admin_invoice',pg_temp.command('unset',11,'admin','create',0,121));
insert into storage.objects(bucket_id,name,owner_id,metadata)
values('supplier-invoice-originals',pg_temp.original_path('admin_invoice',1,95),pg_temp.fixture(1)::text,'{"mimetype":"application/pdf","size":500}');
insert into responses values('admin_pdf',public.supplier_invoice_register_original(pg_temp.id('admin_invoice'),'admin',
  pg_temp.original_path('admin_invoice',1,95),'received.pdf'));
select pg_temp.command('admin_invoice',11,'admin','submit',0,122,pg_temp.body('EXTERNAL-053','admin_pdf',
  jsonb_build_array(pg_temp.line(54,2,10005)),20010,20010)||'{"internal_note":"Confidential reconciliation"}');
select pg_temp.check_invoice((public.supplier_invoice_list('admin')->'summary'->>'recorded_paise')::int=49041
  and (public.supplier_invoice_list('admin')->'summary'->>'approved_paise')::int=29031,
  'Received and approved totals come from current submitted versions without draft or order amounts');
reset role;
select pg_temp.check_invoice((select count(*)=1 from public.notifications where data->>'url'='/admin/vendors/vendor-invoices/'||pg_temp.id('vendor_invoice')
  and type='supplier_invoice.submitted') and (select count(*)=1 from public.notifications
    where data->>'url'='/admin/vendors/vendor-invoices/'||pg_temp.id('vendor_invoice') and type='supplier_invoice.resubmitted'),
  'Admin submission notices deduplicate and target the structured invoice');

set local role authenticated;
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.fixture(3),'role','authenticated','aal','aal1')::text,true);
select pg_temp.check_invoice(public.supplier_invoice_detail(pg_temp.id('admin_invoice'),'vendor')->>'origin'='admin'
  and not (public.supplier_invoice_detail(pg_temp.id('admin_invoice'),'vendor')#>'{versions,0}' ? 'internal_note')
  and public.supplier_invoice_original(pg_temp.id('admin_invoice'),'vendor',1)->>'filename'='received.pdf'
  and exists(select from public.vendor_notifications where destination='/invoices/'||pg_temp.id('admin_invoice')
    and title='Received supplier invoice recorded'),
  'Vendor can see its Admin-recorded single-line original and inbox link while Admin notes remain private');

select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.fixture(1),'role','authenticated','aal','aal2')::text,true);
select pg_temp.command('admin_invoice',11,'admin','start',1,123);
select pg_temp.command('admin_invoice',11,'admin','reject',2,124,'{"reason":"Original number could not be verified"}');
select pg_temp.check_invoice((public.supplier_invoice_candidates('admin',pg_temp.fixture(11))->>'count')::int=1
  and public.supplier_invoice_detail(pg_temp.id('admin_invoice'),'admin')#>>'{events,0,reason}'='Original number could not be verified',
  'Rejection releases the allocation and retains history');

select pg_temp.command('vendor_invoice',10,'admin','flag',7,125,'{"reason":"Supplier reported a post-approval discrepancy"}');
select pg_temp.check_invoice(public.supplier_invoice_detail(pg_temp.id('vendor_invoice'),'admin')->>'state'='approved'
  and public.supplier_invoice_detail(pg_temp.id('vendor_invoice'),'admin')->>'approved_version'='2'
  and public.supplier_invoice_detail(pg_temp.id('vendor_invoice'),'admin')#>>'{events,0,action}'='flag',
  'Post-approval issues append an event without replacing the approved version');

rollback;
