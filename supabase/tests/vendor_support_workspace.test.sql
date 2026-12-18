-- Run on a disposable database with the Seller baseline and migrations through 055.
\if :{?support_race}
select inet_server_addr() is null and left(:'HOST',1)='/' as local_socket \gset
\if :local_socket
\else
do $$ begin raise exception 'Run the race on a dedicated disposable Unix socket'; end $$;
\quit
\endif
\endif
begin;
create function pg_temp.id(n int) returns uuid language sql immutable
as $$ select ('a5500000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid $$;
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
create function pg_temp.ticket(key text) returns uuid language sql
as $$ select (pg_temp.get(key)->>'id')::uuid $$;
create function pg_temp.command(key text,side text,operation text,rev int,token int,body jsonb default '{}')
returns jsonb language sql as $$
  select public.vendor_support_command(pg_temp.ticket(key),pg_temp.id(10),side,operation,rev,pg_temp.id(token),body)
$$;
create function pg_temp.subject() returns jsonb language sql as $$
  select '{"subject":"Evidence review help","description":"Please check the submitted evidence","priority":"high","category":"document_verification"}'::jsonb
$$;

insert into auth.users(id,email) select pg_temp.id(n),'support-055-'||n||'@example.test' from generate_series(1,3) n;
insert into public.roles(code,name) values('admin','Administrator') on conflict(code) do nothing;
insert into public.user_roles(user_id,role_id) select pg_temp.id(1),id from public.roles where code='admin';
insert into public.vendors(id,created_by_user_id,store_name,business_name,status,onboarding_completed)
values(pg_temp.id(10),pg_temp.id(2),'Support A','Support A','pending_verification',true),
      (pg_temp.id(11),pg_temp.id(3),'Support B','Support B','approved',true);
insert into public.vendor_users(vendor_id,user_id,role)
values(pg_temp.id(10),pg_temp.id(2),'owner'),(pg_temp.id(11),pg_temp.id(3),'owner');
insert into public.vendor_orders(id,vendor_id,source_order_reference,order_number,status)
values(pg_temp.id(21),pg_temp.id(10),'legacy order a','ORD-055-A','new'),
      (pg_temp.id(22),pg_temp.id(11),'legacy order b','ORD-055-B','new');
insert into public.vendor_support_tickets(id,vendor_id,category,subject,description)
values(pg_temp.id(30),pg_temp.id(10),'general_enquiry','Legacy support','Legacy conversation');
insert into public.vendor_support_messages(id,ticket_id,author_id,body,attachment_path)
values(pg_temp.id(31),pg_temp.id(30),pg_temp.id(2),'Legacy reply','unverified-legacy-path');

set local role authenticated;
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.id(2),'role','authenticated','aal','aal1')::text,true);
select pg_temp.deny($$insert into public.vendor_support_tickets(vendor_id,category,subject,description)
 values(pg_temp.id(10),'general_enquiry','Direct bypass','Direct bypass')$$,'42501');
select pg_temp.deny($$select public.vendor_support_command(null,pg_temp.id(11),'vendor','create',0,pg_temp.id(100),pg_temp.subject())$$,'42501');
select pg_temp.deny($$select pg_temp.command('unset','vendor','create',0,101,pg_temp.subject()||'{"category":"invented"}')$$,'22023');
select pg_temp.deny($$select pg_temp.command('unset','vendor','create',0,102,pg_temp.subject()
  ||jsonb_build_object('related_kind','order','related_id',pg_temp.id(21)))$$,'42501');
select pg_temp.check_result(public.vendor_support_detail(pg_temp.id(30),'vendor')#>>'{messages,0,author_role}'='legacy'
  and public.vendor_support_detail(pg_temp.id(30),'vendor')::text not like '%unverified-legacy-path%',
  'Existing tickets are readable with legacy role and without an unverified object path');

insert into fixture values('path',jsonb_build_object('value',pg_temp.id(10)||'/'||pg_temp.id(2)||'/'||pg_temp.id(110)||'/'||pg_temp.id(98)||'.png'));
insert into storage.objects(bucket_id,name,owner_id,metadata)
values('vendor-support-attachments',pg_temp.get('path')->>'value',pg_temp.id(2)::text,'{"mimetype":"image/png","size":120}');
select pg_temp.deny($$select pg_temp.command('unset','vendor','create',0,109,pg_temp.subject()||jsonb_build_object('attachments',jsonb_build_array(
  jsonb_build_object('path',pg_temp.get('path')->>'value','filename','Evidence.png'))))$$,'42501');
insert into fixture values('create_body',pg_temp.subject()||jsonb_build_object('attachments',jsonb_build_array(
  jsonb_build_object('path',pg_temp.get('path')->>'value','filename','Evidence.png'))));
insert into fixture values('vendor',pg_temp.command('unset','vendor','create',0,110,pg_temp.get('create_body')));
select pg_temp.check_result(pg_temp.get('vendor')=pg_temp.command('unset','vendor','create',0,110,pg_temp.get('create_body'))
  and public.vendor_support_detail(pg_temp.ticket('vendor'),'vendor')#>>'{ticket,attachments,0,filename}'='Evidence.png',
  'Pending member submits a real ticket with scoped evidence and an idempotent retry');
select pg_temp.deny($$select pg_temp.command('unset','vendor','create',0,110,pg_temp.subject())$$,'22023');

select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.id(3),'role','authenticated','aal','aal1')::text,true);
select pg_temp.deny($$select public.vendor_support_detail(pg_temp.ticket('vendor'),'vendor')$$,'42501');
select pg_temp.deny($$select public.vendor_support_mark_read(pg_temp.ticket('vendor'),'vendor',1)$$,'42501');
select pg_temp.deny($$select public.vendor_support_attachment_location(pg_temp.ticket('vendor'),pg_temp.id(99),pg_temp.id(2),'aal1')$$,'42501');
select pg_temp.check_result(not exists(select from storage.objects where name=pg_temp.get('path')->>'value'),
  'Other tenants cannot read support tickets, attachment metadata or raw files');

select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.id(1),'role','authenticated','aal','aal1')::text,true);
select pg_temp.deny($$select public.vendor_support_list('admin')$$,'42501');
select pg_temp.deny($$select pg_temp.command('vendor','admin','status',1,111,'{"status":"in_progress"}')$$,'42501');
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.id(1),'role','authenticated','aal','aal2')::text,true);
select pg_temp.check_result(public.vendor_support_list('admin',pg_temp.id(10),null,null,null,'unread')->>'count'='1',
  'Admin MFA gates the queue and an inbound ticket is unread');
select public.vendor_support_mark_read(pg_temp.ticket('vendor'),'admin',1);
select pg_temp.check_result(public.vendor_support_list('admin',pg_temp.id(10),null,null,null,'unread')->>'count'='0',
  'Seen revision clears unread for the current actor');
select pg_temp.deny($$select pg_temp.command('unset','admin','create',0,112,pg_temp.subject()
  ||jsonb_build_object('related_kind','order','related_id',pg_temp.id(22)))$$,'42501');
insert into fixture values('admin',pg_temp.command('unset','admin','create',0,113,
  pg_temp.subject()||jsonb_build_object('related_kind','order','related_id',pg_temp.id(21))));
select pg_temp.check_result(public.vendor_support_detail(pg_temp.ticket('admin'),'admin')#>>'{ticket,related,id}'=pg_temp.id(21)::text,
  'Admin initiates a ticket for the chosen Vendor and links only an owned record');
select pg_temp.deny($$select public.admin_update_vendor_support(pg_temp.ticket('vendor'),'Legacy bypass','normal','closed')$$,'42501');
select pg_temp.deny($$select pg_temp.command('vendor','admin','status',1,114,'{"status":"closed","reason":"Invalid direct closure"}')$$,'22023');
select pg_temp.command('vendor','admin','status',1,115,'{"status":"awaiting_vendor","reason":"Waiting for corrected evidence"}');
select pg_temp.command('vendor','admin','priority',2,116,'{"priority":"urgent"}');
select pg_temp.command('vendor','admin','reply',3,117,'{"body":"Please confirm the document date","author_id":"a5500000-0000-4000-8000-000000000002"}');

reset role;
update public.vendors set status='suspended' where id=pg_temp.id(10);
set local role authenticated;
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.id(2),'role','authenticated','aal','aal1')::text,true);
select pg_temp.check_result((public.vendor_support_detail(pg_temp.ticket('admin'),'vendor')->'ticket'->'related')='null'::jsonb
  and public.vendor_support_detail(pg_temp.ticket('vendor'),'vendor')#>>'{messages,0,author_role}'='admin',
  'Suspended member retains conversation access and sees neither protected link nor spoofed sender');
select pg_temp.command('admin','vendor','reply',1,118,'{"body":"Responding to the Admin-created ticket"}');
select pg_temp.command('vendor','vendor','reply',4,119,'{"body":"Confirmed the document date"}');
select pg_temp.deny($$select pg_temp.command('vendor','vendor','priority',5,120,'{"priority":"urgent"}')$$,'42501');
select pg_temp.deny($$update public.vendor_support_messages set body='Changed' where ticket_id=pg_temp.ticket('vendor')$$,'42501');
select pg_temp.deny($$delete from public.vendor_support_messages where ticket_id=pg_temp.ticket('vendor')$$,'42501');
select pg_temp.check_result(public.vendor_support_detail(pg_temp.ticket('vendor'),'vendor')->'ticket'->>'status'='in_progress'
  and jsonb_array_length(public.vendor_support_detail(pg_temp.ticket('vendor'),'vendor')->'messages')=2,
  'Vendor can reply in both ticket origins and a reply ends the awaiting state without rewriting history');

select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.id(1),'role','authenticated','aal','aal2')::text,true);

\if :{?support_race}
reset role;
create extension if not exists dblink with schema extensions;
select pg_temp.ticket('vendor') as contest \gset
commit;
select extensions.dblink_connect('status_first',format('host=%s port=%s dbname=%s',:'HOST',:'PORT',current_database()));
select extensions.dblink_connect('reply_second',format('host=%s port=%s dbname=%s application_name=phase7_support_waiter',:'HOST',:'PORT',current_database()));
select extensions.dblink_exec(session,'set role authenticated') from unnest(array['status_first','reply_second']) session;
select extensions.dblink_exec('status_first',$$set "request.jwt.claims"='{"sub":"a5500000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}'$$);
select extensions.dblink_exec('reply_second',$$set "request.jwt.claims"='{"sub":"a5500000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}'$$);
select extensions.dblink_exec('status_first','begin');
select * from extensions.dblink('status_first',format(
  $$select public.vendor_support_command(%L,%L,'admin','status',5,%L,'{"status":"resolved","reason":"Resolution confirmed"}')$$,
  :'contest',pg_temp.id(10),pg_temp.id(130))) as result(value jsonb);
select extensions.dblink_send_query('reply_second',format(
  $$select public.vendor_support_command(%L,%L,'vendor','reply',5,%L,'{"body":"Stale concurrent reply"}')$$,
  :'contest',pg_temp.id(10),pg_temp.id(131)));
do $$ begin
  for attempt in 1..200 loop
    perform pg_stat_clear_snapshot();
    if exists(select from pg_stat_activity where application_name='phase7_support_waiter' and wait_event_type='Lock') then return; end if;
    perform pg_sleep(0.01);
  end loop;
  raise exception 'Concurrent reply did not block';
end $$;
select extensions.dblink_exec('status_first','commit');
select pg_temp.check_result((select count(*)=0 from extensions.dblink_get_result('reply_second',false) as result(value jsonb))
  and extensions.dblink_error_message('reply_second') like '%Ticket changed%',
  'Concurrent reply waits for resolution and fails the stale revision');
select pg_temp.check_result((select count(*)=1 from public.vendor_notifications where destination='/support/'||:'contest' and title='Support ticket resolved')
  and (select count(*)=2 from public.vendor_support_messages where ticket_id=:'contest'),
  'Concurrent operations preserve one resolution notice and no extra message');
select extensions.dblink_disconnect('status_first'),extensions.dblink_disconnect('reply_second');
\quit
\endif

select pg_temp.deny($$select pg_temp.command('vendor','admin','status',4,121,'{"status":"resolved","reason":"Stale resolution"}')$$,'40001');
select pg_temp.deny($$select pg_temp.command('vendor','admin','status',5,122,'{"status":"resolved"}')$$,'22023');
select pg_temp.command('vendor','admin','status',5,123,'{"status":"resolved","reason":"Documents verified"}');
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.id(2),'role','authenticated','aal','aal1')::text,true);
select pg_temp.deny($$select pg_temp.command('vendor','vendor','reply',6,124,'{"body":"Must reopen"}')$$,'22023');
select pg_temp.command('vendor','vendor','reopen',6,125,'{"reason":"One document remains unverified"}');
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.id(1),'role','authenticated','aal','aal2')::text,true);
select pg_temp.command('vendor','admin','status',7,126,'{"status":"resolved","reason":"Follow-up verified"}');
select pg_temp.command('vendor','admin','status',8,127,'{"status":"closed","reason":"Confirmed complete"}');
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.id(2),'role','authenticated','aal','aal1')::text,true);
select pg_temp.deny($$select pg_temp.command('vendor','vendor','reopen',9,128,'{"reason":"Closed ticket"}')$$,'22023');
select pg_temp.deny($$select pg_temp.command('vendor','vendor','reply',9,129,'{"body":"Closed ticket"}')$$,'22023');
select pg_temp.check_result(public.vendor_support_detail(pg_temp.ticket('vendor'),'vendor')#>>'{history,0,reason}'='Confirmed complete',
  'Resolution and closure require reasons and a Vendor can reopen resolved tickets only');
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.id(1),'role','authenticated','aal','aal2')::text,true);
select pg_temp.command('vendor','admin','status',9,132,'{"status":"open","reason":"Reopened for escalation"}');
do $$
begin
  for n in 0..30 loop
    perform pg_temp.command('vendor','admin','reply',10+n,200+n,jsonb_build_object('body','Chronological reply '||n));
  end loop;
end $$;
insert into fixture values('first_page',public.vendor_support_detail(pg_temp.ticket('vendor'),'admin'));
select pg_temp.check_result(jsonb_array_length(pg_temp.get('first_page')->'messages')=30 and
  jsonb_array_length(public.vendor_support_detail(pg_temp.ticket('vendor'),'admin',(pg_temp.get('first_page')->>'next_before')::uuid)->'messages')=3,
  'Stable cursor returns all chronological messages without overlap');
reset role;
select pg_temp.check_result((select count(*)=1 from public.notifications where data->>'url'='/admin/vendors/support/'||pg_temp.ticket('vendor')
  and type='vendor.support_create')
  and exists(select from public.vendor_notifications where destination='/support/'||pg_temp.ticket('admin') and title='New ticket from Factory1800'),
  'Correct recipients receive one ticket creation notification and stable links');
insert into fixture values('file_id',(
  select jsonb_build_object('id',a.id) from public.vendor_support_attachments a where a.ticket_id=pg_temp.ticket('vendor')
));
select pg_temp.check_result(public.vendor_support_attachment_location(pg_temp.ticket('vendor'),pg_temp.ticket('file_id'),pg_temp.id(2),'aal1')->>'filename'='Evidence.png'
  and public.vendor_support_attachment_location(pg_temp.ticket('vendor'),pg_temp.ticket('file_id'),pg_temp.id(1),'aal2')->>'filename'='Evidence.png'
  and public.vendor_support_attachment_location(pg_temp.ticket('vendor'),pg_temp.ticket('file_id'),pg_temp.id(1),'aal1') is null
  and public.vendor_support_attachment_location(pg_temp.ticket('vendor'),pg_temp.ticket('file_id'),pg_temp.id(3),'aal1') is null
  and public.vendor_support_attachment_location(pg_temp.ticket('admin'),pg_temp.ticket('file_id'),pg_temp.id(2),'aal1') is null,
  'Service locator allows authorized participants and rejects wrong ticket, tenant and Admin MFA');
select pg_temp.check_result((select m.author_id=pg_temp.id(1) from public.vendor_support_messages m
  where m.ticket_id=pg_temp.ticket('vendor') and m.body='Please confirm the document date'),
  'Sender identity comes from the authenticated session');
rollback;
