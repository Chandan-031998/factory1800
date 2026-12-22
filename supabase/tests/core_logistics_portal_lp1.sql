-- Run on a disposable Unix-socket database with migrations through 104.
\if :{?HOST}
\else
  do $$ begin raise exception 'Pass an explicit disposable Unix socket'; end $$;
\endif
select inet_server_addr() is null and left(:'HOST',1)='/' and current_database() like 'fact18_lp1_%' as disposable \gset
\if :disposable
\else
  do $$ begin raise exception 'Disposable fact18_lp1_* database required'; end $$;
\endif
begin;
create function pg_temp.uid(n integer) returns uuid language sql as $$select ('4a000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid$$;
create function pg_temp.actor(n integer,aal text default 'aal1') returns text language sql as $$
  select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.uid(n),'aal',aal)::text,true)
$$;
create function pg_temp.ok(predicate boolean,label text) returns text language plpgsql as $$
begin if predicate is distinct from true then raise exception 'Failed: %',label; end if; return 'ok - '||label; end
$$;
create function pg_temp.denied(statement text,expected text) returns text language plpgsql as $$
begin
  begin execute statement; exception when others then
    if sqlstate=expected or position(expected in sqlerrm)>0 then return 'ok - '||sqlerrm; end if;
    raise;
  end;
  raise exception 'Expected failure';
end
$$;
create temporary table values_lp1(name text primary key,value text);
grant select,insert,update on values_lp1 to authenticated;
create function pg_temp.v(k text) returns text language sql as $$select value from pg_temp.values_lp1 where name=k$$;
create function pg_temp.application(title text) returns jsonb language sql as $$
  select jsonb_build_object('name',title,'contact_person','Fixture Person','phone','9876543210','office_address','Fixture dispatch lane',
    'city','Mysuru','state','Karnataka','pins',jsonb_build_array('570001'),'kind','agency','bank_account','SYNTHETIC-ACCOUNT')
$$;

insert into auth.users(id,email,email_confirmed_at) select pg_temp.uid(n),'lp1-fixture-'||n||'@example.test',
  case when n=7 then null else now() end from generate_series(1,7) n;
insert into public.user_roles(user_id,role_id) select pg_temp.uid(1),id from public.roles where code='admin';
insert into public.user_roles(user_id,role_id) select pg_temp.uid(6),id from public.roles where code='warehouse_staff';
insert into public.delivery_partners(id,name,contact_person,phone,office_address,city,state,pins,delivery_type,charge_paise,days_min,days_max)
values(pg_temp.uid(20),'Existing fixture partner','Fixture partner','9876543210','Fixture lane','Mysuru','Karnataka',
  array['570001'],'local_courier',0,1,3);

set role authenticated;
select pg_temp.actor(7);
select pg_temp.denied($$select public.core_logistics_portal_profile()$$,'42501');
select pg_temp.actor(6,'aal2');
select pg_temp.denied($$select public.core_logistics_portal_profile()$$,'42501');
select pg_temp.denied($$select public.core_logistics_portal_review()$$,'42501');
select pg_temp.actor(5);
select pg_temp.ok(public.core_logistics_portal_profile()->>'status'='unregistered','customer has no inherited partner membership');
select pg_temp.denied($$select public.core_logistics_portal_dashboard()$$,'42501');
select pg_temp.actor(2);
select pg_temp.ok(public.core_logistics_portal_profile(pg_temp.application('Fixture new partner'))->>'status'='pending_verification',
  'verified registration creates a reviewable application');
select pg_temp.ok(not exists(select from unnest(public.get_my_roles()) role_code where role_code<>'customer'),
  'registration never grants a privileged role');
select pg_temp.denied($$select public.core_logistics_portal_dashboard()$$,'42501');
select pg_temp.denied($$select public.core_logistics_portal_review()$$,'42501');
reset role;
insert into storage.objects(bucket_id,name) values('logistics-applications',pg_temp.uid(2)||'/fixture.pdf');
set role authenticated;
select pg_temp.actor(2);
select public.core_logistics_portal_document('registration',pg_temp.uid(2)||'/fixture.pdf');
select pg_temp.ok(jsonb_array_length(public.core_logistics_portal_document())=1,'applicant can read their linked verification document');
select pg_temp.actor(3);
select pg_temp.ok((select count(*)=0 from storage.objects where bucket_id='logistics-applications'),
  'another account cannot read an application document');
select pg_temp.actor(1);
select pg_temp.denied($$select public.core_logistics_portal_review('detail',pg_temp.uid(2))$$,'42501');
select pg_temp.actor(1,'aal2');
select pg_temp.ok((public.core_logistics_portal_review('detail',pg_temp.uid(2))#>>'{profile,bank_account}')='SYNTHETIC-ACCOUNT',
  'authorized settings staff can review the submitted private details');
select public.core_logistics_portal_review('status',pg_temp.uid(2),jsonb_build_object('status','under_review',
  'version',public.core_logistics_portal_review('detail',pg_temp.uid(2))->>'updated_at'));
select public.core_logistics_portal_review('status',pg_temp.uid(2),jsonb_build_object('status','approved',
  'version',public.core_logistics_portal_review('detail',pg_temp.uid(2))->>'updated_at'));
insert into values_lp1 values('invite',public.core_logistics_portal_review('invite',pg_temp.uid(20),'{"email":"lp1-fixture-3@example.test"}')->>'id');
select pg_temp.actor(4);
select public.core_logistics_portal_profile(pg_temp.application('Fixture rejected partner'));
select pg_temp.denied($$select public.core_logistics_portal_accept_invite(pg_temp.v('invite')::uuid)$$,'PT404');
select pg_temp.actor(1,'aal2');
select public.core_logistics_portal_review('status',pg_temp.uid(4),jsonb_build_object('status','rejected',
  'version',public.core_logistics_portal_review('detail',pg_temp.uid(4))->>'updated_at'));
select pg_temp.actor(4);
select pg_temp.ok(public.core_logistics_portal_profile()->>'status'='rejected','rejection is visible to the applicant');
select pg_temp.denied($$select public.core_logistics_portal_dashboard()$$,'42501');
select pg_temp.actor(3);
select pg_temp.ok(public.core_logistics_portal_accept_invite(pg_temp.v('invite')::uuid)->>'status'='approved',
  'invitation binds the verified identity to an existing partner');
select pg_temp.denied($$select public.core_logistics_portal_accept_invite(pg_temp.v('invite')::uuid)$$,'PT404');
select pg_temp.denied($$select public.core_logistics_portal_dashboard()$$,'42501');
reset role;
select pg_temp.ok((select count(*)=2 from public.delivery_partners),'approval creates one partner and an invitation reuses its target');
select pg_temp.ok((select not active from public.delivery_partners where name='Fixture new partner'),
  'new portal approval leaves courier dispatch activation disabled');
update public.delivery_partners set active=true where name='Fixture new partner';
insert into public.orders(id,user_id,idempotency_key,subtotal_paise,total_paise,shipping_address)
  values(pg_temp.uid(30),pg_temp.uid(5),'isolated-portal-test',100,100,'{"city":"Mysuru"}');
insert into public.shipments(id,order_id,provider) values(pg_temp.uid(31),pg_temp.uid(30),'Existing fixture partner');
insert into public.core_manual_shipment_details(shipment_id,partner_id,pickup_location,delivery_city,delivery_pin,charge_paise,updated_by)
values(pg_temp.uid(31),pg_temp.uid(20),'Fixture pickup','Mysuru','570001',0,pg_temp.uid(1));
set role authenticated;
select pg_temp.actor(3,'aal2');
select pg_temp.ok((public.core_logistics_portal_dashboard()->>'assigned')::int=1,'partner sees the count of their assigned parcels');
select pg_temp.denied($$select * from public.core_manual_shipment_details$$,'42501');
select pg_temp.denied($$select public.core_fulfilment_operation(pg_temp.uid(30),pg_temp.uid(32),'start','{}')$$,'42501');
select pg_temp.denied($$select public.core_logistics_finance()$$,'42501');
select pg_temp.denied($$select public.cashfree_verify_order('fixture','{}','[]')$$,'42501');
select pg_temp.actor(2,'aal2');
select pg_temp.ok((public.core_logistics_portal_dashboard()->>'assigned')::int=0,'another partner cannot see the parcel in their totals');
reset role;
update public.delivery_partners set active=false,suspended_at=now() where id=pg_temp.uid(20);
set role authenticated;
select pg_temp.actor(3,'aal2');
select pg_temp.ok(public.core_logistics_portal_profile()->>'status'='suspended','registry suspension takes effect immediately');
select pg_temp.denied($$select public.core_logistics_portal_dashboard()$$,'42501');
reset role;
rollback;
