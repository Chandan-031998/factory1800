begin;
set local search_path = public, extensions;

create function pg_temp.security_id(n integer) returns uuid language sql immutable as $$
  select ('c8000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid
$$;
create function pg_temp.security_check(passes boolean, description text) returns void language plpgsql as $$
begin
  if passes is distinct from true then raise exception 'Security assertion failed: %',description; end if;
  raise notice 'ok - %',description;
end
$$;
create function pg_temp.security_deny(statement text, expected text default '42501') returns void language plpgsql as $$
begin
  execute statement;
  raise exception 'Expected denial %, but statement succeeded',expected;
exception when others then
  if sqlstate<>expected then raise; end if;
end
$$;
create function pg_temp.security_claim(n integer, assurance text default 'aal1') returns text language sql as $$
  select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.security_id(n),'role','authenticated','aal',assurance)::text,true)
$$;

insert into auth.users(id,email,raw_app_meta_data,raw_user_meta_data)
select pg_temp.security_id(n),'phase8c-'||n||'@example.test','{}','{}' from generate_series(1,10) n;
insert into public.user_roles(user_id,role_id)
select pg_temp.security_id(n),r.id from public.roles r cross join (values (1),(8)) accounts(n) where r.code='admin'
on conflict do nothing;
insert into public.vendors(id,created_by_user_id,business_name,store_name,status)
select pg_temp.security_id(10+n),pg_temp.security_id(n),'Fixture business '||n,'Fixture shop '||n,state
from (values(1,'approved'),(2,'approved'),(3,'pending_verification'),(4,'rejected'),(5,'suspended')) f(n,state);
insert into public.vendor_users(vendor_id,user_id,role)
select pg_temp.security_id(10+n),pg_temp.security_id(n),'owner' from generate_series(1,5) n;
insert into public.vendor_users(vendor_id,user_id,role) values(pg_temp.security_id(11),pg_temp.security_id(10),'member');

select pg_temp.security_claim(6);
insert into public.orders(id,user_id,idempotency_key,subtotal_paise,total_paise,shipping_address,status)
values(pg_temp.security_id(30),pg_temp.security_id(6),'phase8c-customer-order',12000,12000,
  '{"recipient_name":"Synthetic Buyer","line1":"Synthetic Buyer Address"}','confirmed');
set local "request.jwt.claims" = '{}';
insert into public.vendor_orders(id,vendor_id,source_order_reference,order_number,customer_name,customer_phone,
  customer_address,customer_instructions,vendor_invoice_path,vendor_earnings,catalog_order_id)
select pg_temp.security_id(40+n),pg_temp.security_id(10+n),'source-'||n,'PH8C-FUL-'||n,
  'Synthetic Buyer','0000000000','{"line1":"Synthetic Address"}','Synthetic delivery note',
  'fixture/legacy-private.pdf',120,case when n=1 then pg_temp.security_id(30) end
from generate_series(1,5) n;
insert into public.vendor_order_items(id,vendor_order_id,source_order_item_reference,product_name,variant_description,
  quantity,unit_price,vendor_earnings,supply_price_paise)
values(pg_temp.security_id(51),pg_temp.security_id(41),'fixture-line','Silk','Blue',2,60,120,6000);
insert into public.vendor_order_status_history(vendor_order_id,to_status,note,changed_by)
values(pg_temp.security_id(41),'new','Internal note',pg_temp.security_id(8));
insert into public.vendor_shipments(id,vendor_order_id,fulfilment_type,status,pickup_scheduled_at,inspection_details,package_details)
values(pg_temp.security_id(61),pg_temp.security_id(41),'factory1800','pickup_requested',now()+interval '1 day',
  '{"inspected_by":"internal-id"}','Internal instructions');
insert into public.vendor_return_cases(id,vendor_id,vendor_order_item_id,reason,evidence_paths)
values(pg_temp.security_id(62),pg_temp.security_id(11),pg_temp.security_id(51),'Advisory reason','["fixture/private.png"]');

insert into public.vendor_bank_accounts(id,vendor_id,account_holder_name,bank_name,encrypted_account_number,masked_account_number,
  verification_document_path,status)
values(pg_temp.security_id(63),pg_temp.security_id(11),'Account Owner','Fixture Bank','legacy-opaque-test-value','987654321234',
  pg_temp.security_id(11)::text||'/bank.jpg','verified');

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('phase8c-docs','phase8c-docs',false,10485760,array['application/pdf','image/jpeg']);
insert into public.website_settings(key,value) values('vendor_document_bucket','"phase8c-docs"')
on conflict(key) do update set value=excluded.value;
insert into storage.objects(bucket_id,name,metadata)
select 'phase8c-docs',pg_temp.security_id(10+n)::text||'/identity.pdf','{"mimetype":"application/pdf","size":300}'
from generate_series(1,5) n;
insert into storage.objects(bucket_id,name,metadata)
values('phase8c-docs',pg_temp.security_id(11)::text||'/bank.jpg','{"mimetype":"image/jpeg","size":320}');
insert into public.vendor_documents(id,vendor_id,document_type,storage_path,status)
select pg_temp.security_id(70+n),pg_temp.security_id(10+n),'identity',
  pg_temp.security_id(10+n)::text||'/identity.pdf','pending' from generate_series(1,5) n;

select pg_temp.security_check(to_regclass('storage.objects') is not null,'synthetic private evidence fixtures are available');
set local role anon;
select pg_temp.security_deny($$select customer_phone from public.vendor_orders$$);
select pg_temp.security_deny($$select * from public.vendor_fulfilment_list()$$);
select pg_temp.security_deny($$select * from public.vendor_bank_accounts_status(null)$$);
select pg_temp.security_deny($$select * from public.vendor_verification_document_signing_location(null,null,'aal2','admin')$$);
select pg_temp.security_check(true,'anonymous table and command access denied');

set local role authenticated;
select pg_temp.security_claim(1);
select pg_temp.security_check((select count(*)=1 from public.vendor_fulfilment_list())
  and exists(select from public.vendor_fulfilment_list(pg_temp.security_id(41)) f
    where f.order_number='PH8C-FUL-1' and f.items#>>'{0,supply_price_paise}'='6000'
      and f.items#>>'{0,variant_description}'='Blue' and f.items#>>'{0,quantity}'='2'
      and f.pickups#>>'{0,status}'='pickup_requested' and f.history#>>'{0,to_status}'='new'
      and not (f.pickups->0 ? 'inspection_details') and not (f.history->0 ? 'note')),
  'approved Vendor A reads its own fulfilment, supply snapshots and pickup milestones');
select pg_temp.security_check(not exists(select from public.vendor_fulfilment_list(pg_temp.security_id(42)))
  and not exists(select from public.vendor_orders where id=pg_temp.security_id(42)),
  'Vendor A cannot see Vendor B through the projection or direct filters');
select pg_temp.security_deny($$select customer_name,customer_phone,customer_address,customer_instructions from public.vendor_orders$$);
select pg_temp.security_deny($$select vendor_invoice_path from public.vendor_orders$$);
select pg_temp.security_deny($$select inspection_details,package_details,tracking_url from public.vendor_shipments$$);
select pg_temp.security_deny($$select evidence_paths from public.vendor_return_cases$$);
select pg_temp.security_deny($$select encrypted_account_number,verification_document_path from public.vendor_bank_accounts$$);
select pg_temp.security_deny($$select storage_path from public.vendor_documents$$);
select pg_temp.security_deny($$select public.vendor_document_location(pg_temp.security_id(11),pg_temp.security_id(71))$$);
select pg_temp.security_deny($$select * from public.vendor_verification_document_signing_location(pg_temp.security_id(72),pg_temp.security_id(2),'aal2','vendor')$$);
select pg_temp.security_deny($$update public.vendor_orders set status='delivered' where id=pg_temp.security_id(41)$$);
select pg_temp.security_deny($$update public.vendor_bank_accounts set status='verified' where id=pg_temp.security_id(63)$$);
select pg_temp.security_deny($$update public.vendor_documents set status='verified' where id=pg_temp.security_id(71)$$);
select pg_temp.security_deny($$update public.vendor_users set role='owner' where user_id=pg_temp.security_id(10)$$);
select pg_temp.security_deny($$update public.vendors set status='approved' where id=pg_temp.security_id(15)$$);
select pg_temp.security_check(not exists(select from storage.objects where bucket_id='phase8c-docs'
    and name in (pg_temp.security_id(11)::text||'/identity.pdf',pg_temp.security_id(11)::text||'/bank.jpg')),
  'registered verification and bank evidence cannot be selected directly even in the owning tenant');
select pg_temp.security_check(exists(select from public.vendor_bank_accounts_status(pg_temp.security_id(11)) b
  where b.masked_account_number='••••1234' and b.status='verified'
    and not (to_jsonb(b) ?| array['encrypted_account_number','verification_document_path','account_holder_name','ifsc_code'])),
  'existing bank display projects status and truncates a malformed legacy full mask');
select pg_temp.security_deny($$select * from public.vendor_bank_accounts_status(pg_temp.security_id(12))$$);
select pg_temp.security_check(not exists (
    select from (values
      ('vendor_orders','customer_name'),('vendor_orders','customer_phone'),('vendor_orders','customer_address'),
      ('vendor_orders','customer_instructions'),('vendor_orders','vendor_invoice_path'),
      ('vendor_orders','catalog_order_id'),('vendor_bank_accounts','encrypted_account_number'),
      ('vendor_bank_accounts','verification_document_path'),('vendor_documents','storage_path'),
      ('vendor_shipments','inspection_details'),('vendor_shipments','package_details'),
      ('vendor_return_cases','evidence_paths'),('vendor_order_status_history','note')
    ) sensitive(relation,name)
    where has_column_privilege('authenticated','public.'||sensitive.relation,sensitive.name,'SELECT')
  ), 'each sensitive column independently lacks effective browser SELECT privilege');

select pg_temp.security_claim(2);
select pg_temp.security_check((select count(*)=1 from public.vendor_fulfilment_list())
  and exists(select from public.vendor_fulfilment_list(pg_temp.security_id(42)))
  and not exists(select from public.vendor_fulfilment_list(pg_temp.security_id(41))),
  'approved Vendor B sees only its own fulfilment');
select pg_temp.security_deny($$select * from public.vendor_save_bank_account(pg_temp.security_id(11),null,null,'Name','Bank','1234567890')$$);

do $$
declare
  persona integer;
  state text;
begin
  for persona,state in select * from (values(3,'pending_verification'),(4,'rejected'),(5,'suspended')) f loop
    perform pg_temp.security_claim(persona);
    perform pg_temp.security_deny('select * from public.vendor_fulfilment_list()');
    perform pg_temp.security_check(not exists(select from public.vendor_orders where vendor_id=pg_temp.security_id(10+persona)),
      state||' has no operational table access');
    perform pg_temp.security_check(public.vendor_onboarding_status(pg_temp.security_id(10+persona))->>'status'=state
      and jsonb_array_length(public.vendor_documents_status(pg_temp.security_id(10+persona)))=1,
      state||' retains own onboarding and evidence status');
    perform public.vendor_support_command(null,pg_temp.security_id(10+persona),'vendor','create',0,pg_temp.security_id(90+persona),
      '{"category":"general_enquiry","subject":"Synthetic support request","description":"Please review our test account"}');
    perform pg_temp.security_check((public.vendor_support_list('vendor',pg_temp.security_id(10+persona))->>'count')::integer=1,
      state||' can create and list owned support');
  end loop;
end
$$;

select pg_temp.security_claim(5);
select pg_temp.security_deny($$select * from public.vendor_save_bank_account(pg_temp.security_id(15),null,null,'Name','Bank','1234567890')$$);
select pg_temp.security_claim(10);
select pg_temp.security_deny($$select * from public.vendor_save_bank_account(pg_temp.security_id(11),null,null,'Name','Bank','1234567890')$$);

select pg_temp.security_claim(6);
select pg_temp.security_check(exists(select from public.orders where id=pg_temp.security_id(30)
  and shipping_address->>'recipient_name'='Synthetic Buyer'),'customer can read their own delivery information');
select pg_temp.security_deny($$select * from public.vendor_fulfilment_list(pg_temp.security_id(41))$$);
select pg_temp.security_claim(7);
select pg_temp.security_check(not exists(select from public.orders where id=pg_temp.security_id(30)),'another customer cannot read the order');

select pg_temp.security_claim(9);
insert into public.vendors(id,business_name,store_name,status)
values(pg_temp.security_id(19),'New fixture business','New fixture shop','draft');
insert into public.vendor_users(vendor_id,user_id,role)
values(pg_temp.security_id(19),pg_temp.security_id(9),'owner');
update public.vendors set onboarding_step=2 where id=pg_temp.security_id(19);
select pg_temp.security_check(public.vendor_onboarding_status(pg_temp.security_id(19))->>'onboarding_step'='2',
  'new applicant can create its own draft, bootstrap owner membership and edit onboarding progress');
select pg_temp.security_deny($$insert into public.vendor_users(vendor_id,user_id,role)
  values(pg_temp.security_id(12),pg_temp.security_id(9),'owner')$$);
select pg_temp.security_deny($$insert into public.vendors(business_name,store_name,status)
  values('Unauthorized','Unauthorized','approved')$$);

select pg_temp.security_claim(8);
select pg_temp.security_deny($$select public.admin_vendor_order_detail(pg_temp.security_id(41))$$);
select pg_temp.security_deny($$select public.catalog_settlement_proof(pg_temp.security_id(41))$$);
select pg_temp.security_claim(8,'aal2');
select pg_temp.security_check(public.admin_vendor_order_detail(pg_temp.security_id(41))#>>'{order,order_number}'='PH8C-FUL-1'
  and (public.admin_vendor_profile(pg_temp.security_id(11))#>>'{bank_accounts,0,account_on_file}')::boolean,
  'AAL2 Admin can read authorized work detail and the existing bank attestation projection');
select pg_temp.security_deny($$select customer_phone from public.vendor_orders$$);
select pg_temp.security_deny($$select public.admin_vendor_document_location(pg_temp.security_id(71))$$);

reset role;
set local role service_role;
select pg_temp.security_check(exists(select from public.vendor_verification_document_signing_location(
  pg_temp.security_id(71),pg_temp.security_id(8),'aal2','admin') l where l.mime_type='application/pdf')
  and exists(select from public.vendor_verification_document_signing_location(
    pg_temp.security_id(75),pg_temp.security_id(5),'aal1','vendor')),
  'the service can resolve independent MFA Admin and eligible owning Seller verification evidence');
select pg_temp.security_check(not exists(select from public.vendor_verification_document_signing_location(
  pg_temp.security_id(71),pg_temp.security_id(8),'aal1','admin'))
  and not exists(select from public.vendor_verification_document_signing_location(
    pg_temp.security_id(71),pg_temp.security_id(1),'aal2','admin'))
  and not exists(select from public.vendor_verification_document_signing_location(
    pg_temp.security_id(71),pg_temp.security_id(2),'aal1','vendor')),
  'the service denies AAL1 Admin, self-review, and cross-Vendor evidence');

reset role;
-- The disposable PostgreSQL fixture can supply the Vault API locally if the
-- extension is absent. This never creates a secret outside this transaction.
do $$
begin
  if to_regclass('vault.decrypted_secrets') is null then
    execute 'create schema if not exists vault';
    execute 'create table vault.decrypted_secrets(name text primary key,decrypted_secret text)';
    execute 'insert into vault.decrypted_secrets values ($1,$2)'
      using 'vendor_bank_encryption_v1','synthetic-only-key-00000000000000000000';
  elsif not exists(select from vault.decrypted_secrets where name='vendor_bank_encryption_v1') then
    perform vault.create_secret('synthetic-only-key-00000000000000000000','vendor_bank_encryption_v1');
  end if;
end
$$;

set local role authenticated;
select pg_temp.security_claim(1);
select pg_temp.security_check((select b.status='pending' and b.masked_account_number='••••6789'
  from public.vendor_save_bank_account(pg_temp.security_id(11),pg_temp.security_id(63),
    (select revision from public.vendor_bank_accounts_status(pg_temp.security_id(11))),
    'Fixture Owner','Fixture Replacement Bank','123456789','TEST0123456','Fixture Branch') b),
  'owner can replace bank details through the encrypted write-only path and reset verification');
select pg_temp.security_check(not exists(select from storage.objects where bucket_id='phase8c-docs'
    and name=pg_temp.security_id(11)::text||'/bank.jpg'),
  'replacing a bank account does not re-expose its prior evidence through Storage');
select pg_temp.security_deny($$select storage_path from public.vendor_bank_verification_history$$);
select pg_temp.security_deny($$select * from public.vendor_save_bank_account(pg_temp.security_id(11),pg_temp.security_id(63),
  pg_temp.security_id(999),'Fixture Owner','Fixture Bank','123456789')$$,'40001');
select pg_temp.security_claim(9);
select pg_temp.security_check((select b.status='pending' and b.account_on_file
  from public.vendor_save_bank_account(pg_temp.security_id(19),null,null,'Draft Owner','Fixture Bank','987654321') b),
  'draft owner can submit initial bank details');
select pg_temp.security_deny($$select * from public.vendor_save_bank_account(pg_temp.security_id(19),null,null,
  'Draft Owner','Fixture Bank','987654321')$$,'40001');
reset role;
select pg_temp.security_check((select b.encrypted_account_number like 'pgp-v1:%' and b.verification_document_path is null
  and extensions.pgp_sym_decrypt(decode(substring(b.encrypted_account_number from 8),'base64'),s.decrypted_secret)='123456789'
  from public.vendor_bank_accounts b cross join vault.decrypted_secrets s
  where b.id=pg_temp.security_id(63) and s.name='vendor_bank_encryption_v1'),
  'persistence contains ciphertext and clears the previous bank document binding');
select pg_temp.security_check(public.vendor_product_media_bucket_for_object(pg_temp.security_id(11)::text||'/bank.jpg') is null,
  'superseded bank evidence is also excluded from legacy product-media lookup');
select pg_temp.security_check(not exists(select from public.audit_logs
  where record_id=pg_temp.security_id(63)::text and new_data::text like '%123456789%'),
  'the audit event contains no bank number');
rollback;
