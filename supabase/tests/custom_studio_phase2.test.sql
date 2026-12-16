-- Run after migration 030 against a disposable database. The fixtures are rolled back.
begin;

create function pg_temp.studio_id(n integer) returns uuid language sql immutable
as $$ select ('c3000000-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid $$;
create function pg_temp.studio_assert(ok boolean, message text) returns void language plpgsql
as $$ begin if ok is distinct from true then raise exception '%',message; end if; end $$;
create function pg_temp.studio_fails(statement text, expected_state text) returns void language plpgsql
as $$
begin
  begin
    execute statement;
  exception when others then
    if sqlstate=expected_state then return; end if;
    raise;
  end;
  raise exception 'Expected SQLSTATE % for %',expected_state,statement;
end
$$;

insert into auth.users(id) select pg_temp.studio_id(n) from generate_series(1,3) n;
insert into public.roles(code,name) values ('admin','Admin') on conflict(code) do nothing;
insert into public.user_roles(user_id,role_id)
select pg_temp.studio_id(3),id from public.roles where code='admin' on conflict do nothing;

insert into public.customisation_categories(id,slug,label,is_active)
values (pg_temp.studio_id(20),'fixture-030','Studio Fixture',true),
  (pg_temp.studio_id(21),'inactive-030','Private Fixture Configuration',false);
insert into public.customisation_fields(id,category_id,field_key,label,field_type,is_required,visibility)
values (pg_temp.studio_id(30),pg_temp.studio_id(20),'material','Material','select',true,null),
  (pg_temp.studio_id(31),pg_temp.studio_id(20),'approval_file','Design sketch','file',true,'{"field":"material","value":"silk"}');
insert into public.customisation_field_options(field_id,value,label)
values (pg_temp.studio_id(30),'silk','Silk'),(pg_temp.studio_id(30),'wool','Wool');
insert into public.customisation_fields(category_id,field_key,label,field_type,section,minimum)
values (pg_temp.studio_id(20),'chest','Chest','measurement','measurements',0.01);

insert into public.categories(id,name,slug) values (pg_temp.studio_id(22),'Fixture catalogue','fixture-catalogue-030');
insert into public.products(id,category_id,name,slug,status)
values (pg_temp.studio_id(23),pg_temp.studio_id(22),'Fixture piece','fixture-piece-030','published'),
  (pg_temp.studio_id(24),pg_temp.studio_id(22),'Disabled piece','disabled-piece-030','published');
insert into public.product_customisation_settings(product_id,category_id,is_active)
values (pg_temp.studio_id(23),pg_temp.studio_id(20),true),(pg_temp.studio_id(24),pg_temp.studio_id(20),false);

set local role anon;
select pg_temp.studio_assert(public.customisation_configuration(null)->'categories' @> '[{"id":"fixture-030"}]'
  and not (public.customisation_configuration(null)->'categories' @> '[{"id":"inactive-030"}]'),'Public config visibility');
select pg_temp.studio_assert(public.customisation_catalogue_options('fixture-030',1)->>'total'='1'
  and public.customisation_configuration(pg_temp.studio_id(23))->>'productCategory'='fixture-030'
  and public.customisation_configuration(pg_temp.studio_id(24))->>'productCategory' is null,'Product opt-outs and overrides apply to public configuration');
select pg_temp.studio_fails('select * from public.customisation_requests','42501');
select pg_temp.studio_fails('select public.customisation_save_draft(gen_random_uuid(),''{}'')','42501');
select pg_temp.studio_fails($$insert into storage.objects(bucket_id,name) values('customisation-references','invalid')$$,'42501');
select 'ok 1 - Anonymous callers read active configuration and cannot save or upload';

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"c3000000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal1"}';
select public.customisation_save_draft(pg_temp.studio_id(10),
  '{"categoryId":"fixture-030","type":"original","productName":"Wedding piece","quantity":"2","name":"Sample Customer","email":"customer@example.test",
    "pin":"560001","phone":"+91 9876543210","minBudget":"100.50","maxBudget":"300","accepted":true,
    "design":{"material":"silk"},"measurementMode":"Custom size","unit":"cm","measurements":{"chest":"91.44"}}');
select pg_temp.studio_fails('select public.customisation_submit(pg_temp.studio_id(10),(select draft_revision from public.customisation_requests where id=pg_temp.studio_id(10)))','22023');
select public.customisation_reserve_attachment(pg_temp.studio_id(10),pg_temp.studio_id(40),'approval_file','sketch.pdf','application/pdf',9);
select public.customisation_reserve_attachment(pg_temp.studio_id(10),pg_temp.studio_id(41),null,'reference.jpg','image/jpeg',8);
select pg_temp.studio_fails($$select public.customisation_reserve_attachment(pg_temp.studio_id(10),pg_temp.studio_id(42),null,'bad.exe','application/octet-stream',8)$$,'22023');
select pg_temp.studio_fails($$select public.customisation_reserve_attachment(pg_temp.studio_id(10),pg_temp.studio_id(43),null,'too-large.pdf','application/pdf',10485761)$$,'22023');
select pg_temp.studio_fails($$select public.customisation_reserve_attachment(pg_temp.studio_id(10),pg_temp.studio_id(45),null,'bad.exe','application/pdf',8)$$,'23514');
select pg_temp.studio_fails($$insert into storage.objects(bucket_id,name) values('customisation-references','unreserved.jpg')$$,'42501');
insert into storage.objects(bucket_id,name,metadata)
select 'customisation-references',object_path,'{"mimetype":"application/pdf","size":9}' from public.customisation_attachments where id=pg_temp.studio_id(40);
select pg_temp.studio_fails('select public.customisation_submit(pg_temp.studio_id(10),(select draft_revision from public.customisation_requests where id=pg_temp.studio_id(10)))','22023');
insert into storage.objects(bucket_id,name,metadata)
select 'customisation-references',object_path,'{"mimetype":"image/jpeg","size":8}' from public.customisation_attachments where id=pg_temp.studio_id(41);
select 'ok 2 - File reservations enforce allowed types, limits, ownership and upload completion';

select pg_temp.studio_fails('select public.customisation_submit(pg_temp.studio_id(10),gen_random_uuid())','22023');
select pg_temp.studio_assert((public.customisation_submit(pg_temp.studio_id(10),(select draft_revision from public.customisation_requests where id=pg_temp.studio_id(10)))).reference ~ '^F18-CUS-[0-9]{6,}$','Database reference format');
select pg_temp.studio_assert((public.customisation_submit(pg_temp.studio_id(10),(select draft_revision from public.customisation_requests where id=pg_temp.studio_id(10)))).reference =
  (select reference from public.customisation_requests where id=pg_temp.studio_id(10)),'Submission is idempotent');
select pg_temp.studio_assert((select count(*) from public.customisation_status_history where request_id=pg_temp.studio_id(10) and status='submitted')=1,'Only one submission is recorded');
select pg_temp.studio_assert((select measurements->>'chest' from public.customer_measurements where request_id=pg_temp.studio_id(10))='91.44','Measurements persist');
select pg_temp.studio_assert((select count(*) from storage.objects where bucket_id='customisation-references')=2,'Owner can read both fixed attachments');
delete from storage.objects where bucket_id='customisation-references';
select pg_temp.studio_assert((select count(*) from storage.objects where bucket_id='customisation-references')=2,'Owner cannot delete submitted objects');
select 'ok 3 - Submission snapshots data, generates a unique reference and is safe to retry';

set local "request.jwt.claims" = '{"sub":"c3000000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal1"}';
select pg_temp.studio_assert(not exists(select from public.customisation_requests) and not exists(select from public.customer_measurements)
  and not exists(select from public.customisation_responses) and not exists(select from public.customisation_attachments)
  and not exists(select from public.customisation_status_history) and not exists(select from storage.objects where bucket_id='customisation-references'),
  'Another customer cannot see submitted private data');
select pg_temp.studio_fails('select public.customisation_submit(pg_temp.studio_id(10),(select draft_revision from public.customisation_requests where id=pg_temp.studio_id(10)))','42501');
select pg_temp.studio_fails($$select public.customisation_update_status(pg_temp.studio_id(10),'cancelled')$$,'42501');
select 'ok 4 - Requests, measurements, files, responses and status history are isolated by owner';

set local "request.jwt.claims" = '{"sub":"c3000000-0000-4000-8000-000000000003","role":"authenticated","aal":"aal2"}';
select pg_temp.studio_assert((select count(*) from public.notifications
  where user_id=pg_temp.studio_id(3) and type='studio.submitted'
    and data->>'customisation_request_id'=pg_temp.studio_id(10)::text)=1,
  'Repeated submission delivers one notification to the current admin role');
update public.customisation_fields set label='New label' where id=pg_temp.studio_id(30);
select pg_temp.studio_assert((select definition->>'label' from public.customisation_responses where field_key='material')='Material',
  'Configuration changes do not rewrite historical responses');
select public.customisation_update_status(pg_temp.studio_id(10),'under_review');
select 'ok 5 - MFA-authorized admin can manage configuration and transitions while snapshots remain readable';

set local "request.jwt.claims" = '{"sub":"c3000000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal1"}';
select pg_temp.studio_fails($$select public.customisation_update_status(pg_temp.studio_id(10),'cancelled')$$,'22023');
select public.customisation_save_draft(pg_temp.studio_id(11),'{}');
select public.customisation_reserve_attachment(pg_temp.studio_id(11),pg_temp.studio_id(44),null,'abandoned.pdf','application/pdf',9);
select public.customisation_update_status(pg_temp.studio_id(11),'cancelled');
select pg_temp.studio_fails('select public.customisation_claim_cleanup(100)','42501');
reset role;
set local role service_role;
select pg_temp.studio_assert((select count(*) from public.customisation_claim_cleanup(100) where id=pg_temp.studio_id(44))=1,'Cleanup claims cancelled draft uploads');
select public.customisation_finish_cleanup(pg_temp.studio_id(44));
reset role;
select pg_temp.studio_assert(not exists(select from public.customisation_attachments where id=pg_temp.studio_id(44)),'Cleanup removes a stale reservation');
select 'ok 6 - Cancellation and cleanup are limited by request state and caller';

rollback;
