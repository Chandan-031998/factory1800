-- Run on a disposable database with the Seller baseline and 051. All fixtures roll back.
\if :{?commercial_race}
select pg_catalog.inet_server_addr() is null and left(:'HOST',1)='/' as local_socket \gset
\if :local_socket
\else
do $$ begin raise exception 'Run the race only on a disposable Unix-socket database'; end $$;
\quit
\endif
\endif
begin;

create function pg_temp.dataset_id(n integer) returns uuid language sql immutable
as $$ select ('a5100000-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid $$;
create function pg_temp.check_dataset(pass boolean, message text) returns text language plpgsql
as $$ begin if pass is distinct from true then raise exception '%',message; end if; return 'ok - '||message; end $$;
create function pg_temp.deny_dataset(command text, state text) returns void language plpgsql
as $$
begin
  begin execute command;
  exception when others then if sqlstate=state then return; end if; raise;
  end;
  raise exception 'Expected denial %',state;
end
$$;

insert into auth.users(id) select pg_temp.dataset_id(n) from generate_series(1,4) n;
insert into public.roles(code,name) values('admin','Administrator') on conflict(code) do nothing;
insert into public.user_roles(user_id,role_id)
select pg_temp.dataset_id(1),id from public.roles where code='admin';
insert into public.vendors(id,created_by_user_id,store_name,business_name,business_type,business_email,business_phone,status,onboarding_completed)
values(pg_temp.dataset_id(10),pg_temp.dataset_id(2),'Dataset Supplier','Dataset Supplier','individual','dataset-051@example.test','1234567890','approved',true),
  (pg_temp.dataset_id(11),pg_temp.dataset_id(3),'Other Dataset Supplier','Other Dataset Supplier','individual','other-051@example.test','1234567890','approved',true);
insert into public.vendor_users(vendor_id,user_id,role)
values(pg_temp.dataset_id(10),pg_temp.dataset_id(2),'owner'),(pg_temp.dataset_id(11),pg_temp.dataset_id(3),'owner');
insert into public.vendor_addresses(vendor_id,address_type,address_line1,city,country,postal_code)
select pg_temp.dataset_id(10),kind,'Fixture road','Mysuru','IN','570001' from unnest(array['registered','pickup','return']) kind;
insert into public.vendor_bank_accounts(vendor_id,account_holder_name,bank_name,encrypted_account_number)
values(pg_temp.dataset_id(10),'Dataset Fixture','Fixture Bank','isolated-fixture');
insert into public.vendor_agreements(vendor_id,accepted_by,agreement_version)
values(pg_temp.dataset_id(10),pg_temp.dataset_id(2),'051-fixture');
insert into public.categories(id,name,slug) values(pg_temp.dataset_id(20),'Dataset Category','dataset-051-root');
insert into public.categories(id,name,slug,parent_id)
values(pg_temp.dataset_id(21),'Dataset Subcategory','dataset-051-sub',pg_temp.dataset_id(20));
insert into public.vendor_categories(vendor_id,category_id) values(pg_temp.dataset_id(10),pg_temp.dataset_id(21));
insert into public.vendor_products(id,vendor_id,name,sku,slug,category_id,available_quantity,vendor_price,primary_image_path)
values(pg_temp.dataset_id(30),pg_temp.dataset_id(10),'Dataset Jacket','UNIT-051','unit-051',pg_temp.dataset_id(21),6,125,null),
  (pg_temp.dataset_id(31),pg_temp.dataset_id(11),'Missing Originals','MISSING-051','missing-051',null,0,45,'old-primary.png');
insert into public.vendor_product_variants(id,product_id,sku,attribute_values,available_quantity,is_active)
values(pg_temp.dataset_id(35),pg_temp.dataset_id(30),'UNIT-051-L','{"size":"L","color":"Black"}',4,true);

insert into storage.buckets(id,name,public) values('isolated-051-docs','isolated-051-docs',false);
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('isolated-051-media','isolated-051-media',false,10485760,
  array['image/jpeg','image/png','image/webp','image/avif','video/mp4','video/webm']);
set local role authenticated;
set local "request.jwt.claims" = '{"sub":"a5100000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select public.admin_set_vendor_storage('isolated-051-docs','isolated-051-media');
set local "request.jwt.claims" = '{"sub":"a5100000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
insert into storage.objects(bucket_id,name,metadata)
select case when f.name='registration.pdf' then 'isolated-051-docs' else 'isolated-051-media' end,pg_temp.dataset_id(2)::text||'/'||f.name,f.metadata
from (values ('registration.pdf','{"mimetype":"application/pdf"}'::jsonb),
  ('front.png','{"mimetype":"image/png","width":400,"height":600,"size":1928}'::jsonb),
  ('back.png','{"mimetype":"image/png","size":2248}'::jsonb)) f(name,metadata);
reset role;
insert into public.vendor_documents(id,vendor_id,document_type,storage_path)
values(pg_temp.dataset_id(40),pg_temp.dataset_id(10),'registration_051',pg_temp.dataset_id(2)::text||'/registration.pdf');
set local role authenticated;
insert into public.vendor_product_media(id,product_id,storage_path,media_type,is_primary,display_order)
select pg_temp.dataset_id(f.id),pg_temp.dataset_id(30),pg_temp.dataset_id(2)::text||'/'||f.name,'image',f.id=41,f.id-41
from (values (41,'front.png'),(42,'back.png'),(43,'absent.png')) f(id,name);

-- Create a complete approved source using the real Phase 1 review path.
insert into storage.objects(bucket_id,name,metadata)
values('isolated-051-media',pg_temp.dataset_id(2)::text||'/absent.png','{"mimetype":"image/png"}');
set local "request.jwt.claims" = '{"sub":"a5100000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select public.admin_review_vendor_evidence_dated(pg_temp.dataset_id(10),pg_temp.dataset_id(40),'verify_document',null,null);
select public.admin_review_vendor_evidence_dated(pg_temp.dataset_id(10),pg_temp.dataset_id(21),'approve_category',null,null);
set local "request.jwt.claims" = '{"sub":"a5100000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
update public.vendor_products set approval_status='submitted' where id=pg_temp.dataset_id(30);
set local "request.jwt.claims" = '{"sub":"a5100000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select public.admin_review_vendor_dataset(pg_temp.dataset_id(30),'start','',array[]::text[],
  (public.admin_vendor_dataset_detail(pg_temp.dataset_id(30))#>>'{product,updated_at}')::timestamptz);
select public.admin_review_vendor_dataset(pg_temp.dataset_id(30),'approve','Verified originals and supply data',array[]::text[],
  (public.admin_vendor_dataset_detail(pg_temp.dataset_id(30))#>>'{product,updated_at}')::timestamptz);

reset role;
insert into public.vendor_addresses(vendor_id,address_type,address_line1,city,country,postal_code)
select pg_temp.dataset_id(11),kind,'Fixture road','Mysuru','IN','570001' from unnest(array['registered','pickup','return']) kind;
insert into public.vendor_bank_accounts(vendor_id,account_holder_name,bank_name,encrypted_account_number)
values(pg_temp.dataset_id(11),'Other Supplier','Fixture Bank','isolated-fixture');
insert into public.vendor_agreements(vendor_id,accepted_by,agreement_version)
values(pg_temp.dataset_id(11),pg_temp.dataset_id(3),'051-fixture');
insert into storage.objects(bucket_id,name,metadata)
values('isolated-051-docs',pg_temp.dataset_id(11)::text||'/registered.pdf','{"mimetype":"application/pdf"}');
insert into public.vendor_documents(vendor_id,document_type,storage_path,status,reviewed_at,reviewed_by)
values(pg_temp.dataset_id(11),'registration_051',pg_temp.dataset_id(11)::text||'/registered.pdf','verified',now(),pg_temp.dataset_id(1));
insert into public.vendor_categories(vendor_id,category_id) values(pg_temp.dataset_id(11),pg_temp.dataset_id(21));
update public.vendor_categories set approved_by=pg_temp.dataset_id(1),approved_at=now() where vendor_id=pg_temp.dataset_id(11);

insert into public.products(id,category_id,name,slug,status)
select pg_temp.dataset_id(n),pg_temp.dataset_id(21),'Curated fixture '||n,'curated-source-'||n,'draft'
from generate_series(50,53) n;
insert into public.product_variants(id,product_id,sku,title,selling_price_paise)
select pg_temp.dataset_id(n+10),pg_temp.dataset_id(n),'CATALOGUE-051-'||n,'Default',20000
from generate_series(50,53) n;

create temp table negotiations (key text primary key,value jsonb not null);
grant all on negotiations to authenticated;
create function pg_temp.offer(price integer default 12345, two boolean default false, specific boolean default false)
returns jsonb language sql as $$
 select jsonb_build_object('subject','Linen supply','quote_date',(now() at time zone 'Asia/Kolkata')::date,
   'valid_until',current_date+7,'terms','Packing included','tax_terms','Tax treatment to be confirmed',
   'shared_notes','Catalogue supply only','lines',jsonb_build_array(jsonb_build_object(
     'kind','catalogue','product_id',pg_temp.dataset_id(50),'unit_price_paise',price,'reference_quantity',2,
     'preparation_days',4,'variant_id',case when specific then pg_temp.dataset_id(60) end))
     ||case when two then jsonb_build_array(jsonb_build_object('kind','dataset','product_id',pg_temp.dataset_id(30),
       'unit_price_paise',2500,'preparation_days',3)) else '[]'::jsonb end)
$$;
create function pg_temp.key(target text) returns uuid language sql as $$
 select (value->>'id')::uuid from negotiations where key=target
$$;
create function pg_temp.act(target text, side text, operation text, request integer, body jsonb default '{}')
returns jsonb language plpgsql as $$
declare q jsonb;
begin
  q:=public.commercial_quote_detail(pg_temp.key(target),side,pg_temp.dataset_id(10));
  return public.commercial_quote_command((q->>'id')::uuid,pg_temp.dataset_id(10),side,operation,(q->>'revision')::integer,
    coalesce(q->>'accepted_version',q->>'latest_version')::uuid,pg_temp.dataset_id(request),body);
end
$$;
set local role authenticated;
select public.admin_save_catalog_assignments(pg_temp.dataset_id(10),jsonb_build_array(jsonb_build_object(
  'product_id',pg_temp.dataset_id(50),'supply_price_paise',10000,'preparation_days',2)));
insert into negotiations select 'old_assignment',jsonb_build_object('id',id) from public.catalog_vendor_assignments
  where product_id=pg_temp.dataset_id(50) and ended_at is null;
insert into negotiations values('admin',public.commercial_quote_command(null,pg_temp.dataset_id(10),'admin','save_draft',0,null,
  pg_temp.dataset_id(100),pg_temp.offer(12345,true)||'{"internal_note":"Internal negotiation ceiling"}'));

set local "request.jwt.claims" = '{"sub":"a5100000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
select pg_temp.deny_dataset($$select public.commercial_quote_detail(pg_temp.key('admin'),'vendor',pg_temp.dataset_id(10))$$,'42501');
select pg_temp.check_dataset((public.commercial_quote_list('vendor',pg_temp.dataset_id(10))->>'count')::int=0
  and not exists(select from public.vendor_notifications where destination='/commercial-quotations/'||pg_temp.key('admin')),
  'Unsent Admin draft is private and produces no Vendor notification');

set local "request.jwt.claims" = '{"sub":"a5100000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
insert into negotiations values('admin_sent',pg_temp.act('admin','admin','send',101,
  pg_temp.offer(12345,true)||'{"internal_note":"Internal negotiation ceiling"}'));
select pg_temp.deny_dataset($$select pg_temp.act('admin','admin','accept',102)$$,'42501');

set local "request.jwt.claims" = '{"sub":"a5100000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
select pg_temp.check_dataset(not (public.commercial_quote_detail(pg_temp.key('admin'),'vendor',pg_temp.dataset_id(10))::text like '%Internal negotiation ceiling%')
  and public.commercial_quote_detail(pg_temp.key('admin'),'vendor',pg_temp.dataset_id(10))#>>'{versions,0,total_paise}'='27190'
  and public.commercial_quote_detail(pg_temp.key('admin'),'vendor',pg_temp.dataset_id(10))#>>'{versions,0,lines,1,reference_quantity}'='1',
  'Vendor sees exact indicative paise and default reference count without Admin notes');
insert into negotiations values('counter',pg_temp.act('admin','vendor','send',103,pg_temp.offer(12999,true)));
select pg_temp.check_dataset(public.commercial_quote_command(pg_temp.key('admin'),pg_temp.dataset_id(10),'vendor','send',2,
  (select (value->>'version_id')::uuid from negotiations where key='admin_sent'),pg_temp.dataset_id(103),pg_temp.offer(12999,true))
  =(select value from negotiations where key='counter'),'Exact retry returns the same counteroffer response');
insert into negotiations values('vendor',public.commercial_quote_command(null,pg_temp.dataset_id(10),'vendor','send',0,null,
  pg_temp.dataset_id(104),pg_temp.offer(14399)));
insert into negotiations values('variant',public.commercial_quote_command(null,pg_temp.dataset_id(10),'vendor','send',0,null,
  pg_temp.dataset_id(115),pg_temp.offer(14399,false,true)));
select pg_temp.deny_dataset($$select public.commercial_quote_command(null,pg_temp.dataset_id(11),'vendor','send',0,null,
  pg_temp.dataset_id(105),pg_temp.offer())$$,'42501');

set local "request.jwt.claims" = '{"sub":"a5100000-0000-4000-8000-000000000003","role":"authenticated","aal":"aal1"}';
select pg_temp.deny_dataset($$select public.commercial_quote_detail(pg_temp.key('admin'),'vendor',pg_temp.dataset_id(11))$$,'42501');
select pg_temp.deny_dataset($$select * from public.commercial_quote_internal_notes$$,'42501');

set local "request.jwt.claims" = '{"sub":"a5100000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal1"}';
select pg_temp.deny_dataset($$select public.commercial_quote_list('admin')$$,'42501');
set local "request.jwt.claims" = '{"sub":"a5100000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select pg_temp.deny_dataset($$select public.commercial_quote_command(pg_temp.key('admin'),pg_temp.dataset_id(10),'admin','accept',3,
  (select (value->>'version_id')::uuid from negotiations where key='admin_sent'),pg_temp.dataset_id(106),'{}')$$,'40001');
select pg_temp.act('admin','admin','request_revision',107,'{"reason":"Please clarify preparation timing."}');
select pg_temp.deny_dataset($$select pg_temp.act('admin','admin','accept',109)$$,'42501');
select pg_temp.act('vendor','admin','reject',110,'{"reason":"Availability timing does not meet the requested terms."}');
select pg_temp.act('variant','admin','accept',116);
select pg_temp.deny_dataset($$select pg_temp.act('variant','admin','apply',117,jsonb_build_object(
  'line_id',public.commercial_quote_detail(pg_temp.key('variant'),'admin')#>>'{versions,0,lines,0,id}',
  'product_id',pg_temp.dataset_id(50),'expected_assignment_id',pg_temp.key('old_assignment')))$$,'P0001');

set local "request.jwt.claims" = '{"sub":"a5100000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
select pg_temp.act('admin','vendor','send',108,pg_temp.offer(12880,true));
insert into negotiations values('withdraw',public.commercial_quote_command(null,pg_temp.dataset_id(10),'vendor','send',0,null,
  pg_temp.dataset_id(111),pg_temp.offer()));
select pg_temp.act('withdraw','vendor','withdraw',112,'{"reason":"Offer replaced by a new quotation."}');
insert into negotiations values('expired',public.commercial_quote_command(null,pg_temp.dataset_id(10),'vendor','send',0,null,
  pg_temp.dataset_id(113),pg_temp.offer()));
reset role;
-- Advance the fixture's effective expiry without waiting for the calendar to change.
update public.commercial_quote_versions set valid_until=current_date-2 where quote_id=pg_temp.key('expired');
set local role authenticated;
set local "request.jwt.claims" = '{"sub":"a5100000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
select pg_temp.check_dataset(public.commercial_quote_detail(pg_temp.key('expired'),'admin')->>'state'='expired','Expiry is read consistently');
select pg_temp.deny_dataset($$select pg_temp.act('expired','admin','accept',114)$$,'42501');
select pg_temp.act('admin','admin','accept',120);

reset role;
select pg_temp.check_dataset(not exists(select from public.orders) and not exists(select from public.vendor_orders)
  and not exists(select from public.vendor_transactions) and not exists(select from public.inventory where quantity_on_hand>0)
  and not exists(select from public.commercial_quote_applications),
  'Acceptance creates no order, inventory addition, earnings or assignment application');
select pg_temp.check_dataset((select count(*) from public.commercial_quote_versions where quote_id=pg_temp.key('admin') and sent_at is not null)=3
  and (select min(l.unit_price_paise) from public.commercial_quote_lines l join public.commercial_quote_versions v on v.id=l.version_id
    where v.quote_id=pg_temp.key('admin') and v.number=1)=2500
  and (select count(*) from public.commercial_quote_events where quote_id=pg_temp.key('admin') and action='counteroffer')=1,
  'Three immutable sent versions and one counteroffer event despite retry');
select pg_temp.check_dataset(exists(select from public.notifications where data->>'url'='/admin/vendors/quotations/'||pg_temp.key('admin')
    and type='commercial_quote.counteroffer')
  and exists(select from public.vendor_notifications where destination='/commercial-quotations/'||pg_temp.key('admin')
    and title='Commercial quotation accepted'),'Negotiation uses both inboxes and exact destinations');

-- A real customer checkout after acceptance and before assignment application keeps its supply snapshot.
insert into public.website_settings(key,value) values('cod_eligible','true') on conflict(key) do update set value=excluded.value;
insert into public.shipping_methods(code,name,charge_paise,is_active) values('phase-051','Fixture delivery',0,true);
update public.products set status='published',published_at=now() where id=pg_temp.dataset_id(50);
insert into public.carts(id,user_id) values(pg_temp.dataset_id(70),pg_temp.dataset_id(4));
insert into public.cart_items(cart_id,variant_id,quantity) values(pg_temp.dataset_id(70),pg_temp.dataset_id(60),2);
set local role authenticated;
set local "request.jwt.claims" = '{"sub":"a5100000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
select pg_temp.deny_dataset($$select public.propose_catalog_supply_price(pg_temp.key('old_assignment'),13500)$$,'P0001');
insert into negotiations values('stale_assignment',public.commercial_quote_command(null,pg_temp.dataset_id(10),'vendor','send',0,null,
  pg_temp.dataset_id(125),pg_temp.offer(13210)));
select public.confirm_catalog_assignment(pg_temp.key('old_assignment'),jsonb_build_array(jsonb_build_object('variant_id',pg_temp.dataset_id(60),'available',5)));
set local "request.jwt.claims" = '{"sub":"a5100000-0000-4000-8000-000000000004","role":"authenticated","aal":"aal1"}';
insert into negotiations values('order',jsonb_build_object('id',public.create_order(
  '{"recipient_name":"Fixture","line1":"Fixture","city":"Fixture","state":"Fixture","postal_code":"570001","country_code":"IN"}',
  'phase3-order-fixture',p_delivery_method=>'phase-051')));
set local "request.jwt.claims" = '{"sub":"a5100000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
insert into negotiations values('application_input',jsonb_build_object(
  'line_id',public.commercial_quote_detail(pg_temp.key('admin'),'admin')#>>'{versions,0,lines,0,id}',
  'product_id',pg_temp.dataset_id(50),'expected_assignment_id',pg_temp.key('old_assignment')));
select pg_temp.deny_dataset($$select pg_temp.act('admin','admin','apply',121,
  (select value||jsonb_build_object('product_id',pg_temp.dataset_id(51)) from negotiations where key='application_input'))$$,'P0001');
select pg_temp.deny_dataset($$select pg_temp.act('admin','admin','apply',124,jsonb_build_object(
  'line_id',public.commercial_quote_detail(pg_temp.key('admin'),'admin')#>>'{versions,0,lines,1,id}',
  'product_id',pg_temp.dataset_id(51),'expected_assignment_id',null))$$,'P0001');
insert into negotiations values('applied',pg_temp.act('admin','admin','apply',122,(select value from negotiations where key='application_input')));
select pg_temp.deny_dataset($$select pg_temp.act('stale_assignment','admin','accept',126)$$,'40001');
select pg_temp.deny_dataset($$select pg_temp.act('admin','admin','apply',123,(select value from negotiations where key='application_input'))$$,'P0001');
select pg_temp.check_dataset(exists(select from public.catalog_vendor_assignments
  where id=(select (value->>'assignment_id')::uuid from negotiations where key='applied') and supply_price_paise=12880 and confirmed_at is null),
  'Explicit application creates the correct assignment version pending confirmation');
reset role;
select pg_temp.check_dataset(exists(select from public.vendor_order_items i join public.vendor_orders o on o.id=i.vendor_order_id
  where o.catalog_order_id=pg_temp.key('order') and i.catalog_assignment_id=pg_temp.key('old_assignment') and i.supply_price_paise=10000)
  and exists(select from public.inventory where variant_id=pg_temp.dataset_id(60) and quantity_reserved=2 and quantity_on_hand=2),
  'Applying new terms preserves the confirmed order snapshot and existing reservations');
set local role authenticated;
set local "request.jwt.claims" = '{"sub":"a5100000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
select pg_temp.deny_dataset($$select public.propose_catalog_supply_price(
  (select (value->>'assignment_id')::uuid from negotiations where key='applied'),13500)$$,'P0001');
reset role;
update public.vendors set status='suspended' where id=pg_temp.dataset_id(11);
set local role authenticated;
set local "request.jwt.claims" = '{"sub":"a5100000-0000-4000-8000-000000000003","role":"authenticated","aal":"aal1"}';
select pg_temp.deny_dataset($$select public.commercial_quote_list('vendor',pg_temp.dataset_id(11))$$,'42501');
\if :{?commercial_race}
set local "request.jwt.claims"='{"sub":"a5100000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
insert into negotiations values('race',public.commercial_quote_command(null,pg_temp.dataset_id(10),'admin','send',0,null,
  pg_temp.dataset_id(140),pg_temp.offer()));
reset role;
commit;
create extension if not exists dblink with schema extensions;
set search_path=public,extensions;
select dblink_connect('acceptor',format('host=%L port=%L dbname=%L user=%L', :'HOST', :'PORT', :'DBNAME', :'USER'));
select dblink_connect('counter',format('host=%L port=%L dbname=%L user=%L', :'HOST', :'PORT', :'DBNAME', :'USER'));
do $$
declare acceptor_pid integer; counter_pid integer; race_quote uuid:=pg_temp.key('race');
  version uuid:=(select (value->>'version_id')::uuid from negotiations where key='race');
  expiry timestamptz; cmd text;
begin
  perform dblink_exec('acceptor',$sql$begin; set local role authenticated; set local statement_timeout='15s';
    set local request.jwt.claims='{"sub":"a5100000-0000-4000-8000-000000000002","aal":"aal1"}'$sql$);
  perform dblink_exec('counter',$sql$begin; set local role authenticated; set local statement_timeout='15s';
    set local request.jwt.claims='{"sub":"a5100000-0000-4000-8000-000000000002","aal":"aal1"}'$sql$);
  select pid into acceptor_pid from dblink('acceptor','select pg_backend_pid()') t(pid integer);
  select pid into counter_pid from dblink('counter','select pg_backend_pid()') t(pid integer);
  cmd:=format('select public.commercial_quote_command(%L,%L,%L,%L,1,%L,%L,%L)',
    race_quote,pg_temp.dataset_id(10),'vendor','accept',version,pg_temp.dataset_id(141),'{}');
  perform * from dblink('acceptor',cmd) t(result jsonb);
  if dblink_send_query('counter',format('select public.commercial_quote_command(%L,%L,%L,%L,1,%L,%L,%L)',
    race_quote,pg_temp.dataset_id(10),'vendor','send',version,pg_temp.dataset_id(142),pg_temp.offer(14210)))<>1 then
    raise exception 'Could not start competing counteroffer';
  end if;
  expiry:=clock_timestamp()+interval '5 seconds';
  while not acceptor_pid=any(pg_blocking_pids(counter_pid)) loop
    if clock_timestamp()>expiry then raise exception 'Counteroffer did not wait on acceptance'; end if;
    perform pg_sleep(0.02);
  end loop;
  perform dblink_exec('acceptor','commit');
  begin
    perform * from dblink_get_result('counter') t(result jsonb);
    raise exception 'Expected a stale counteroffer conflict';
  exception when serialization_failure then null;
  end;
  perform * from dblink_get_result('counter') t(result jsonb);
  perform dblink_exec('counter','rollback');
  perform pg_temp.check_dataset((select state='accepted' and accepted_version=version from public.commercial_quotes where id=race_quote)
    and (select count(*) from public.commercial_quote_versions where quote_id=race_quote)=1,
    'Acceptance serialized with competing counteroffer');
  raise notice 'ok - concurrent counteroffer waited and failed stale after acceptance';
end
$$;
select dblink_disconnect('acceptor');
select dblink_disconnect('counter');
\else
rollback;
\endif
