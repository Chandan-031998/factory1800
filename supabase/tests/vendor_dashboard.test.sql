begin;

create function pg_temp.kpi_id(n int) returns uuid language sql immutable
as $$ select ('a5800000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid $$;
create function pg_temp.kpi_day() returns date language sql stable
as $$ select (now() at time zone 'Asia/Kolkata')::date-8 $$;
create function pg_temp.kpi_start() returns timestamptz language sql stable
as $$ select pg_temp.kpi_day()::timestamp at time zone 'Asia/Kolkata' $$;
create function pg_temp.kpi_actor(n int,level text default 'aal1') returns text language sql
as $$ select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.kpi_id(n),'role','authenticated','aal',level)::text,true) $$;
create function pg_temp.kpi_assert(ok boolean,label text) returns text language plpgsql as $$
begin if ok is distinct from true then raise exception 'Failed: %',label; end if; return 'ok - '||label; end $$;
create function pg_temp.kpi_deny(command text,expected text default '42501') returns void language plpgsql as $$
begin
  begin execute command; exception when others then if sqlstate=expected then return; end if; raise; end;
  raise exception 'Expected SQLSTATE %',expected;
end $$;
create temporary table dashboard_result(key text primary key,data jsonb);
grant select,insert on dashboard_result to authenticated;
create function pg_temp.kpi_result(name text) returns jsonb language sql
as $$ select data from dashboard_result where key=name $$;

insert into auth.users(id,email) select pg_temp.kpi_id(n),'test-058-'||n||'@example.test' from generate_series(1,7) n;
insert into public.user_roles(user_id,role_id) select pg_temp.kpi_id(1),id from public.roles where code='admin';
insert into public.vendors(id,created_by_user_id,store_name,business_name,status,onboarding_completed,created_at)
select pg_temp.kpi_id(10+n),pg_temp.kpi_id(n),'Dashboard '||n,'Dashboard '||n,status,complete,created_at
from (values(2,'approved',true,pg_temp.kpi_start()-interval '1 microsecond'),
 (3,'approved',true,pg_temp.kpi_start()),(4,'pending_verification',true,pg_temp.kpi_start()+interval '1 day'-interval '1 microsecond'),
 (5,'pending_verification',false,pg_temp.kpi_start()+interval '1 day'),(6,'suspended',true,pg_temp.kpi_start()+interval '2 days')) f(n,status,complete,created_at);
insert into public.vendor_users(vendor_id,user_id,role) select pg_temp.kpi_id(10+n),pg_temp.kpi_id(n),'owner' from generate_series(2,6) n;
insert into public.website_settings(key,value) values('return_window_days','0') on conflict(key) do update set value=excluded.value;

-- Use many isolated synthetic orders to prove full-scope aggregation and exact transport above the JS integer range.
select pg_temp.kpi_actor(7);
alter table public.orders disable trigger orders_rate_limit_creation;
insert into public.orders(id,user_id,order_number,idempotency_key,subtotal_paise,total_paise,shipping_address,payment_status,status)
select pg_temp.kpi_id(100+n),pg_temp.kpi_id(7),'058-R-'||n,'058-ORDER-'||n,50000,50000,'{}','paid',
  (case when n<=6 then 'delivered' else 'confirmed' end)::public.order_status from generate_series(1,140) n;
alter table public.orders enable trigger orders_rate_limit_creation;
insert into public.vendor_orders(id,vendor_id,catalog_order_id,source_order_reference,order_number,status,currency,
  created_at,delivered_at,customer_phone)
select pg_temp.kpi_id(300+n),pg_temp.kpi_id(case when n in (4,5,6,36) then 13 else 12 end),pg_temp.kpi_id(100+n),
  '058-R-'||n,'058-W-'||n,case when n<=6 then 'delivered' else 'new' end,'INR',
  case when n=1 then pg_temp.kpi_start() when n=7 then pg_temp.kpi_start()+interval '1 day' else pg_temp.kpi_start()-interval '2 days' end,
  case when n in (1,2) then pg_temp.kpi_start()+interval '1 hour' when n<=6 then pg_temp.kpi_start()-interval '1 day' end,
  'private-phone-sentinel'
from generate_series(1,140) n;
insert into public.vendor_order_items(id,vendor_order_id,source_order_item_reference,product_name,quantity,supply_price_paise,status)
select pg_temp.kpi_id(500+n),pg_temp.kpi_id(300+n),'058-ITEM-'||n,'KPI fixture item',2,10005,'delivered'
from generate_series(1,6) n;
insert into public.payments(id,order_id,provider,provider_payment_id,idempotency_key,amount_paise,status,created_at)
values(pg_temp.kpi_id(701),pg_temp.kpi_id(101),'cod','058-1','058-1',50000,'paid',pg_temp.kpi_start()),
 (pg_temp.kpi_id(702),pg_temp.kpi_id(102),'cod','058-2','058-2',60000,'paid',pg_temp.kpi_start()+interval '1 day'),
 (pg_temp.kpi_id(703),pg_temp.kpi_id(103),'test','058-3','058-3',70000,'authorised',pg_temp.kpi_start()+interval '1 hour'),
 (pg_temp.kpi_id(704),pg_temp.kpi_id(104),'cod','058-4','058-4',80000,'paid',pg_temp.kpi_start()-interval '1 microsecond');

insert into public.vendor_settlements(id,vendor_id,cycle_start,cycle_end,status,gross_amount,deductions_amount,payable_amount,
  confirmed_payment_paise,confirmed_payment_date,confirmed_payment_method,bank_confirmed_at,payment_reference)
select pg_temp.kpi_id(800+n),pg_temp.kpi_id(case when n>=4 then 13 else 12 end),pg_temp.kpi_day()-10*n,pg_temp.kpi_day()-10*n,
  case n when 1 then 'pending' when 4 then 'disputed' else 'completed' end,200.10,
  case when n=1 then 0.25 else 0 end,case when n=1 then 199.85 else 200.10 end,
  case when n=3 then 20010 end,case when n=3 then pg_temp.kpi_day()-2 end,case when n=3 then 'bank_transfer' end,
  case when n=6 then pg_temp.kpi_start()+interval '1 day' when n in (3,5) then pg_temp.kpi_start() end,
  case when n=3 then 'private-bank-reference' end
from (values (1),(3),(4),(5),(6),(9)) x(n);

insert into public.vendor_transactions(vendor_id,vendor_order_id,transaction_type,amount,source_reference,occurred_at,catalog_settlement_id)
select pg_temp.kpi_id(case when n>=4 then 13 else 12 end),pg_temp.kpi_id(300+n),'earning',200.10,
  'catalog:'||pg_temp.kpi_id(300+n),case when n=1 then pg_temp.kpi_start()+interval '1 hour' else pg_temp.kpi_start()-interval '1 day' end,pg_temp.kpi_id(800+n)
from (values (1),(3),(4),(5),(6)) x(n);
insert into public.vendor_transactions(vendor_id,vendor_order_id,transaction_type,amount,source_reference,occurred_at,catalog_settlement_id)
values(pg_temp.kpi_id(12),null,'tax',-0.25,'catalog:adjustment:058',pg_temp.kpi_start(),pg_temp.kpi_id(801));
insert into public.supplier_invoices(id,vendor_id,origin,state,version,supplier_number)
values(pg_temp.kpi_id(901),pg_temp.kpi_id(12),'vendor','approved',1,'INV-058');
insert into public.supplier_invoice_versions(invoice_id,number,author_side,invoice_date,total_paise,internal_note)
values(pg_temp.kpi_id(901),1,'vendor',pg_temp.kpi_day(),45000,'private-invoice-note');
update public.supplier_invoices set approved_version=1 where id=pg_temp.kpi_id(901);
insert into public.supplier_invoice_events(invoice_id,version,action,state,actor_side,occurred_at,reason)
values(pg_temp.kpi_id(901),1,'approve','approved','admin',pg_temp.kpi_start(),'private-invoice-note');
insert into public.vendor_return_cases(vendor_id,vendor_order_item_id,status,reason,created_at)
values(pg_temp.kpi_id(12),pg_temp.kpi_id(501),'requested','private-return-note',pg_temp.kpi_start()),
  (pg_temp.kpi_id(13),pg_temp.kpi_id(504),'closed','other return',pg_temp.kpi_start()+interval '1 day');
-- Seed queue states independently of the document/approval workflow.
alter table public.vendor_products disable trigger enforce_vendor_product_category_readiness;
insert into public.vendor_products(id,vendor_id,name,slug,sku,approval_status,available_quantity)
values(pg_temp.kpi_id(911),pg_temp.kpi_id(12),'058 submitted','058-submitted','058-DS-1','submitted',1),
  (pg_temp.kpi_id(912),pg_temp.kpi_id(12),'058 under review','058-review','058-DS-2','under_review',1),
  (pg_temp.kpi_id(913),pg_temp.kpi_id(13),'058 draft','058-draft','058-DS-3','draft',1);
alter table public.vendor_products enable trigger enforce_vendor_product_category_readiness;
insert into public.vendor_dataset_events(product_id,vendor_id,event,to_status,note,occurred_at)
values(pg_temp.kpi_id(911),pg_temp.kpi_id(12),'corrections','draft','private-dataset-note',pg_temp.kpi_start()),
  (pg_temp.kpi_id(912),pg_temp.kpi_id(12),'approve','approved','private-dataset-note',pg_temp.kpi_start()+interval '1 day');

set local role anon;
select pg_temp.kpi_deny($$select public.vendor_dashboard_summary(null,null,null)$$);
select pg_temp.kpi_deny($$select public.admin_vendor_dashboard(null,null)$$);
set local role authenticated;
select pg_temp.kpi_actor(1);
select pg_temp.kpi_deny($$select public.admin_vendor_dashboard(pg_temp.kpi_day(),pg_temp.kpi_day())$$);
select pg_temp.kpi_actor(1,'aal2');
select pg_temp.kpi_deny($$select public.admin_vendor_dashboard(pg_temp.kpi_day(),pg_temp.kpi_day()+366)$$,'22023');
insert into dashboard_result values('admin',public.admin_vendor_dashboard(pg_temp.kpi_day(),pg_temp.kpi_day())),
 ('next',public.admin_vendor_dashboard(pg_temp.kpi_day()+1,pg_temp.kpi_day()+1));

select pg_temp.kpi_assert(pg_temp.kpi_result('admin')->'current'=pg_temp.kpi_result('next')->'current'
  and pg_temp.kpi_result('admin')#>>'{current,approval_queue,pending_verification}'='1'
  and pg_temp.kpi_result('admin')#>>'{period,registrations}'='2'
  and pg_temp.kpi_result('next')#>>'{period,registrations}'='1'
  and pg_temp.kpi_result('admin')#>>'{period,fulfilments_created}'='1'
  and pg_temp.kpi_result('admin')#>>'{period,deliveries_completed}'='2'
  and pg_temp.kpi_result('admin')#>>'{period,returns_opened}'='1',
  'current state ignores the period while counts use their own Kolkata timestamps');
select pg_temp.kpi_assert(pg_temp.kpi_result('admin')#>>'{period,retail_receipts_paise}'='50000'
  and pg_temp.kpi_result('next')#>>'{period,retail_receipts_paise}'='60000'
  and pg_temp.kpi_result('admin')#>>'{period,supplier_line_value_paise}'='20010'
  and pg_temp.kpi_result('admin')#>>'{period,recorded_earnings_paise}'='20010'
  and pg_temp.kpi_result('admin')#>>'{period,authorized_adjustments_paise}'='-25'
  and pg_temp.kpi_result('admin')#>>'{period,approved_invoice_claims_paise}'='45000',
  'retail receipts, historical supplier value, earnings, authorized adjustments and invoice claims stay separate');
select pg_temp.kpi_assert(pg_temp.kpi_result('admin')#>>'{settlements,eligible_paise}'='20010'
  and pg_temp.kpi_result('admin')#>>'{settlements,awaiting_paise}'='19985'
  and pg_temp.kpi_result('admin')#>>'{settlements,outstanding_paise}'='39995'
  and pg_temp.kpi_result('admin')#>>'{settlements,disputed_paise}'='20010'
  and pg_temp.kpi_result('admin')#>>'{settlements,confirmed_paise}'='20010'
  and pg_temp.kpi_result('admin')#>>'{settlements,historical_confirmations}'='2'
  and pg_temp.kpi_result('admin')#>>'{period,payments_recorded_paise}'='20010'
  and pg_temp.kpi_result('next')#>'{period,payments_recorded_paise}'='null',
  'unposted earnings are outside balances, exact payments use recorded confirmation time and unknown-only payments stay null');
select pg_temp.kpi_assert((select array_agg(r->>'id') from jsonb_array_elements(public.admin_vendor_dataset_list(review_status=>'submitted')->'rows') r)
   =array[pg_temp.kpi_id(911)::text]
  and (select array_agg(r->>'id') from jsonb_array_elements(public.admin_vendor_dataset_list(review_status=>'under_review')->'rows') r)
   =array[pg_temp.kpi_id(912)::text]
  and (select array_agg(r->>'id' order by r->>'id') from jsonb_array_elements(public.admin_vendor_dataset_list(review_status=>'pending_review')->'rows') r)
   =array[pg_temp.kpi_id(911)::text,pg_temp.kpi_id(912)::text],
  'dataset queues contain exactly the single-state or combined rows');
select pg_temp.kpi_assert(public.catalog_settlement_list('admin',state=>'pending')#>>'{rows,0,id}'=pg_temp.kpi_id(801)::text
  and public.catalog_settlement_list('admin',state=>'disputed')#>>'{rows,0,id}'=pg_temp.kpi_id(804)::text
  and pg_temp.kpi_result('admin')#>>'{current,settlement_pending}'=public.catalog_settlement_list('admin',state=>'pending')->>'count'
  and pg_temp.kpi_result('admin')#>>'{current,settlement_disputed}'=public.catalog_settlement_list('admin',state=>'disputed')->>'count',
  'dashboard pending/disputed counts link to the exact catalogue-only settlement queues');
select pg_temp.kpi_assert(jsonb_array_length(pg_temp.kpi_result('admin')->'activity')=2
  and pg_temp.kpi_result('admin')::text not like '%private-%',
  'period activity maps published record IDs and omits notes, phone values and bank references');

select pg_temp.kpi_actor(2);
insert into dashboard_result values('a',public.vendor_dashboard_summary(pg_temp.kpi_id(12),pg_temp.kpi_day(),pg_temp.kpi_day()));
select pg_temp.kpi_deny($$select public.vendor_dashboard_summary(pg_temp.kpi_id(13),pg_temp.kpi_day(),pg_temp.kpi_day())$$);
select pg_temp.kpi_deny($$select public.vendor_dashboard_operations(null)$$);
select pg_temp.kpi_assert(pg_temp.kpi_result('a')->'settlements'=public.catalog_settlement_list('vendor',pg_temp.kpi_id(12))->'summary'
  and pg_temp.kpi_result('a')#>>'{current,fulfilments,new}'='133'
  and pg_temp.kpi_result('a')#>>'{period,returns_opened}'='1'
  and pg_temp.kpi_result('a')#>>'{current,datasets,submitted}'='1'
  and pg_temp.kpi_result('a')#>>'{settlements,outstanding_paise}'='19985',
  'approved Vendor A gets complete beyond-one-page aggregates and exactly the Phase 6 summary');
select pg_temp.kpi_assert((select array_agg(k order by k) from jsonb_object_keys(pg_temp.kpi_result('a')) k)=
  array['as_of','current','end_day','period','settlements','start_day','vendor_id']
  and pg_temp.kpi_result('a')::text !~ '(retail_receipts|supplier_line_value|customer|bank|private-|storage|margin|price_proposals)',
  'Vendor output excludes cross-portal financial fields, Admin notes, contact, bank and storage data');
select pg_temp.kpi_actor(3);
select pg_temp.kpi_assert(public.vendor_dashboard_summary(pg_temp.kpi_id(13),pg_temp.kpi_day(),pg_temp.kpi_day())
  #>>'{settlements,disputed_paise}'='20010','approved Vendor B sees its own disputed balance');
select pg_temp.kpi_actor(4);
select pg_temp.kpi_deny($$select public.vendor_dashboard_summary(pg_temp.kpi_id(14),pg_temp.kpi_day(),pg_temp.kpi_day())$$);
select pg_temp.kpi_actor(6);
select pg_temp.kpi_deny($$select public.vendor_dashboard_summary(pg_temp.kpi_id(16),pg_temp.kpi_day(),pg_temp.kpi_day())$$);
select pg_temp.kpi_assert(true,'non-approved actors and unauthorized RPC access are denied');

reset role;
insert into public.vendor_transactions(vendor_id,vendor_order_id,transaction_type,amount,source_reference,occurred_at,catalog_settlement_id)
select pg_temp.kpi_id(12),pg_temp.kpi_id(300+n),'earning',999999999999.99,
  'catalog:'||pg_temp.kpi_id(300+n),pg_temp.kpi_start(),pg_temp.kpi_id(801)
from generate_series(41,140) n;
set local role authenticated;
select pg_temp.kpi_actor(1,'aal2');
select pg_temp.kpi_assert(public.admin_vendor_dashboard(pg_temp.kpi_day(),pg_temp.kpi_day())
  #>>'{period,recorded_earnings_paise}'='10000000000019910','integer paise aggregate remains exact beyond the JavaScript safe integer range');
rollback;
