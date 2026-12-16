begin;
create function pg_temp.v(n int) returns uuid language sql immutable
as $$ select ('d3200000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid $$;
create function pg_temp.ok(p boolean,label text) returns void language plpgsql
as $$ begin if p is distinct from true then raise exception '%',label; end if; end $$;
create function pg_temp.denied(statement text,expected text) returns void language plpgsql
as $$ begin
  begin execute statement; exception when others then if sqlstate=expected then return; end if; raise; end;
  raise exception 'Expected failure for %',statement;
end $$;
create function pg_temp.assignment(vendor_id uuid) returns uuid language sql stable
as $$ select (x->>'id')::uuid from jsonb_array_elements(public.studio_vendor_portal(vendor_id)->'assignments') x limit 1 $$;
create function pg_temp.pa(operation text,payload jsonb default '{}') returns jsonb language sql
as $$ select public.studio_production_action(pg_temp.v(40),operation,payload) $$;
create function pg_temp.aa(operation text,payload jsonb default '{}') returns jsonb language sql
as $$ select public.studio_assignment_action(pg_temp.v(30),operation,payload) $$;

insert into auth.users(id) select pg_temp.v(n) from generate_series(1,5) n;
insert into public.roles(code,name) values('admin','Admin') on conflict(code) do nothing;
insert into public.user_roles(user_id,role_id) select pg_temp.v(1),id from public.roles where code='admin' on conflict do nothing;
insert into public.customisation_categories(id,slug,label) values(pg_temp.v(20),'vendor-fixture-032','Fixture watches');
insert into public.vendors(id,created_by_user_id,store_name,business_name,business_type,business_email,business_phone,status)
values(pg_temp.v(10),pg_temp.v(2),'Maker One','Maker One','individual','one@example.test','9876543210','approved'),
  (pg_temp.v(11),pg_temp.v(3),'Maker Two','Maker Two','individual','two@example.test','9876543210','approved');
insert into public.vendor_users(vendor_id,user_id,role)
values(pg_temp.v(10),pg_temp.v(2),'owner'),(pg_temp.v(11),pg_temp.v(3),'owner');
insert into public.customisation_requests(id,customer_id,reference,status,category_id,category_label,product_name,quantity,submitted_at,contact_name,contact_email,contact_phone)
values(pg_temp.v(30),pg_temp.v(4),'F18-CUS-987032','under_review',pg_temp.v(20),'Fixture watches','Custom watch',2,now(),'Private name','secret@example.test','9876543210'),
 (pg_temp.v(31),pg_temp.v(4),'F18-CUS-987033','under_review',pg_temp.v(20),'Fixture watches','Internal watch',1,now(),'Private name',null,null);
insert into public.customisation_attachments(id,request_id,object_path,filename,mime_type,byte_size)
values(pg_temp.v(70),pg_temp.v(30),'d3200000-0000-4000-8000-000000000004/shared','shared.jpg','image/jpeg',4),
  (pg_temp.v(71),pg_temp.v(30),'d3200000-0000-4000-8000-000000000004/private','private.pdf','application/pdf',4);
insert into storage.objects(bucket_id,name,metadata)
select 'customisation-references',object_path,jsonb_build_object('mimetype',mime_type,'size',byte_size)
from public.customisation_attachments where request_id=pg_temp.v(30);

set local role authenticated;
set local "request.jwt.claims"='{"sub":"d3200000-0000-4000-8000-000000000002","aal":"aal1"}';
select public.studio_capability_save(pg_temp.v(10),jsonb_build_object('profile','Watch manufacturer','categories',jsonb_build_array(pg_temp.v(20)),
  'capabilities',jsonb_build_array('Movement assembly'),'materials',jsonb_build_array('Steel'),'services',jsonb_build_array('Engraving'),
  'minimum_quantity',1,'production_days',5,'monthly_capacity',20,'available',true,'supports_fulfilment',true));
select pg_temp.denied($$select public.studio_capability_review(pg_temp.v(10),true,'')$$,'42501');

set local "request.jwt.claims"='{"sub":"d3200000-0000-4000-8000-000000000003","aal":"aal1"}';
select public.studio_capability_save(pg_temp.v(11),jsonb_build_object('profile','Second watch manufacturer','categories',jsonb_build_array(pg_temp.v(20)),
  'capabilities',jsonb_build_array('Movement assembly'),'minimum_quantity',1,'production_days',8,'monthly_capacity',20,'available',true));

set local "request.jwt.claims"='{"sub":"d3200000-0000-4000-8000-000000000001","aal":"aal2"}';
select pg_temp.denied($$select pg_temp.aa('assign',jsonb_build_object('vendor_id',pg_temp.v(10),'deadline',current_date+7,'note','Pending'))$$,'22023');
select public.studio_capability_review(pg_temp.v(10),true,'Verified');
select public.studio_capability_review(pg_temp.v(11),true,'Verified');
select public.studio_production_template_save(pg_temp.v(20),
  array['order_confirmed','manufacturing','quality_inspection','packaging','ready_for_dispatch','shipped','delivered','completed'],true);
select pg_temp.denied($$select pg_temp.aa('assign_many',jsonb_build_object('vendor_ids',jsonb_build_array(pg_temp.v(10),pg_temp.v(99)),
  'deadline',current_date+7,'note','Use steel'))$$,'22023');
select pg_temp.ok(jsonb_array_length(public.studio_manufacturing_admin(pg_temp.v(30))->'assignments')=0,'An invalid batch leaves no invitations');
select pg_temp.aa('assign_many',jsonb_build_object('vendor_ids',jsonb_build_array(pg_temp.v(10),pg_temp.v(11)),'deadline',current_date+7,
  'note','Use steel','references',jsonb_build_array(pg_temp.v(70))));
select pg_temp.ok(jsonb_array_length(public.studio_manufacturing_admin(pg_temp.v(30))->'assignments')=2,'Both vendors receive assignments');
select 'ok 1 - Independent eligibility review, category templates and multiple vendor invitations';

set local "request.jwt.claims"='{"sub":"d3200000-0000-4000-8000-000000000002","aal":"aal1"}';
select pg_temp.ok(not (public.studio_vendor_portal(pg_temp.v(10))::text like '%secret@example.test%'),'Pre-production PII is omitted');
select pg_temp.ok((select count(*) from storage.objects where bucket_id='customisation-references')=1,'Only the explicitly shared file is accessible');
select pg_temp.denied($$select public.studio_vendor_portal(pg_temp.v(11))$$,'42501');
select pg_temp.aa('accept',jsonb_build_object('assignment_id',pg_temp.assignment(pg_temp.v(10))));
select pg_temp.aa('quote',jsonb_build_object('assignment_id',pg_temp.assignment(pg_temp.v(10)),'manufacturing_paise',30000,
 'material_paise',10000,'customisation_paise',5000,'production_days',5,'minimum_quantity',1,'valid_until',current_date+15,'note','Steel included'));
select pg_temp.aa('quote',jsonb_build_object('assignment_id',pg_temp.assignment(pg_temp.v(10)),'manufacturing_paise',30000,
 'material_paise',10000,'customisation_paise',5000,'production_days',5,'minimum_quantity',1,'valid_until',current_date+15,'note','Updated finishing terms'));
select pg_temp.ok((select assignment#>>'{quotes,0,version}'='2'
  and assignment#>>'{quotes,1,terms}'='Steel included'
  and assignment->>'latest_quote_id'=assignment#>>'{quotes,0,id}'
  from jsonb_array_elements(public.studio_vendor_portal(pg_temp.v(10))->'assignments') assignment
  where assignment->>'id'=pg_temp.assignment(pg_temp.v(10))::text),'Portal returns latest and prior quote versions');
select pg_temp.ok(not exists(select from public.customisation_vendor_quotations),'Vendor table read is denied by RLS');

set local "request.jwt.claims"='{"sub":"d3200000-0000-4000-8000-000000000003","aal":"aal1"}';
select pg_temp.aa('accept',jsonb_build_object('assignment_id',pg_temp.assignment(pg_temp.v(11))));
select pg_temp.aa('quote',jsonb_build_object('assignment_id',pg_temp.assignment(pg_temp.v(11)),'manufacturing_paise',40000,
 'material_paise',10000,'customisation_paise',3000,'production_days',8,'minimum_quantity',1,'valid_until',current_date+15,'note','Steel included'));
select pg_temp.ok(not (public.studio_vendor_portal(pg_temp.v(11))::text like '%45000%'),'Other vendors cannot see competing prices');

set local "request.jwt.claims"='{"sub":"d3200000-0000-4000-8000-000000000001","aal":"aal2"}';
select pg_temp.ok((public.studio_manufacturing_admin(pg_temp.v(30))::text like '%45000%')
  and (public.studio_manufacturing_admin(pg_temp.v(30))::text like '%53000%'),'Admin can compare both manufacturing bids');
set local "request.jwt.claims"='{"sub":"d3200000-0000-4000-8000-000000000003","aal":"aal1"}';
select pg_temp.aa('decline',jsonb_build_object('assignment_id',pg_temp.assignment(pg_temp.v(11)),'note','No longer available'));
select pg_temp.ok(public.studio_vendor_portal(pg_temp.v(11))#>>'{assignments,0,status}'='declined','Vendor can decline its own quoted assignment');
set local "request.jwt.claims"='{"sub":"d3200000-0000-4000-8000-000000000001","aal":"aal2"}';
select pg_temp.aa('select_vendor',jsonb_build_object('assignment_id',(
  select id from public.customisation_vendor_assignments where request_id=pg_temp.v(30) and vendor_id=pg_temp.v(10))));
select pg_temp.aa('fulfilment',jsonb_build_object('assignment_id',(
  select id from public.customisation_vendor_assignments where request_id=pg_temp.v(30) and vendor_id=pg_temp.v(10)),'vendor_fulfilment',true));
select 'ok 2 - Bid submission, comparison, visibility, selection and scoped private files';

reset role;
insert into public.customisation_quotations(id,request_id,number,version,status,quotation_date,valid_until,production_days,terms,
  advance_bps,tax_bps,discount_paise,subtotal_paise,internal_total_paise,tax_paise,total_paise,advance_paise,remaining_paise,
  customer_name,product_name,request_reference,created_by,sent_at)
select pg_temp.v(50+n),pg_temp.v(30+n),'F18-Q-03200'||n,1,'accepted',current_date,current_date+15,5,'',
  5000,0,0,100000,0,0,100000,50000,50000,'Private name','Custom watch','F18-CUS-987032',pg_temp.v(1),now()
from generate_series(0,1) n;
insert into public.customisation_designs(id,request_id,version,status,description,created_by,sent_at)
select pg_temp.v(60+n),pg_temp.v(30+n),1,'approved','Approved design',pg_temp.v(1),now() from generate_series(0,1) n;
insert into public.customisation_design_approvals(design_id,customer_id,decision)
select pg_temp.v(60+n),pg_temp.v(4),'approved' from generate_series(0,1) n;
update public.customisation_requests set status=case when id=pg_temp.v(30) then 'confirmed' else 'design_approved' end
  where id in (pg_temp.v(30),pg_temp.v(31));
insert into public.customisation_payment_ledger(request_id,quotation_id,kind,provider,external_reference,amount_paise,actor_id)
values(pg_temp.v(30),pg_temp.v(50),'full','manual','CUSTOMER-PAID-PRIVATE',100000,pg_temp.v(1));
insert into public.customisation_production_orders(id,request_id,quotation_id,design_id,status,payment_reference,verified_payment_paise,verified_by)
values(pg_temp.v(40),pg_temp.v(30),pg_temp.v(50),pg_temp.v(60),'confirmed','CUSTOMER-PAID-PRIVATE',100000,pg_temp.v(1));

set local role authenticated;
set local "request.jwt.claims"='{"sub":"d3200000-0000-4000-8000-000000000001","aal":"aal2"}';
select public.studio_record_payment(pg_temp.v(31),'payment',10000,'INTERNAL-PARTIAL');
select pg_temp.denied($$select public.customisation_workflow_action(pg_temp.v(31),'start_production')$$,'22023');
select public.customisation_workflow_action(pg_temp.v(30),'start_production');
select pg_temp.ok((select payable_paise from public.customisation_vendor_settlements where production_id=pg_temp.v(40))=45000,'Payable starts at the selected vendor quote');
select public.studio_record_payment(pg_temp.v(31),'payment',40000,'INTERNAL-ADVANCE');
select public.customisation_workflow_action(pg_temp.v(31),'start_production');
select pg_temp.ok((select vendor_assignment_id is null and released_at is not null from public.customisation_production_orders where request_id=pg_temp.v(31)),
  'Internal order releases without a vendor');
select pg_temp.denied($$select public.customisation_workflow_action(pg_temp.v(30),'complete_production')$$,'22023');
select 'ok 3 - Payment and design gates, internal release, and outsourced settlement creation';

set local "request.jwt.claims"='{"sub":"d3200000-0000-4000-8000-000000000002","aal":"aal1"}';
select pg_temp.ok(not (public.studio_vendor_portal(pg_temp.v(10))::text like '%CUSTOMER-PAID-PRIVATE%'),'Vendor production data omits customer payments');
select pg_temp.denied($$select pg_temp.pa('advance','{"stage":"ready_for_dispatch"}')$$,'22023');
select pg_temp.pa('advance','{"stage":"manufacturing"}');
select pg_temp.pa('progress','{"note":"Assembled movement"}');
select pg_temp.pa('extra_charge','{"note":"Approved replacement component requested","amount_paise":3000}');
select pg_temp.pa('advance','{"stage":"quality_inspection"}');
select pg_temp.pa('inspect','{"checks":{"condition":"pass","material":"pass","colour":"pass","design":"pass","measurements":"not_applicable","finishing":"pass","quantity":"pass"},"note":"Ready for inspection"}');
select pg_temp.denied($$select pg_temp.pa('advance','{"stage":"packaging"}')$$,'22023');
select pg_temp.denied($$select pg_temp.pa('inspection_review','{"outcome":"passed","note":"Self-approval"}')$$,'42501');

set local "request.jwt.claims"='{"sub":"d3200000-0000-4000-8000-000000000001","aal":"aal2"}';
select pg_temp.pa('inspection_review',jsonb_build_object('id',(select id from public.customisation_quality_inspections where production_id=pg_temp.v(40)),
 'outcome','passed','note','Checked against approved design'));
select pg_temp.pa('approve_change',jsonb_build_object('id',(select id from public.customisation_production_updates where production_id=pg_temp.v(40) and kind='extra_charge'),
 'note','Component verified'));
select pg_temp.pa('dispatch_address','{"recipient":"Delivery contact","phone":"9000000000","address":"123 Fixture Road","city":"Mysuru","state":"Karnataka","pin":"570001"}');
select pg_temp.pa('settlement_payment','{"amount_paise":10000,"kind":"advance","note":"TRANSFER-032"}');
select pg_temp.denied($$select pg_temp.pa('settlement_payment','{"amount_paise":10000,"kind":"advance","note":"transfer-032"}')$$,'23505');
select pg_temp.ok((select outstanding_paise from public.customisation_vendor_settlements where production_id=pg_temp.v(40))=38000,'Approved extras and advances update the balance');

set local "request.jwt.claims"='{"sub":"d3200000-0000-4000-8000-000000000002","aal":"aal1"}';
select pg_temp.pa('advance','{"stage":"packaging"}');
select pg_temp.pa('advance','{"stage":"ready_for_dispatch"}');
select pg_temp.pa('dispatch',jsonb_build_object('courier','Fixture Courier','tracking_number','TEST-032','tracking_url','https://tracking.example.test/032',
  'dispatch_date',current_date,'estimated_delivery',current_date+4));
select pg_temp.pa('deliver',jsonb_build_object('delivered_on',current_date));
set local "request.jwt.claims"='{"sub":"d3200000-0000-4000-8000-000000000001","aal":"aal2"}';
select pg_temp.pa('complete');
select pg_temp.pa('settlement_payment','{"amount_paise":38000,"kind":"balance","note":"TRANSFER-033"}');
select pg_temp.ok((select status from public.customisation_vendor_settlements where production_id=pg_temp.v(40))='paid','Final remittance settles the payable');
select 'ok 4 - Ordered production, QA approval, tracking, delivery and idempotent payouts';

set local "request.jwt.claims"='{"sub":"d3200000-0000-4000-8000-000000000003","aal":"aal1"}';
select pg_temp.denied($$select pg_temp.pa('progress','{"note":"Another vendor"}')$$,'42501');
select pg_temp.ok(not (public.studio_vendor_portal(pg_temp.v(11))::text like '%Delivery contact%'),'Competing vendors cannot see the shipping address');
select pg_temp.denied($$select public.studio_customer_shipping(pg_temp.v(30))$$,'42501');
set local "request.jwt.claims"='{"sub":"d3200000-0000-4000-8000-000000000004","aal":"aal1"}';
select pg_temp.ok(public.studio_customer_shipping(pg_temp.v(30))#>>'{shipment,tracking_number}'='TEST-032','Customer can track delivery');
select pg_temp.ok(not (public.studio_customer_shipping(pg_temp.v(30))::text like '%TRANSFER%'),'Customer tracking does not expose vendor payments');
select 'ok 5 - Order and payment isolation with customer tracking';
reset role;
do $$
declare account_state text;
begin
  foreach account_state in array array['pending_verification','suspended','rejected']
  loop
    update public.vendors set status=account_state where id=pg_temp.v(10);
    execute 'set local role authenticated';
    perform set_config('request.jwt.claims','{"sub":"d3200000-0000-4000-8000-000000000002","aal":"aal1"}',true);
    perform pg_temp.denied($deny$select public.studio_vendor_portal(pg_temp.v(10))$deny$,'42501');
    perform pg_temp.denied($deny$select pg_temp.pa('progress','{"note":"Unauthorized"}')$deny$,'42501');
    perform pg_temp.ok(not exists(select from public.customisation_vendor_assignments where vendor_id=pg_temp.v(10)),
      'Studio manufacturing table reads do not admit non-Admin vendors');
    execute 'reset role';
  end loop;
end
$$;
select 'ok 6 - Pending, suspended and rejected members cannot read the portal or submit production updates';
rollback;
