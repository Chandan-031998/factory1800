-- Disposable database with migrations through 061.
begin;
create function pg_temp.id(n int) returns uuid language sql immutable as $$
  select ('a6100000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid
$$;
create function pg_temp.check_result(pass boolean,label text) returns text language plpgsql as $$
begin
  if pass is distinct from true then raise exception '%',label; end if;
  return 'ok - '||label;
end $$;
create function pg_temp.denied(command text) returns void language plpgsql as $$
begin
  begin execute command; exception when insufficient_privilege then return; end;
  raise exception 'Expected 42501';
end $$;
create function pg_temp.actor(n int,aal text default 'aal1') returns text language sql as $$
  select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.id(n),'role','authenticated','aal',aal)::text,true)
$$;
create function pg_temp.ticket(side text,kind text,target uuid,token int) returns uuid language sql as $$
  select (public.vendor_support_command(null,pg_temp.id(10),side,'create',0,pg_temp.id(token),
    '{"subject":"Record navigation","description":"Please review historical record","category":"general_enquiry","priority":"normal"}'::jsonb
    ||jsonb_build_object('related_kind',kind,'related_id',target))->>'id')::uuid
$$;

insert into auth.users(id,email) select pg_temp.id(n),'navigation-061-'||n||'@example.test' from generate_series(1,4) n;
insert into public.roles(code,name) values('admin','Administrator') on conflict(code) do nothing;
insert into public.user_roles(user_id,role_id) select pg_temp.id(n),id from public.roles cross join (values(1),(2)) a(n) where code='admin';
insert into public.vendors(id,created_by_user_id,store_name,business_name,status)
values(pg_temp.id(10),pg_temp.id(2),'Navigation A','Navigation A','approved'),
      (pg_temp.id(11),pg_temp.id(3),'Navigation B','Navigation B','approved');
insert into public.vendor_users(vendor_id,user_id,role)
values(pg_temp.id(10),pg_temp.id(2),'owner'),(pg_temp.id(11),pg_temp.id(3),'owner');
insert into public.categories(id,name,slug) values(pg_temp.id(15),'Navigation textiles','navigation-061');
insert into public.products(id,category_id,name,slug,status)
values(pg_temp.id(20),pg_temp.id(15),'Curated textile','curated-textile-061','draft');
insert into public.vendor_products(id,vendor_id,name,slug,sku,approval_status)
values(pg_temp.id(31),pg_temp.id(10),'Submitted Textile','submitted-textile-061','NAV-SUB','archived');
insert into public.catalog_vendor_assignments(id,product_id,vendor_id,supply_price_paise,preparation_days,ended_at)
values(pg_temp.id(32),pg_temp.id(20),pg_temp.id(10),11101,3,now()-interval '1 year');
insert into public.catalog_vendor_assignments(id,product_id,vendor_id,supply_price_paise,preparation_days)
values(pg_temp.id(52),pg_temp.id(20),pg_temp.id(11),21201,2);

select pg_temp.actor(4);
insert into public.orders(id,user_id,idempotency_key,subtotal_paise,total_paise,shipping_address,status)
values(pg_temp.id(21),pg_temp.id(4),'navigation-061-order',90000,90000,'{"recipient_name":"Private Customer"}','delivered');
insert into public.order_items(id,order_id,product_id,sku,product_name,product_snapshot,quantity,unit_price_paise,line_total_paise)
values(pg_temp.id(22),pg_temp.id(21),pg_temp.id(20),'NAV-ORDER-SKU','Textile','{}',3,20000,60000),
      (pg_temp.id(23),pg_temp.id(21),pg_temp.id(20),'NAV-ORDER-SKU-2','Scarf','{}',2,15000,30000);
insert into public.vendor_orders(id,vendor_id,catalog_order_id,source_order_reference,order_number,currency,status)
values(pg_temp.id(33),pg_temp.id(10),pg_temp.id(21),'PARENT-061','FULFIL-061-A','INR','delivered'),
      (pg_temp.id(53),pg_temp.id(11),pg_temp.id(21),'PARENT-061','FULFIL-061-B','INR','delivered');
insert into public.vendor_order_items(id,vendor_order_id,catalog_order_item_id,catalog_assignment_id,source_order_item_reference,product_name,variant_description,quantity,supply_price_paise)
values(pg_temp.id(24),pg_temp.id(33),pg_temp.id(22),pg_temp.id(32),'NAV-ITEM-A','Historical textile','Blue',3,11101),
      (pg_temp.id(25),pg_temp.id(53),pg_temp.id(23),pg_temp.id(52),'NAV-ITEM-B','Foreign scarf','Gold',2,21201);
insert into public.return_requests(id,order_id,user_id,reason,details)
values(pg_temp.id(26),pg_temp.id(21),pg_temp.id(4),'PRIVATE REASON','PRIVATE DETAILS');
insert into public.vendor_return_cases(id,vendor_id,vendor_order_item_id,catalog_return_request_id,reason,evidence_paths,created_at)
values(pg_temp.id(36),pg_temp.id(10),pg_temp.id(24),pg_temp.id(26),'PRIVATE REASON','["private/file"]',now()-interval '2 years'),
      (pg_temp.id(56),pg_temp.id(11),pg_temp.id(25),null,'Foreign reason','[]',now()),
      (pg_temp.id(57),pg_temp.id(10),pg_temp.id(25),null,'Inconsistent historical relation','[]',now());
insert into public.vendor_return_cases(id,vendor_id,reason)
select pg_temp.id(n),pg_temp.id(10),'Recent case' from generate_series(400,428) n;
insert into public.commercial_quotes(id,vendor_id,initiator,state)
values(pg_temp.id(34),pg_temp.id(10),'admin','awaiting_vendor_response');
insert into public.commercial_quote_versions(id,quote_id,number,author_party,subject,quote_date,valid_until,terms,shared_notes,tax_terms,vendor_business,sent_at)
values(pg_temp.id(27),pg_temp.id(34),1,'admin','Scope',current_date,current_date+10,'','','','Navigation A',now());
update public.commercial_quotes set latest_version=pg_temp.id(27) where id=pg_temp.id(34);
insert into public.vendor_custom_requests(id,vendor_id) values(pg_temp.id(28),pg_temp.id(10));
insert into public.vendor_quotes(id,vendor_id,custom_request_id,proposed_customer_price)
values(pg_temp.id(44),pg_temp.id(10),pg_temp.id(28),300);
insert into public.customisation_requests(id,customer_id,reference,status,product_name,contact_name,quantity,submitted_at)
values(pg_temp.id(35),pg_temp.id(4),'F18-CUS-999061','under_review','Studio textile','Private Customer',1,now()),
      (pg_temp.id(55),pg_temp.id(4),'F18-CUS-999062','under_review','Foreign Studio textile','Private Customer',1,now());
insert into public.customisation_vendor_assignments(id,request_id,vendor_id,quote_deadline,instructions,assigned_by)
values(pg_temp.id(45),pg_temp.id(35),pg_temp.id(10),current_date+7,'Own design',pg_temp.id(1)),
      (pg_temp.id(46),pg_temp.id(55),pg_temp.id(11),current_date+7,'Foreign design',pg_temp.id(1));
insert into public.supplier_invoices(id,vendor_id,origin,state,version,supplier_number)
values(pg_temp.id(37),pg_temp.id(10),'vendor','approved',1,'NAV-SUPPLIER-061');
insert into public.supplier_invoice_versions(invoice_id,number,author_side,submitted_at,supplier_number,total_paise)
values(pg_temp.id(37),1,'vendor',now(),'NAV-SUPPLIER-061',33303);
insert into public.supplier_invoice_lines(invoice_id,version,item_id,order_id,order_number,product_name,quantity,agreed_unit_paise,reported_unit_paise)
values(pg_temp.id(37),1,pg_temp.id(24),pg_temp.id(33),'FULFIL-061-A','Historical textile',3,11101,11101);
update public.supplier_invoices set approved_version=1 where id=pg_temp.id(37);
insert into public.vendor_settlements(id,vendor_id,cycle_start,cycle_end,currency)
values(pg_temp.id(38),pg_temp.id(10),current_date-7,current_date,'INR');
insert into public.vendor_transactions(vendor_id,vendor_order_id,transaction_type,amount,currency,source_reference,catalog_settlement_id)
values(pg_temp.id(10),pg_temp.id(33),'earning',333.03,'INR','catalog:'||pg_temp.id(33),pg_temp.id(38));
insert into public.vendor_category_requests(id,vendor_id,category_id,state)
values(pg_temp.id(39),pg_temp.id(10),pg_temp.id(15),'submitted');

set local role authenticated;
select pg_temp.actor(1,'aal2');
create temporary table related_tickets as
select n,kind,pg_temp.ticket('admin',kind,pg_temp.id(n),100+n) as ticket_id
from (values(31,'product'),(32,'assignment'),(33,'order'),(34,'quotation'),(35,'studio'),(36,'return'),
  (37,'invoice'),(38,'settlement'),(39,'category_request')) k(n,kind);
select pg_temp.check_result(result#>>'{rows,0,id}'=pg_temp.id(n)::text and result->>'count'='1'
  and not (result#>'{rows,0}' ? 'vendor_id')
  and public.vendor_support_detail(ticket_id,'admin')#>>'{ticket,related,id}'=pg_temp.id(n)::text,kind)
from related_tickets cross join lateral
  (select public.vendor_support_record_candidates('admin',pg_temp.id(10),kind,pg_temp.id(n)::text) as result) c;
select pg_temp.check_result(public.vendor_support_record_candidates('admin',pg_temp.id(10),'return','',1)->>'count'='31'
  and public.vendor_support_record_candidates('admin',pg_temp.id(10),'return','',2)->'rows' @> jsonb_build_array(jsonb_build_object('id',pg_temp.id(36)))
  and public.vendor_return_record(pg_temp.id(36),'admin')->>'customer_return_id'=pg_temp.id(26)::text,
  'Historical exact return and independently scoped customer return link');
select pg_temp.check_result(public.admin_vendor_archived_record(pg_temp.id(32),'assignment')->>'state'='ended'
  and public.admin_vendor_archived_record(pg_temp.id(44),'legacy_quotation')->>'request_id'=pg_temp.id(28)::text,
  'Historical assignment and quotation resolve without replacing either identity');
select pg_temp.denied($$select public.admin_vendor_archived_record(pg_temp.id(44),'assignment')$$);
select pg_temp.denied($$select pg_temp.ticket('admin','quotation',pg_temp.id(44),201)$$);
select pg_temp.denied($$select pg_temp.ticket('admin','order',pg_temp.id(53),202)$$);
select pg_temp.denied($$select pg_temp.ticket('admin','studio',pg_temp.id(45),203)$$);
select pg_temp.check_result(public.admin_vendor_order_detail(pg_temp.id(33))#>>'{items,0,supply_price_paise}'='11101'
  and public.admin_vendor_order_detail(pg_temp.id(33))#>>'{items,0,related_assignment_id}'=pg_temp.id(32)::text
  and public.admin_vendor_order_detail(pg_temp.id(33))#>>'{related,returns,0}'=pg_temp.id(36)::text
  and public.admin_vendor_order_detail(pg_temp.id(33))#>>'{related,invoices,0,id}'=pg_temp.id(37)::text
  and public.admin_vendor_order_detail(pg_temp.id(33))#>>'{related,settlements,0}'=pg_temp.id(38)::text,
  'Fulfilment retains agreed price and links only exact, associated records');

create temporary table stale_ticket as select pg_temp.ticket('admin','return',pg_temp.id(36),204) as id;
select pg_temp.actor(1);
select pg_temp.denied($$select public.vendor_return_record(pg_temp.id(36),'admin')$$);
select pg_temp.denied($$select public.vendor_support_record_candidates('admin',pg_temp.id(10),'return')$$);
select pg_temp.actor(2,'aal2');
select pg_temp.denied($$select public.vendor_return_record(pg_temp.id(36),'admin')$$);
select pg_temp.denied($$select public.admin_vendor_archived_record(pg_temp.id(32),'assignment')$$);
select pg_temp.denied($$select public.vendor_support_record_candidates('admin',pg_temp.id(10),'return')$$);
select pg_temp.check_result(public.vendor_return_record(pg_temp.id(36),'vendor') @> jsonb_build_object(
    'id',pg_temp.id(36),'product_name','Historical textile','variant_description','Blue','quantity',3,
    'vendor_order_item_id',pg_temp.id(24),'vendor_order_id',pg_temp.id(33))
  and not (public.vendor_return_record(pg_temp.id(36),'vendor') ?| array['customer_return_id','reason','evidence_paths','customer_name','internal_note'])
  and public.vendor_return_record(pg_temp.id(57),'vendor')->>'vendor_order_id' is null,
  'Seller sees exact immutable labels and no substituted foreign fulfilment');
select pg_temp.check_result(public.studio_vendor_portal(pg_temp.id(10))->'assignments' @>
    jsonb_build_array(jsonb_build_object('id',pg_temp.id(45),'request_id',pg_temp.id(35)))
  and not (public.studio_vendor_portal(pg_temp.id(10))->'assignments' @>
    jsonb_build_array(jsonb_build_object('request_id',pg_temp.id(55)))),
  'Studio request resolves through the selected Vendor own assignment');
select pg_temp.denied($$select public.studio_vendor_portal(pg_temp.id(11))$$);
select pg_temp.denied($$select public.vendor_return_record(pg_temp.id(56),'vendor')$$);
select pg_temp.denied($$select public.vendor_return_record(pg_temp.id(99),'vendor')$$);
select pg_temp.denied($$select public.vendor_support_record_candidates('vendor',pg_temp.id(11),'return')$$);
select pg_temp.ticket('vendor','order',pg_temp.id(33),205) as vendor_ticket \gset
select pg_temp.check_result(public.vendor_support_detail(:'vendor_ticket','vendor')
  #>>'{ticket,related,id}'=pg_temp.id(33)::text,'Approved Vendor opens an operational support ticket');

reset role;
delete from public.vendor_return_cases where id=pg_temp.id(36);
update public.vendors set status='pending_verification' where id=pg_temp.id(10);
set local role authenticated;
select pg_temp.actor(1,'aal2');
select pg_temp.check_result(public.vendor_support_detail((select id from stale_ticket),'admin')#>'{ticket,related}'='null'::jsonb,
  'Deleted relation removes the link while preserving the conversation');
select pg_temp.denied($$select public.vendor_return_record(pg_temp.id(36),'admin')$$);
select pg_temp.actor(2);
select pg_temp.denied($$select public.vendor_support_record_candidates('vendor',pg_temp.id(10),'order')$$);
select pg_temp.denied($$select pg_temp.ticket('vendor','order',pg_temp.id(33),206)$$);
select pg_temp.ticket('vendor',null,null,207) as pending_ticket \gset
select pg_temp.check_result(public.vendor_support_detail(:'pending_ticket','vendor')
  #>>'{ticket,subject}'='Record navigation','Pending Vendor retains plain support');
rollback;
