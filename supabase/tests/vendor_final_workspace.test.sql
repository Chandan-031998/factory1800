-- Run on the disposable combined schema through 064.
begin;
create function pg_temp.id(n int) returns uuid language sql immutable as $$
  select ('a6300000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid
$$;
create function pg_temp.actor(n int,aal text default 'aal1') returns text language sql as $$
  select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.id(n),'role','authenticated','aal',aal)::text,true)
$$;
create function pg_temp.verify(pass boolean, message text) returns text language plpgsql as $$
begin
  if pass is distinct from true then raise exception '%',message; end if;
  return 'ok - '||message;
end $$;
create function pg_temp.deny(statement text, expected text default '42501') returns void language plpgsql as $$
begin
  begin execute statement; exception when others then if sqlstate=expected then return; end if; raise; end;
  raise exception 'Expected SQLSTATE %',expected;
end $$;

insert into auth.users(id,email) select pg_temp.id(n),'final-063-'||n||'@example.test' from generate_series(1,6) n;
insert into public.roles(code,name) values('admin','Administrator') on conflict(code) do nothing;
insert into public.user_roles(user_id,role_id) select pg_temp.id(n),id from public.roles cross join (values(1),(2)) x(n) where code='admin';
insert into public.vendors(id,created_by_user_id,business_name,store_name,status,business_email,business_phone)
values(pg_temp.id(10),pg_temp.id(2),'Original business','Original store','approved','owner@example.test','9876543210'),
 (pg_temp.id(11),pg_temp.id(3),'Foreign business','Foreign store','approved','foreign@example.test','9876543211');
insert into public.vendor_users(vendor_id,user_id,role)
values(pg_temp.id(10),pg_temp.id(2),'owner'),(pg_temp.id(11),pg_temp.id(3),'owner'),(pg_temp.id(10),pg_temp.id(4),'member');
insert into public.categories(id,name,slug) values(pg_temp.id(20),'Workspace Fixture','workspace-fixture-063');
insert into public.products(id,category_id,name,slug,status)
values(pg_temp.id(21),pg_temp.id(20),'Product A','fixture-a-063','draft'),
      (pg_temp.id(22),pg_temp.id(20),'Product B','fixture-b-063','draft');
insert into public.catalog_vendor_assignments(id,product_id,vendor_id,supply_price_paise,preparation_days,confirmed_at)
values(pg_temp.id(31),pg_temp.id(21),pg_temp.id(10),1000,1,now()),
      (pg_temp.id(32),pg_temp.id(22),pg_temp.id(11),1000,1,now());
insert into public.product_reviews(product_id,user_id,rating,title,body,status,published_at)
values(pg_temp.id(21),pg_temp.id(5),5,'Buyer fixture','Private-looking free text','published',now()),
      (pg_temp.id(21),pg_temp.id(6),1,'Pending fixture','Pending text','pending',null),
      (pg_temp.id(22),pg_temp.id(5),3,'Foreign fixture','Foreign product','published',now());
update public.vendors set business_type='individual',onboarding_completed=true where id=pg_temp.id(10);
insert into public.vendor_addresses(vendor_id,address_type,address_line1,city,country,postal_code)
select pg_temp.id(10),kind,'Fixture road','Mysuru','IN','570001' from unnest(array['registered','pickup','return']) kind;
insert into public.vendor_bank_accounts(vendor_id,account_holder_name,bank_name,encrypted_account_number)
values(pg_temp.id(10),'Fixture Sender','Fixture Bank','isolated-fixture');
insert into public.vendor_agreements(vendor_id,accepted_by,agreement_version)
values(pg_temp.id(10),pg_temp.id(2),'063-fixture');
insert into public.vendor_categories(vendor_id,category_id) values(pg_temp.id(10),pg_temp.id(20));
insert into storage.buckets(id,name,public) values('vendor-final-docs','vendor-final-docs',false);
select pg_temp.actor(1,'aal2');
select public.admin_set_vendor_storage('vendor-final-docs',null);
insert into storage.objects(bucket_id,name,metadata)
values('vendor-final-docs',pg_temp.id(10)||'/registration.pdf','{"mimetype":"application/pdf"}');
insert into public.vendor_documents(id,vendor_id,document_type,storage_path)
values(pg_temp.id(37),pg_temp.id(10),'registration_063',pg_temp.id(10)||'/registration.pdf');
select public.admin_review_vendor_evidence_dated(pg_temp.id(10),pg_temp.id(37),'verify_document',null,null);
select public.admin_review_vendor_evidence_dated(pg_temp.id(10),pg_temp.id(20),'approve_category',null,null);
delete from public.vendor_notifications where vendor_id=pg_temp.id(10);
insert into public.vendor_products(id,vendor_id,category_id,name,slug,sku,approval_status,available_quantity,low_stock_threshold)
values(pg_temp.id(35),pg_temp.id(10),pg_temp.id(20),'Stock fixture','stock-063','ST-063','approved',9,2);

set local role authenticated;
select pg_temp.actor(2);
select pg_temp.deny($$select public.vendor_submit_profile_change(pg_temp.id(10),pg_temp.id(50),'{"business_name":"Legal name"}')$$,'22023');
select pg_temp.deny($$select public.vendor_submit_profile_change(pg_temp.id(11),pg_temp.id(50),'{"store_name":"Foreign store two"}')$$);
select public.vendor_submit_profile_change(pg_temp.id(10),pg_temp.id(50),'{"store_name":"Updated store","website_url":"https://example.test"}');
select public.vendor_submit_profile_change(pg_temp.id(10),pg_temp.id(50),'{"store_name":"Updated store","website_url":"https://example.test"}');
select pg_temp.verify(public.vendor_profile_change_inbox(pg_temp.id(10),'vendor')->>'count'='1'
  and public.vendor_profile_change_inbox(pg_temp.id(10),'vendor')#>>'{profile,store_name}'='Original store',
  'Profile retry creates one request and leaves the approved store intact');
select pg_temp.deny($$select public.vendor_submit_profile_change(pg_temp.id(10),pg_temp.id(50),'{"store_name":"Changed retry"}')$$,'40001');
select pg_temp.deny($$select public.vendor_submit_profile_change(pg_temp.id(10),pg_temp.id(51),'{"store_name":"Second pending request"}')$$,'40001');
select pg_temp.deny($$select public.admin_review_vendor_profile_change(pg_temp.id(10),pg_temp.id(50),true,'Approved')$$);
select pg_temp.actor(2,'aal2');
select pg_temp.deny($$select public.admin_review_vendor_profile_change(pg_temp.id(10),pg_temp.id(50),true,'Approved')$$);
select pg_temp.actor(1);
select pg_temp.deny($$select public.admin_review_vendor_profile_change(pg_temp.id(10),pg_temp.id(50),true,'Approved')$$);
select pg_temp.actor(1,'aal2');
select pg_temp.verify((select count(*)=1 from public.notifications where type='vendor.profile_change'
  and data->>'url'='/admin/vendors/'||pg_temp.id(10)||'?tab=profile-changes&change='||pg_temp.id(50)),
  'Exactly one notice reaches independent Admin at the original profile request');
select public.admin_review_vendor_profile_change(pg_temp.id(10),pg_temp.id(50),true,'Approved for display');
select public.admin_review_vendor_profile_change(pg_temp.id(10),pg_temp.id(50),true,'Approved for display');
select pg_temp.deny($$select public.admin_review_vendor_profile_change(pg_temp.id(10),pg_temp.id(50),false,'Stale rejection')$$,'40001');

select pg_temp.actor(4);
select pg_temp.deny($$select public.vendor_inbox_preferences(pg_temp.id(10),false,false)$$);
select pg_temp.deny($$select public.vendor_submit_profile_change(pg_temp.id(10),pg_temp.id(51),'{"store_name":"Another name"}')$$);
select pg_temp.actor(2);
select pg_temp.verify(public.vendor_profile_change_inbox(pg_temp.id(10),'vendor')#>>'{profile,store_name}'='Updated store'
  and (public.vendor_notification_inbox(pg_temp.id(10))->>'count')::int=1,
  'Admin acceptance applies the exact patch and emits one mandatory notice');
select public.vendor_inbox_preferences(pg_temp.id(10),false,false);
select pg_temp.verify(public.vendor_published_review_ratings(pg_temp.id(10))#>>'{rows,0,average_rating}'='5.00'
  and public.vendor_published_review_ratings(pg_temp.id(10))#>>'{rows,0,review_count}'='1'
  and not (public.vendor_published_review_ratings(pg_temp.id(10))#>'{rows,0}' ?| array['body','title','user_id','order_item_id']),
  'Only published, currently assigned ratings are projected with no buyer-linked fields');
select pg_temp.verify(public.vendor_performance_report(pg_temp.id(10),current_date-2,current_date)#>>'{submission_stock,units}'='9'
  and public.vendor_performance_report(pg_temp.id(10),current_date-2,current_date)#>>'{invoices,approved_paise}'='0',
  'Vendor report shares scoped finance totals and reports existing submission stock');
select pg_temp.deny($$select public.vendor_performance_report(pg_temp.id(11),current_date-2,current_date)$$);
select pg_temp.deny($$select public.vendor_published_review_ratings(pg_temp.id(11))$$);
select pg_temp.deny($$select public.vendor_notification_inbox(pg_temp.id(11))$$);

reset role;
update public.vendor_products set available_quantity=1 where id=pg_temp.id(35);
insert into public.vendor_notifications(vendor_id,title,body,event_kind) values
  (pg_temp.id(10),'Reminder','Fixture text','fulfilment_reminder'),
  (pg_temp.id(10),'Order awaiting acceptance','Fixture text','mandatory');
insert into public.notifications(user_id,type,title,body,data) values
  (pg_temp.id(2),'studio.assignment','Studio fixture','Fixture text',jsonb_build_object('vendor_id',pg_temp.id(10),'audience','vendor','customisation_request_id',pg_temp.id(60))),
  (pg_temp.id(3),'studio.assignment','Other tenant','Fixture text',jsonb_build_object('vendor_id',pg_temp.id(11),'audience','vendor','customisation_request_id',pg_temp.id(61)));
set local role authenticated;
select pg_temp.actor(2);
select pg_temp.verify(public.vendor_notification_inbox(pg_temp.id(10))->>'unread'='2',
  'Opt-out suppresses both optional classes at delivery while mandatory order and profile notices survive');
select pg_temp.verify(public.vendor_mark_notifications_read(pg_temp.id(10))=2,'Vendor can mark its own inbox read');
select pg_temp.verify(public.vendor_mark_notifications_read(pg_temp.id(10))=0,'Repeating mark-all is safe');
select pg_temp.verify(public.studio_vendor_notification_inbox(pg_temp.id(10))#>>'{rows,0,request_id}'=pg_temp.id(60)::text,
  'Studio inbox returns exact own request UUID');
select public.mark_inbox_read('personal');
select pg_temp.verify(public.studio_vendor_notification_inbox(pg_temp.id(10))->>'unread'='1','Personal mark-all does not clear Studio receipts');
select pg_temp.verify(public.mark_inbox_read('studio',pg_temp.id(10))=1,'Studio read state is private to the user');
select pg_temp.deny($$select public.mark_inbox_read('studio',pg_temp.id(11))$$);

reset role;
update public.vendors set status='suspended' where id=pg_temp.id(10);
set local role authenticated;
select pg_temp.actor(2);
select pg_temp.verify(public.vendor_notification_inbox(pg_temp.id(10))->>'count'='2'
  and not exists(select from public.notifications where type='studio.assignment'),'Suspension keeps account notices but removes Studio access');
select pg_temp.deny($$select public.studio_vendor_notification_inbox(pg_temp.id(10))$$);
select pg_temp.deny($$select public.vendor_inbox_preferences(pg_temp.id(10))$$);
select pg_temp.deny($$select public.vendor_performance_report(pg_temp.id(10),current_date-2,current_date)$$);
reset role;
set local role anon;
select pg_temp.deny($$select public.vendor_notification_inbox(pg_temp.id(10))$$);
select pg_temp.deny($$select public.vendor_published_review_ratings(pg_temp.id(10))$$);
select pg_temp.verify((select count(rating)=2 from public.product_reviews where status='published'
  and product_id in (pg_temp.id(21),pg_temp.id(22))),'Published rating and text remain available to the public');
select pg_temp.deny($$select user_id,order_item_id from public.product_reviews$$);
rollback;
