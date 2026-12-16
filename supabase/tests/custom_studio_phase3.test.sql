begin;
create function pg_temp.rid(n int) returns uuid language sql immutable
as $$ select ('d3100000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid $$;
create function pg_temp.ok(test boolean, description text) returns void language plpgsql
as $$ begin if test is distinct from true then raise exception '%',description; end if; end $$;
create function pg_temp.denied(statement text, state text) returns void language plpgsql
as $$ begin
  begin execute statement; exception when others then if sqlstate=state then return; end if; raise; end;
  raise exception 'Expected failure for %',statement;
end $$;
create function pg_temp.first_id(section text) returns uuid language sql
as $$ select (public.customisation_workflow_detail(pg_temp.rid(10))->section->0->>'id')::uuid $$;
create function pg_temp.act(op text, payload jsonb default '{}') returns jsonb language sql
as $$ select public.customisation_workflow_action(pg_temp.rid(10),op,payload) $$;
insert into auth.users(id) select pg_temp.rid(n) from generate_series(1,3) n;
insert into public.roles(code,name) values ('admin','Admin') on conflict(code) do nothing;
insert into public.user_roles(user_id,role_id) select pg_temp.rid(1),id from public.roles where code='admin' on conflict do nothing;
insert into public.customisation_requests(id,customer_id,reference,status,product_name,contact_name,quantity,submitted_at)
  values(pg_temp.rid(10),pg_temp.rid(2),'F18-CUS-987654','submitted','Wedding blouse','Buyer',2,now());
insert into public.customisation_categories(id,slug,label) values(pg_temp.rid(20),'phase3-fixture','Phase 3 fixture');

set local role authenticated;
set local "request.jwt.claims"='{"sub":"d3100000-0000-4000-8000-000000000001","aal":"aal2"}';
select pg_temp.act('review');
select pg_temp.act('information','{"note":"Please confirm the colour."}');
select pg_temp.act('note','{"note":"Internal note for the studio team"}');

set local "request.jwt.claims"='{"sub":"d3100000-0000-4000-8000-000000000002","aal":"aal1"}';
select pg_temp.ok(jsonb_array_length(public.customisation_workflow_detail(pg_temp.rid(10))->'notes')=0,'Notes must stay private');
select pg_temp.ok((public.customisation_workflow_detail(pg_temp.rid(10))#>>'{messages,0,unread}')::boolean,'The customer has unread mail');
select pg_temp.act('mark_read');
select pg_temp.ok(not (public.customisation_workflow_detail(pg_temp.rid(10))#>>'{messages,0,unread}')::boolean,'Mark read changes the receipt');
select pg_temp.act('message_send',jsonb_build_object('id',pg_temp.act('message_draft')->>'id','note','Burgundy please'));
select pg_temp.ok((select status from public.customisation_requests where id=pg_temp.rid(10))='under_review','Reply returns request to review');
select 'ok 1 - Notes are private and customer messages are tracked';

set local "request.jwt.claims"='{"sub":"d3100000-0000-4000-8000-000000000001","aal":"aal2"}';
select pg_temp.act('save_quote','{"items":[{"component":"base","description":"Studio blouse","quantity":2,"unit_price_paise":120000,"unit_internal_paise":70000}],"discount_paise":10000,"tax_bps":500,"advance_bps":5000}');
select pg_temp.ok((public.customisation_workflow_detail(pg_temp.rid(10))#>>'{quotes,0,total_paise}')::integer=241500,'Server calculates all totals');
select pg_temp.act('save_quote',jsonb_build_object(
  'quote_id',pg_temp.first_id('quotes'),'updated_at',public.customisation_workflow_detail(pg_temp.rid(10))#>>'{quotes,0,updated_at}',
  'discount_paise',10000,'tax_bps',500,'advance_bps',5000,
  'items',public.customisation_workflow_detail(pg_temp.rid(10))#>'{quotes,0,items}'));
select pg_temp.act('send_quote',jsonb_build_object('id',pg_temp.first_id('quotes'),'updated_at',
  public.customisation_workflow_detail(pg_temp.rid(10))#>>'{quotes,0,updated_at}'));

set local "request.jwt.claims"='{"sub":"d3100000-0000-4000-8000-000000000002","aal":"aal1"}';
select pg_temp.ok(not (public.studio_quote_document(pg_temp.first_id('quotes')) ? 'internal_total_paise')
  and not ((public.studio_quote_document(pg_temp.first_id('quotes'))#>'{items,0}') ? 'unit_internal_paise'),'Document excludes internal prices');
select pg_temp.ok(not exists(select from public.customisation_quotation_items),'RLS blocks customer access to underlying quotation items');
select pg_temp.act('revise_quote',jsonb_build_object('id',pg_temp.first_id('quotes'),'note','Please adjust delivery timing.'));

set local "request.jwt.claims"='{"sub":"d3100000-0000-4000-8000-000000000001","aal":"aal2"}';
select pg_temp.act('save_quote',jsonb_build_object('source_id',pg_temp.first_id('quotes')));
select pg_temp.ok(jsonb_array_length(public.customisation_workflow_detail(pg_temp.rid(10))->'quotes')=2,'Prior quote remains available');
select pg_temp.act('send_quote',jsonb_build_object('id',pg_temp.first_id('quotes'),'updated_at',
  public.customisation_workflow_detail(pg_temp.rid(10))#>>'{quotes,0,updated_at}'));
set local "request.jwt.claims"='{"sub":"d3100000-0000-4000-8000-000000000002","aal":"aal1"}';
select pg_temp.act('accept_quote',jsonb_build_object('id',pg_temp.first_id('quotes')));
select pg_temp.denied($$select pg_temp.act('accept_quote',jsonb_build_object('id',pg_temp.first_id('quotes')))$$,'22023');
select 'ok 2 - Quote math, immutable revisions, customer projection and acceptance';

set local "request.jwt.claims"='{"sub":"d3100000-0000-4000-8000-000000000001","aal":"aal2"}';
select pg_temp.act('save_design','{"description":"Version one"}');
select pg_temp.denied($$select pg_temp.act('send_design',jsonb_build_object('id',pg_temp.first_id('designs')))$$,'22023');
insert into storage.objects(bucket_id,name,metadata)
select 'customisation-workflow',f->>'object_path','{"mimetype":"image/jpeg","size":4}'
from pg_temp.act('file_reserve',jsonb_build_object('id',pg_temp.first_id('designs'),'parent','design',
  'filename','first.jpg','mime','image/jpeg','bytes',4)) f;
select pg_temp.act('send_design',jsonb_build_object('id',pg_temp.first_id('designs')));
set local "request.jwt.claims"='{"sub":"d3100000-0000-4000-8000-000000000002","aal":"aal1"}';
select pg_temp.ok((select count(*) from storage.objects where bucket_id='customisation-workflow')=1,'Sent image readable by owner');
select pg_temp.act('approve_design',jsonb_build_object('id',pg_temp.first_id('designs')));
set local "request.jwt.claims"='{"sub":"d3100000-0000-4000-8000-000000000001","aal":"aal2"}';
select pg_temp.act('save_design','{"description":"Material change"}');
select pg_temp.denied($$select pg_temp.act('confirm_payment','{"amount_paise":120750,"payment_reference":"BANK-1"}')$$,'22023');
insert into storage.objects(bucket_id,name,metadata)
select 'customisation-workflow',f->>'object_path','{"mimetype":"image/jpeg","size":4}'
from pg_temp.act('file_reserve',jsonb_build_object('id',pg_temp.first_id('designs'),'parent','design',
  'filename','second.jpg','mime','image/jpeg','bytes',4)) f;
select pg_temp.act('send_design',jsonb_build_object('id',pg_temp.first_id('designs')));
set local "request.jwt.claims"='{"sub":"d3100000-0000-4000-8000-000000000002","aal":"aal1"}';
select pg_temp.act('approve_design',jsonb_build_object('id',pg_temp.first_id('designs')));
set local "request.jwt.claims"='{"sub":"d3100000-0000-4000-8000-000000000001","aal":"aal2"}';
select pg_temp.denied($$select pg_temp.act('start_production')$$,'22023');
select pg_temp.denied($$select pg_temp.act('confirm_payment','{"amount_paise":5,"payment_reference":"BANK-1"}')$$,'22023');
select pg_temp.act('confirm_payment','{"amount_paise":120750,"payment_reference":"BANK-1"}');
select pg_temp.act('start_production');
select pg_temp.denied($$select pg_temp.act('complete_production')$$,'22023');
select pg_temp.ok((public.customisation_admin_overview()#>>'{metrics,completed_orders}')::integer=0,
  'Undelivered production cannot complete');
select pg_temp.ok(exists(select from public.notifications where user_id=pg_temp.rid(1)
  and type='studio.design_approved' and data->>'customisation_request_id'=pg_temp.rid(10)::text),
  'Design approval notifies the current admin role');
select pg_temp.ok((public.customisation_admin_requests('{"q":"wedding","queue":"production"}')->>'total')::integer=1,'Production search finds request');
select 'ok 3 - Design reapproval and verified advance payment gate production';

select public.customisation_admin_save_form(pg_temp.rid(20),'[{"id":"lining","label":"Lining","type":"checkbox","section":"design","active":true},
  {"id":"liningColour","label":"Lining colour","type":"colour","visibility":{"field":"lining","value":true},"section":"design"}]',false);
select pg_temp.ok(jsonb_array_length(public.customisation_admin_form(pg_temp.rid(20))->'published')=0,'Draft does not change public form');
select public.customisation_admin_save_form(pg_temp.rid(20),public.customisation_admin_form(pg_temp.rid(20))->'draft',true);
select pg_temp.ok(jsonb_array_length(public.customisation_admin_form(pg_temp.rid(20))->'published')=2,'Form publishes atomically');
set local "request.jwt.claims"='{"sub":"d3100000-0000-4000-8000-000000000003","aal":"aal1"}';
select pg_temp.denied($$select public.customisation_workflow_detail(pg_temp.rid(10))$$,'42501');
select pg_temp.denied($$select public.customisation_admin_overview()$$,'42501');
select pg_temp.ok(not exists(select from storage.objects where bucket_id='customisation-workflow'),'A different customer cannot read design files');
select 'ok 4 - Form publication and cross-customer security';
reset role;
update public.customisation_requests set category_id=pg_temp.rid(20),category_label='Phase 3 fixture' where id=pg_temp.rid(10);
insert into public.customisation_requests(id,customer_id,reference,status,product_name,contact_name,quantity,submitted_at)
  values(pg_temp.rid(11),pg_temp.rid(2),'F18-CUS-987655','quotation_sent','Late quote','Buyer',1,now());
insert into public.customisation_quotations(id,request_id,version,number,status,quotation_date,valid_until,production_days,terms,
  advance_bps,tax_bps,discount_paise,subtotal_paise,internal_total_paise,tax_paise,total_paise,advance_paise,remaining_paise,
  customer_name,product_name,request_reference,created_by,sent_at)
select pg_temp.rid(12),pg_temp.rid(11),1,'F18-Q-987655-V1','sent',timezone('Asia/Kolkata',now())::date-2,
  timezone('Asia/Kolkata',now())::date-1,14,'',0,0,0,5000,2500,0,5000,0,5000,'Buyer','Late quote','F18-CUS-987655',pg_temp.rid(1),now();
set local role authenticated;
set local "request.jwt.claims"='{"sub":"d3100000-0000-4000-8000-000000000001","aal":"aal2"}';
update public.customisation_categories set is_active=false where id=pg_temp.rid(20);
select pg_temp.ok((public.customisation_admin_requests(jsonb_build_object('category',pg_temp.rid(20)))->>'total')::integer=1,
  'An inactive category must not hide existing requests');
set local "request.jwt.claims"='{"sub":"d3100000-0000-4000-8000-000000000002","aal":"aal1"}';
select pg_temp.denied($$select public.customisation_workflow_action(pg_temp.rid(11),'accept_quote',jsonb_build_object('id',pg_temp.rid(12)))$$,'22023');
select pg_temp.ok((public.customisation_workflow_detail(pg_temp.rid(11))#>>'{quotes,0,status}')='sent','Expired offers stay in history');
select 'ok 5 - Expired quotations cannot be accepted and inactive categories retain historical requests';
rollback;
